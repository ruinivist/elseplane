import 'package:flutter_test/flutter_test.dart';

Matcher throwsFormatExceptionWith(String message) =>
    throwsA(isA<FormatException>().having((error) => error.message, 'message', message));

Matcher throwsStateErrorWith(String message) =>
    throwsA(isA<StateError>().having((error) => error.message, 'message', message));

/// Matches the explanation shown to the user, so each case proves its own guard.
Matcher failsWith(String explanation, {String? withoutDisclosing}) {
  final failure = isA<Exception>().having((error) => error.toString(), 'explanation', contains(explanation));
  return throwsA(
    withoutDisclosing == null
        ? failure
        : failure.having((error) => error.toString(), 'explanation', isNot(contains(withoutDisclosing))),
  );
}
