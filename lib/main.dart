// Initializes Flutter and starts the application.
// App composition and appearance ownership belong to app/app.dart.

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/app_platform.dart';
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/jetbrains-mono/OFL.txt');
    yield LicenseEntryWithLineBreaks(['JetBrains Mono'], license);
  });
  try {
    await _start();
  } on Object catch (error) {
    if (kIsWeb) rethrow;
    debugPrint('Could not open the local library: $error');
    runApp(
      const ColoredBox(
        // ignore: theme_lints/raw_color, no theme exists when startup fails
        color: Color(0xff202020),
        child: Center(
          child: Text(
            'Could not open the local library. Close any other Elseplane window and check storage access.',
            textDirection: TextDirection.ltr,
            // ignore: theme_lints/raw_color, no theme exists when startup fails
            style: TextStyle(color: Color(0xffffffff)),
          ),
        ),
      ),
    );
  }
}

Future<void> _start() async {
  final preferences = SharedPreferencesAsync();
  final setup = await initializePlatform();
  runApp(
    ElseplaneApp(
      initialThemeMode: await loadThemeMode(preferences),
      initialSurfaceStyle: await loadSurfaceStyle(preferences),
      preferences: preferences,
      libraryStore: setup.library,
      attachmentStore: setup.attachments,
      publisher: setup.publisher,
      githubMediatorUrl: setup.mediatorUrl,
      githubAppSlug: setup.appSlug,
    ),
  );
}
