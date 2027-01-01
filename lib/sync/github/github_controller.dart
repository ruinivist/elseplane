// Owns the in-memory GitHub account session and discovery state.

import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_repositories.dart';
import 'package:flutter/foundation.dart';

class GitHubController extends ChangeNotifier {
  GitHubController(this.api);

  final GitHubApi api;
  GitHubAccount? account;
  List<GitHubInstallation> installations = const [];
  List<GitHubRepository> repositories = const [];
  String? error;
  String? discoveryError;
  bool busy = false;
  bool discoveryLoading = false;
  bool logoutNeedsRetry = false;
  bool _disposed = false;
  int _generation = 0;
  int _discoveryGeneration = 0;

  Future<void> restoreSession() async {
    // Restore before a destination is saved so the first repository selection is ready.
    if (busy || _disposed) return;
    final generation = ++_generation;
    _discoveryGeneration++;
    await _run(() => _loadRepositories(generation, restoring: true));
  }

  Future<void> refreshRepositories() async {
    if (account == null || _disposed) return;
    final generation = _generation;
    await _run(() => _loadRepositories(generation));
  }

  Future<void> logout() async {
    _generation++;
    _discoveryGeneration++;
    account = null;
    installations = const [];
    repositories = const [];
    discoveryLoading = false;
    discoveryError = null;
    logoutNeedsRetry = true;
    error = null;
    _notifyListeners();
    await _run(() async {
      try {
        await api.logout();
        logoutNeedsRetry = false;
        error = null;
      } on Object catch (failure) {
        error = _message(failure);
        rethrow;
      }
    });
  }

  Future<T> run<T>(Future<T> Function() operation) => _run(() => watch(operation));

  /// Ends the session if GitHub asks for a new sign-in. Unlike [run], it allows other operations meanwhile. Ignores the
  /// result once [isCurrent] returns false.
  Future<T> watch<T>(Future<T> Function() operation, {bool Function()? isCurrent}) async {
    final generation = _generation;
    bool current() => _isCurrent(generation) && (isCurrent?.call() ?? true);
    try {
      final result = await operation();
      if (current()) error = null;
      return result;
    } on GitHubApiException catch (failure) {
      if (current() && failure.kind == GitHubErrorKind.reconnect) {
        _clearAccount(error: _message(failure));
      }
      rethrow;
    }
  }

  Future<void> _loadRepositories(int generation, {bool restoring = false}) async {
    var verified = false;
    final request = ++_discoveryGeneration;
    discoveryLoading = true;
    discoveryError = null;
    _notifyListeners();
    try {
      final result = await api.discoverRepositories(
        onAccount: (current) {
          if (!_isCurrent(generation) || request != _discoveryGeneration) return;
          verified = true;
          final changed = account?.id != current.id || logoutNeedsRetry || error != null;
          if (account?.id != current.id) {
            installations = const [];
            repositories = const [];
          }
          account = current;
          logoutNeedsRetry = false;
          error = null;
          if (changed) _notifyListeners();
        },
      );
      if (!_isCurrent(generation) || request != _discoveryGeneration) return;
      installations = List.unmodifiable(result.installations);
      repositories = List.unmodifiable(result.repositories);
      discoveryError = null;
    } on Object catch (failure) {
      if (!_isCurrent(generation) || request != _discoveryGeneration) return;
      final reconnect = failure is GitHubApiException && failure.kind == GitHubErrorKind.reconnect;
      if (restoring && !verified) {
        _clearAccount(error: reconnect ? null : _message(failure));
      } else if (reconnect) {
        _clearAccount(error: _message(failure));
      } else {
        discoveryError = _message(failure);
      }
    } finally {
      if (_isCurrent(generation) && request == _discoveryGeneration) {
        discoveryLoading = false;
        _notifyListeners();
      }
    }
  }

  Future<T> _run<T>(Future<T> Function() operation) async {
    if (busy) throw StateError('A GitHub account operation is already active');
    busy = true;
    _notifyListeners();
    try {
      return await operation();
    } finally {
      busy = false;
      _notifyListeners();
    }
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  void _clearRepositories() {
    installations = const [];
    repositories = const [];
    discoveryError = null;
    discoveryLoading = false;
    _discoveryGeneration++;
  }

  void _clearAccount({required String? error}) {
    _generation++;
    account = null;
    _clearRepositories();
    this.error = error;
    _notifyListeners();
  }

  void _notifyListeners() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _discoveryGeneration++;
    super.dispose();
  }

  String _message(Object failure) => switch (failure) {
    GitHubApiException(:final message) => message,
    _ => 'Could not connect to GitHub. Try again.',
  };
}
