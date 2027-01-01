import 'dart:async';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_reference.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_fixtures.dart';

const _reference = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
final _first = Uint8List.fromList([1, 2, 3]);
final _second = Uint8List.fromList([1, 2, 4]);

void main() {
  late TestAttachmentStore store;
  late Attachments attachments;
  late List<String> added;

  setUp(() {
    store = TestAttachmentStore();
    attachments = Attachments(store);
    added = [];
    attachments.added.listen(added.add);
  });

  test('add stores each file under a new reference and announces it', () async {
    final one = await attachments.add(_first, 'png');
    final two = await attachments.add(_first, 'pdf');

    expect(isImageReference(one), isTrue);
    expect(isPdfReference(two), isTrue);
    expect(await attachments.read(one), _first);
    await pumpEventQueue();
    expect(added, [one, two]);
    await expectLater(attachments.add(_first, 'svg'), throwsFormatException);
    expect(store.files, hasLength(2));
  });

  test('adopt keeps the reference for the same bytes without writing again', () async {
    expect(await attachments.adopt(_reference, _first), _reference);
    expect(await attachments.adopt(_reference, Uint8List.fromList(_first)), _reference);

    await pumpEventQueue();
    expect(store.writes, [_reference]);
    expect(added, [_reference]);
  });

  test('adopt stores other bytes under one new reference, however often it runs', () async {
    await attachments.adopt(_reference, _first);
    final renamed = await attachments.adopt(_reference, _second);

    expect(renamed, isNot(_reference));
    expect(isImageReference(renamed), isTrue);
    expect(await attachments.adopt(_reference, _second), renamed);
    expect(await Attachments(store).adopt(_reference, _second), renamed);
    expect(store.files, {_reference: _first, renamed: _second});
    await pumpEventQueue();
    expect(added, [_reference, renamed]);
  });

  test('overlapping imports announce their files once the last one has ended', () async {
    final pause = Completer<void>();
    final longer = attachments.holdAdded(() async {
      await attachments.adopt(_reference, _first);
      await pause.future;
    });
    late String other;
    await attachments.holdAdded(() async => other = await attachments.add(_second, 'png'));
    await pumpEventQueue();
    expect(added, isEmpty);
    pause.complete();
    await longer;
    await pumpEventQueue();
    expect(added, unorderedEquals([_reference, other]));
  });

  test('adopting one reference twice at once keeps both files', () async {
    final paused = store.pauseNextWrite();
    final first = attachments.adopt(_reference, _first);
    await paused.started.future;
    final others = [attachments.adopt(_reference, _second), attachments.adopt(_reference, _second)];
    await pumpEventQueue();
    expect(store.writes, [_reference]);
    paused.release.complete();

    expect(await first, _reference);
    final renamed = (await Future.wait(others)).toSet().single;
    expect(store.files, {_reference: _first, renamed: _second});
    expect(store.writes, [_reference, renamed]);
  });

  test('a failed write is not announced and can be tried again', () async {
    store.failWrite = (_) => true;
    await expectLater(attachments.adopt(_reference, _first), throwsStateError);
    // A browser creates the file before it writes, so a failure leaves it empty.
    store
      ..files[_reference] = Uint8List(0)
      ..failWrite = (_) => false;
    expect(await attachments.read(_reference), isNull);

    expect(await attachments.adopt(_reference, _first), _reference);
    expect(await attachments.read(_reference), _first);
    await pumpEventQueue();
    expect(added, [_reference]);
  });

  test('accepts only references, never paths with folders', () async {
    await expectLater(attachments.read('Notes/$_reference'), throwsFormatException);
    await expectLater(attachments.adopt('Notes/$_reference', _first), throwsFormatException);
    expect(store.files, isEmpty);
  });
}
