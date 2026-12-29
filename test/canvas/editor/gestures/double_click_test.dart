// Verifies what counts as a double-click, and whose action it runs.

import 'package:elseplane/canvas/editor/gestures/double_click.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const position = Offset(50, 50);
  final target = Object();
  late DoubleClick doubleClick;
  late List<String> ran;
  late int pointer;

  setUp(() {
    doubleClick = DoubleClick();
    ran = [];
    pointer = 0;
  });

  // Flutter gives every press its own pointer.
  void press(int time, {String? action, Object? on, Offset at = position}) => doubleClick.press(
    PointerDownEvent(
      pointer: ++pointer,
      kind: PointerDeviceKind.mouse,
      position: at,
      timeStamp: Duration(milliseconds: time),
    ),
    target: on ?? target,
    action: action == null ? null : () => ran.add(action),
  );
  void move(Offset to) =>
      doubleClick.move(PointerMoveEvent(pointer: pointer, kind: PointerDeviceKind.mouse, position: to));
  bool release(int time, {Offset at = position}) => doubleClick.release(
    PointerUpEvent(
      pointer: pointer,
      kind: PointerDeviceKind.mouse,
      position: at,
      timeStamp: Duration(milliseconds: time),
    ),
  );
  bool click(int time, {String? action = 'open', Object? on, Offset at = position}) {
    press(time, action: action, on: on, at: at);
    return release(time + 20, at: at);
  }

  test('the second click runs its own action on release', () {
    expect(click(100, action: 'first'), isFalse);
    press(200, action: 'second');
    expect(ran, isEmpty);
    expect(release(220), isTrue);
    expect(ran, ['second']);
  });

  test('clicks must be close in time', () {
    click(100);
    expect(click(120 + kDoubleTapTimeout.inMilliseconds), isTrue);

    click(1000);
    expect(click(1020 + kDoubleTapTimeout.inMilliseconds + 1), isFalse);

    // Faster than any person: a bouncing button.
    click(2000);
    expect(click(2000 + kDoubleTapMinTime.inMilliseconds - 1), isFalse);
    expect(ran, hasLength(1));
  });

  test('clicks must be close together', () {
    click(100);
    expect(click(200, at: position + const Offset(kDoubleTapSlop, 0)), isTrue);

    click(1000);
    expect(click(1100, at: position + const Offset(kDoubleTapSlop + 1, 0)), isFalse);
  });

  for (final dragged in ['first', 'second']) {
    test('dragging the $dragged press away and back is not a click', () {
      press(100, action: 'open');
      if (dragged == 'first') {
        move(position + const Offset(30, 0));
        move(position);
      }
      expect(release(120), isFalse);
      press(200, action: 'open');
      if (dragged == 'second') {
        move(position + const Offset(30, 0));
        move(position);
      }
      expect(release(220), isFalse);
      expect(ran, isEmpty);
    });
  }

  test('a tiny movement is still a click, but a release far away is not', () {
    click(100);
    press(200, action: 'open');
    move(position + const Offset(1, 0));
    expect(release(220), isTrue);

    click(1000);
    press(1100, action: 'open');
    expect(release(1120, at: position + const Offset(30, 0)), isFalse);
  });

  test('two targets do not pair, but the second click can start a new pair', () {
    final other = Object();
    click(100);
    expect(click(200, on: other), isFalse);
    expect(click(300, on: other), isTrue);
  });

  test('the innermost widget owns the press', () {
    void nestedClick(int time, {required String? inner}) {
      press(time, action: inner);
      for (final outer in ['element', 'canvas']) {
        doubleClick.press(
          PointerDownEvent(pointer: pointer, kind: PointerDeviceKind.mouse, position: position),
          target: target,
          action: () => ran.add(outer),
        );
      }
      release(time + 20);
    }

    nestedClick(100, inner: 'title');
    nestedClick(200, inner: 'title');
    expect(ran, ['title']);

    nestedClick(1000, inner: null);
    nestedClick(1100, inner: null);
    expect(ran, ['title']);
  });

  test('a press without an action ends the pair', () {
    click(100);
    expect(click(200, action: null), isFalse);
    expect(click(300), isFalse);
    expect(ran, isEmpty);
  });

  test('a canceled press stays taken by the widget that reported it', () {
    click(100);
    press(200, action: 'open');
    doubleClick
      ..cancel()
      ..press(
        PointerDownEvent(pointer: pointer, position: position, timeStamp: const Duration(milliseconds: 200)),
        target: target,
        action: () => ran.add('outer'),
      );
    expect(release(220), isFalse);
    expect(click(300), isFalse);
    expect(ran, isEmpty);
  });

  test('canceling between clicks ends the pair', () {
    click(100);
    doubleClick.cancel();
    expect(click(200), isFalse);
  });

  test('a third click starts over', () {
    click(100);
    expect(click(200), isTrue);
    expect(click(300), isFalse);
    expect(click(400), isTrue);
    expect(ran, hasLength(2));
  });

  test('only the pressed target is reported while it can still be a click', () {
    press(100, action: 'open');
    expect(doubleClick.pressOn(target)?.position, position);
    expect(doubleClick.pressOn(Object()), isNull);
    move(position + const Offset(30, 0));
    expect(doubleClick.pressOn(target), isNull);
  });
}
