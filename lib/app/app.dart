// Composes application dependencies, root UI, and appearance preferences.
// Created by the Flutter entry point; Workspace connects feature lifetimes.

import 'package:elseplane/app/app_platform.dart' as platform;
import 'package:elseplane/app/feature_flags.dart';
import 'package:elseplane/app/shared_canvas.dart';
import 'package:elseplane/app/workspace.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/transfer/canvas_project_files.dart';
import 'package:elseplane/publishing/publisher.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- Theme preference ----------

const themePreferenceKey = 'elseplane.theme.mode';
const surfaceStylePreferenceKey = 'elseplane.surface.style';

Future<SurfaceStyle> loadSurfaceStyle(SharedPreferencesAsync preferences) async {
  try {
    return await preferences.getString(surfaceStylePreferenceKey) == 'solid' ? SurfaceStyle.solid : SurfaceStyle.glass;
  } on Object {
    return SurfaceStyle.glass;
  }
}

Future<ThemeMode> loadThemeMode(SharedPreferencesAsync preferences) async {
  try {
    return await preferences.getString(themePreferenceKey) == 'light' ? ThemeMode.light : ThemeMode.dark;
  } on Object {
    return ThemeMode.dark;
  }
}

// ---------- Root application ----------

/// Hosts the canvas editor under the application theme.
/// Used as the root widget created by the application bootstrap.
class ElseplaneApp extends StatefulWidget {
  const ElseplaneApp({
    this.initialThemeMode = ThemeMode.dark,
    this.initialSurfaceStyle = SurfaceStyle.glass,
    this.preferences,
    this.attachmentStore,
    this.libraryStore,
    this.projectFiles,
    this.publisher,
    this.githubApi,
    this.githubMediatorUrl,
    this.githubAppSlug,
    this.navigateGitHubAuthorization,
    this.consumeGitHubCompletion,
    this.openGitHubLink,
    this.createShareHttpClient,
    super.key,
  });

  final ThemeMode initialThemeMode;
  final SurfaceStyle initialSurfaceStyle;
  final SharedPreferencesAsync? preferences;
  final AttachmentStore? attachmentStore;
  final LibraryStore? libraryStore;
  final CanvasProjectFiles? projectFiles;
  final PublisherFactory? publisher;
  final GitHubApi? githubApi;
  final Uri? githubMediatorUrl;
  final String? githubAppSlug;
  final void Function(Uri)? navigateGitHubAuthorization;
  final bool Function()? consumeGitHubCompletion;
  final void Function(String url)? openGitHubLink;
  final http.Client Function()? createShareHttpClient;

  @override
  State<ElseplaneApp> createState() => _ElseplaneAppState();
}

class _ElseplaneAppState extends State<ElseplaneApp> {
  // ---------- State and persistence ----------

  late ThemeMode _themeMode = FeatureFlags.themeSelection ? widget.initialThemeMode : ThemeMode.dark;
  late SurfaceStyle _surfaceStyle = FeatureFlags.surfaceStyleSelection
      ? widget.initialSurfaceStyle
      : SurfaceStyle.glass;
  late final SharedPreferencesAsync _preferences = widget.preferences ?? SharedPreferencesAsync();
  Future<void> _saveQueue = Future<void>.value();
  late final LibraryStore _libraryStore = widget.libraryStore ?? platform.createLibraryStore();
  late final AttachmentStore _attachmentStore = widget.attachmentStore ?? platform.createAttachmentStore();
  late final CanvasProjectFiles _projectFiles = widget.projectFiles ?? createCanvasProjectFiles();
  late Uri? _shareRoute = platform.initialShareRoute();
  late final ({GitHubApi api, String slug})? _github = platform.configureGitHub(
    widget.githubApi,
    widget.githubMediatorUrl,
    widget.githubAppSlug,
  );

  void _openMyLibrary() {
    platform.leaveGitHubShareRoute();
    setState(() => _shareRoute = null);
  }

  Future<void> _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
    final save = _saveQueue.then((_) => _preferences.setString(themePreferenceKey, mode.name));
    _saveQueue = save.catchError((Object _) {});
    return save;
  }

  Future<void> _setSurfaceStyle(SurfaceStyle style) {
    setState(() => _surfaceStyle = style);
    final save = _saveQueue.then((_) => _preferences.setString(surfaceStylePreferenceKey, style.name));
    _saveQueue = save.catchError((Object _) {});
    return save;
  }

  ThemeData _styledTheme(ThemeData theme) => theme.copyWith(
    extensions: [theme.extension<BTheme>()!.copyWith(surfaceStyle: _surfaceStyle)],
  );

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final route = _shareRoute;
    final WidgetBuilder? sharedHome = route == null
        ? null
        : (_) => SharedCanvas(
            route: route,
            projectFiles: _projectFiles,
            createHttpClient: widget.createShareHttpClient ?? http.Client.new,
            openLibrary: _openMyLibrary,
            themeMode: _themeMode,
          );
    return MaterialApp(
      key: ValueKey(route != null),
      title: 'elseplane',
      debugShowCheckedModeBanner: false,
      theme: _styledTheme(starlessLightThemeData),
      darkTheme: _styledTheme(starlessDarkThemeData),
      themeMode: _themeMode,
      builder: (context, child) => Theme(
        data: _styledTheme(Theme.of(context)),
        child: child!,
      ),
      // An unnamed initial route lets the browser retain the share URL on refresh.
      onGenerateInitialRoutes: sharedHome == null ? null : (_) => [MaterialPageRoute<void>(builder: sharedHome)],
      routes: sharedHome == null ? const {} : {'/': sharedHome},
      home: route == null
          ? Workspace(
              attachmentStore: _attachmentStore,
              libraryStore: _libraryStore,
              projectFiles: _projectFiles,
              publisher: widget.publisher,
              githubApi: _github?.api,
              githubAppSlug: _github?.slug,
              navigateGitHubAuthorization: widget.navigateGitHubAuthorization ?? platform.navigateGitHubAuthorization,
              consumeGitHubCompletion: widget.consumeGitHubCompletion ?? platform.consumeGitHubCompletion,
              openGitHubLink: widget.openGitHubLink ?? platform.openGitHubLink,
              themeMode: _themeMode,
              onThemeModeChanged: FeatureFlags.themeSelection ? _setThemeMode : null,
              onSurfaceStyleChanged: FeatureFlags.surfaceStyleSelection ? _setSurfaceStyle : null,
            )
          : null,
    );
  }
}
