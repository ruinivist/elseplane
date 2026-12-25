# What should extensions mean for Elseplane?

Reviewed: 2026-12-25

## Current direction

Official builds would contain the Elseplane core and optional **core
extensions** compiled into the same app. The goal is to keep feature code
together and let users turn off tools they don't use. Third-party authors
would need to build and distribute their own version of Elseplane. Restarting
an official build can't add code that wasn't compiled into it.

For example, a calculator extension could own its keypad and arithmetic.
Turning it off could hide the tool for adding calculators, but the code would
still ship with the app. The [core](../arch/editor-lifecycles.md) would still
own moving a node, undoing edits, and saving the canvas.

## If we revisit third-party extensions

Both options are out of scope for now. The preference is to keep extension
development in Dart across web and Linux.

1. Revisit [Dart Dynamic Modules](https://github.com/dart-lang/sdk/blob/3.15.0-235.1.beta/pkg/dynamic_modules/README.md)
   first if the Dart team ships production support for both Flutter targets.
   At review time, the experiment required a custom SDK build, and the team
   wasn't prioritizing web support. Switching to Flutter beta wasn't enough.
2. If official support doesn't meet those needs, consider
   [`dart_eval`](https://pub.dev/packages/dart_eval), a third-party Dart
   interpreter. For a custom widget like the calculator, we'd also need to
   check [Flutter widget support](https://pub.dev/packages/flutter_eval).

This comparison used SDK and package documentation. Neither runtime was
tested in Elseplane.
