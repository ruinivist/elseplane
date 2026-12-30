// Shows news or a problem inside the panel it belongs to.
// Used by Settings, its Sync section and Explorer.

import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

class InlineStatus extends StatelessWidget {
  const InlineStatus(this.message, {this.error = true, super.key});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final BTheme(:typo, :colors) = BTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: BSpacing.related),
      child: Semantics(
        liveRegion: true,
        child: Text(message, style: typo.body.copyWith(color: error ? colors.danger : colors.secondary)),
      ),
    );
  }
}
