// Measures one line of text the way Text draws it.
// Used by controls that need their width before they are laid out.

import 'package:flutter/widgets.dart';

double textWidth(BuildContext context, String text, TextStyle style) => TextPainter.computeWidth(
  text: TextSpan(
    text: text,
    style: DefaultTextStyle.of(context).style
        .merge(style)
        .copyWith(
          fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
          letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
          wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
        ),
  ),
  textDirection: Directionality.of(context),
  textScaler: MediaQuery.textScalerOf(context),
  locale: Localizations.maybeLocaleOf(context),
);
