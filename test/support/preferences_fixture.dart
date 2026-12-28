import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records every attempted string save. [onSave] can hold or fail one.
class TestPreferences extends Fake implements SharedPreferencesAsync {
  TestPreferences({this.onSave});

  final Future<void> Function(String key, String value)? onSave;
  final saves = <(String key, String value)>[];

  @override
  Future<void> setString(String key, String value) async {
    saves.add((key, value));
    await onSave?.call(key, value);
  }
}
