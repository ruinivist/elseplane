// Lists the themes people can choose in Settings and finds one by its saved id.
// docs/arch/theme.md says how to add one.

import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_definition.dart';

// ---------- Themes ----------

const ThemeDefinition defaultTheme = starlessDark;

/// In the order Settings shows them.
const List<ThemeDefinition> themes = [starlessDark, starlessLight];

/// Falls back to [defaultTheme], because a saved id can be missing or belong to no theme here.
ThemeDefinition themeById(String? id) => themes.firstWhere((theme) => theme.id == id, orElse: () => defaultTheme);
