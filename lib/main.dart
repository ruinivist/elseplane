// Initializes Flutter and starts the application.
// App composition and root appearance state belong to app/app.dart.

import 'package:elseplane/app/app.dart';
import 'package:elseplane/github/github_browser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) await BrowserContextMenu.disableContextMenu();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/jetbrains-mono/OFL.txt');
    yield LicenseEntryWithLineBreaks(['JetBrains Mono'], license);
  });
  final preferences = SharedPreferencesAsync();
  final github = const bool.fromEnvironment('GITHUB_SAME_ORIGIN') ? await _loadSelfHostedGitHubConfig() : null;
  runApp(
    ElseplaneApp(
      initialThemeMode: await loadThemeMode(preferences),
      initialSurfaceStyle: await loadSurfaceStyle(preferences),
      preferences: preferences,
      githubMediatorUrl: github?.mediatorUrl,
      githubAppSlug: github?.appSlug,
    ),
  );
}

Future<({Uri mediatorUrl, String appSlug})?> _loadSelfHostedGitHubConfig() async {
  final client = http.Client();
  try {
    return await loadSelfHostedGitHubConfig(currentGitHubBrowserLocation(), client);
  } on Exception {
    debugPrint('Self-hosted GitHub Sync configuration could not be loaded.');
    return null;
  } finally {
    client.close();
  }
}
