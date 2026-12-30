// Scrolls a list of equally tall rows to the one the arrow keys chose.
// Used by Find and by dropdowns with a search field, whose rows never take focus.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Scrolls just far enough to show row [index] of [count] once the list has laid them out.
/// The list needs a new key when its rows change. Otherwise Flutter can keep the old scroll range,
/// and the row height worked out from it is wrong.
void revealRow(ScrollController controller, int index, int count) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!controller.hasClients) return;
    final position = controller.position;
    final viewport = position.viewportDimension;
    final height = (position.maxScrollExtent + viewport) / count;
    controller.jumpTo(math.min(index * height, math.max(position.pixels, (index + 1) * height - viewport)));
  });
}
