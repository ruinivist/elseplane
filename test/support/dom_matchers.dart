// Browser-only matchers. Import them only from tests marked `@TestOn('browser')`.

import 'dart:js_interop';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart';

/// `isA<DOMException>()` accepts every JavaScript object, so this checks the real type and name.
Matcher throwsDomException(String name) => throwsA(
  predicate(
    (error) => error.isA<DOMException>() && (error! as DOMException).name == name,
    'a DOMException named $name',
  ),
);
