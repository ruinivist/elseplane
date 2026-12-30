// Composes application dependencies, appearance, and root UI.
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
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  // ---------- State ----------

  late final _appearance = AppearanceController(
    offersThemeMode: FeatureFlags.themeSelection,
    offersSurfaceStyle: FeatureFlags.surfaceStyleSelection,
    savedThemeMode: widget.initialThemeMode,
    savedSurfaceStyle: widget.initialSurfaceStyle,
    preferences: widget.preferences,
  );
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

  @override
  void dispose() {
    _appearance.dispose();
    super.dispose();
  }

  ThemeData _styledTheme(ThemeData theme) => theme.copyWith(
    extensions: [theme.extension<BTheme>()!.copyWith(surfaceStyle: _appearance.surfaceStyle)],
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
          );
    // Created outside the appearance listener, so a theme change does not rebuild the workspace itself.
    final home = route == null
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
          )
        : null;
    // Above MaterialApp because Settings opens on the root navigator. A shared canvas offers no
    // appearance choices, so its route provides null while the theme below still applies.
    return ChangeNotifierProvider<AppearanceController?>.value(
      value: route == null ? _appearance : null,
      child: ListenableBuilder(
        listenable: _appearance,
        builder: (context, _) => MaterialApp(
          key: ValueKey(route != null),
          title: 'elseplane',
          debugShowCheckedModeBanner: false,
          theme: _styledTheme(starlessLightThemeData),
          darkTheme: _styledTheme(starlessDarkThemeData),
          themeMode: _appearance.themeMode,
          // Colors the browser bar and the installed app's title bar.
          color: (_appearance.themeMode == ThemeMode.light ? starlessLightThemeData : starlessDarkThemeData)
              .scaffoldBackgroundColor,
          builder: (context, child) => Theme(
            data: _styledTheme(Theme.of(context)),
            child: child!,
          ),
          // An unnamed initial route lets the browser retain the share URL on refresh.
          onGenerateInitialRoutes: sharedHome == null ? null : (_) => [MaterialPageRoute<void>(builder: sharedHome)],
          routes: sharedHome == null ? const {} : {'/': sharedHome},
          home: home,
        ),
      ),
    );
  }
}
