// Composes application dependencies, appearance, and root UI.
// Created by the Flutter entry point; Workspace connects feature lifetimes.

import 'package:elseplane/app/app_platform.dart' as platform;
import 'package:elseplane/app/platform_services.dart';
import 'package:elseplane/app/shared_canvas.dart';
import 'package:elseplane/app/workspace.dart';
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- Root application ----------

/// Hosts the canvas editor under the application theme.
/// Used as the root widget created by the application bootstrap.
class ElseplaneApp extends StatefulWidget {
  const ElseplaneApp({
    required this.services,
    this.initialTheme = defaultTheme,
    this.preferences,
    super.key,
  });

  final PlatformServices services;
  final ThemeDefinition initialTheme;
  final SharedPreferencesAsync? preferences;

  @override
  State<ElseplaneApp> createState() => _ElseplaneAppState();
}

class _ElseplaneAppState extends State<ElseplaneApp> {
  // ---------- State ----------

  late final _appearance = AppearanceController(
    theme: widget.initialTheme,
    preferences: widget.preferences,
  );
  late ShareRoute? _share = widget.services.share;

  void _openMyLibrary() {
    _share!.leave();
    setState(() => _share = null);
  }

  @override
  void initState() {
    super.initState();
    _appearance.addListener(() => platform.showPageTheme(_appearance.theme.id));
  }

  @override
  void dispose() {
    _appearance.dispose();
    super.dispose();
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final share = _share;
    final WidgetBuilder? sharedHome = share == null
        ? null
        : (_) => SharedCanvas(
            route: share.uri,
            projectFiles: widget.services.projectFiles,
            createHttpClient: share.createHttpClient,
            openLibrary: _openMyLibrary,
          );
    // Created outside the appearance listener, so a theme change does not rebuild the workspace itself.
    final home = share == null ? Workspace(services: widget.services) : null;
    // Above MaterialApp because Settings opens on the root navigator. A shared canvas offers no
    // appearance choices, so its route provides null while the theme below still applies.
    return ChangeNotifierProvider<AppearanceController?>.value(
      value: share == null ? _appearance : null,
      child: ListenableBuilder(
        listenable: _appearance,
        builder: (context, _) {
          final theme = _appearance.theme;
          return MaterialApp(
            key: ValueKey(share != null),
            title: 'elseplane',
            debugShowCheckedModeBanner: false,
            theme: buildThemeData(theme),
            themeAnimationStyle: AnimationStyle.noAnimation,
            color: theme.canvas,
            // Colors the browser bar and the installed app's title bar. Without it, MaterialApp clears that color.
            builder: (_, child) => AnnotatedRegion(
              value: SystemUiOverlayStyle(statusBarColor: theme.canvas),
              child: child!,
            ),
            // An unnamed initial route lets the browser retain the share URL on refresh.
            onGenerateInitialRoutes: sharedHome == null ? null : (_) => [MaterialPageRoute<void>(builder: sharedHome)],
            routes: sharedHome == null ? const {} : {'/': sharedHome},
            home: home,
          );
        },
      ),
    );
  }
}
