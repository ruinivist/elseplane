@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:elseplane/publishing/git_repository_native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late String root;
  late String remote;
  late GitRepository repo;

  String git(List<String> args, {bool bare = false}) {
    final result = Process.runSync('git', args, workingDirectory: bare ? remote : root);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return result.stdout.toString().trimRight();
  }

  File write(String path, String text) => File('$root/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  void hook(String path, String script) {
    File(path).writeAsStringSync('#!/bin/sh\n$script\n');
    expect(Process.runSync('chmod', ['+x', path]).exitCode, 0);
  }

  const name = 'Home [1].json';
  const path = 'Elseplane/$name';
  final files = {name: sha256.convert(utf8.encode('saved')).toString()};
  Future<GitPreview> preview() => repo.preview(files, {});

  setUp(() {
    temp = Directory.systemTemp.createTempSync('publishing');
    root = (Directory('${temp.path}/local checkout')..createSync()).path;
    remote = '${temp.path}/remote.git';
    git(['init', '-b', 'main']);
    git(['init', '--bare', '-b', 'published', remote]);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.hooksPath', '$root/.git/hooks']);
    git(['remote', 'add', 'origin', remote]);
    write('outside', 'original');
    git(['add', 'outside']);
    git(['commit', '-m', 'initial']);
    git(['push', '-u', 'origin', 'main:published']);
    write(path, 'saved');
    repo = GitRepository(root);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('preview leaves index untouched; commit and push only literal owned paths and one branch', () async {
    write('outside', 'unstaged');
    final before = await repo.inspect(initial: true);
    expect(before.branch, 'main');
    expect(before.remote, 'origin');
    expect(before.targetBranch, 'published');
    expect(before.binding, isNot(contains(remote)));
    final plan = await preview();
    expect(plan.changes, [path]);
    expect(plan.outgoing, isFalse);
    expect(git(['diff', '--cached', '--name-only']), isEmpty);
    await expectLater(repo.commit(plan, '  '), throwsException);
    final oid = await repo.commit(plan, 'publish');
    expect(git(['show', 'HEAD:outside']), 'original');
    expect(git(['show', 'HEAD:$path']), 'saved');
    expect((await preview()).outgoing, isTrue);
    git(['config', 'push.followTags', 'true']);
    git(['tag', '-a', 'private', '-m', 'private']);
    await repo.push(plan.target, oid);
    expect(git(['show-ref'], bare: true), '$oid refs/heads/published');
    expect((await preview()).outgoing, isFalse);
    File('$root/$path').deleteSync();
    await expectLater(repo.preview({}, {}), throwsException);
    final deletion = await repo.preview({}, {name});
    expect(deletion.changes, [path]);
    await repo.commit(deletion, 'delete');
    expect(git(['ls-tree', 'HEAD', 'Elseplane']), isEmpty);
  });

  test('tracked but absent subtree, detached HEAD and switched branch block publication', () async {
    final plan = await preview();
    git(['switch', '-c', 'other', '--track', 'origin/published']);
    await expectLater(repo.commit(plan, 'wrong branch'), throwsException);
    git(['switch', '--detach']);
    await expectLater(repo.inspect(), throwsException);
    git(['switch', 'main']);
    await repo.commit(plan, 'first');
    File('$root/$path').deleteSync();
    await expectLater(repo.inspect(initial: true), throwsException);
  });

  test('external edits, added files, nested repositories and staged changes stop before add', () async {
    final plan = await preview();
    write(path, 'external');
    await expectLater(repo.commit(plan, 'changed'), throwsException);
    write(path, 'saved');
    write('Elseplane/new', 'unknown');
    await expectLater(preview(), throwsException);
    File('$root/Elseplane/new').deleteSync();
    Directory('$root/Elseplane/nested/.git').createSync(recursive: true);
    await expectLater(preview(), throwsException);
    Directory('$root/Elseplane/nested/.git').deleteSync();
    write('outside', 'staged');
    git(['add', 'outside']);
    await expectLater(repo.commit(plan, 'unexpected'), throwsException);
    expect(git(['diff', '--cached', '--name-only']), 'outside');
  });

  test('ignored output and operations in progress block staging', () async {
    write('.gitignore', 'Elseplane/\n');
    await expectLater(preview(), throwsException);
    File('$root/.gitignore').deleteSync();
    write('.git/MERGE_HEAD', '${git(['rev-parse', 'HEAD'])}\n');
    await expectLater(preview(), throwsException);
    expect(git(['diff', '--cached', '--name-only']), isEmpty);
  });

  test('ambiguous push destinations and mirror remotes are unsupported', () async {
    git(['remote', 'set-url', '--add', '--push', 'origin', remote]);
    git(['remote', 'set-url', '--add', '--push', 'origin', '$remote-secret']);
    await expectLater(repo.inspect(), throwsA(predicate<Object>((e) => !e.toString().contains('secret'))));
    git(['config', '--unset-all', 'remote.origin.pushurl']);
    git(['config', 'remote.origin.mirror', 'true']);
    await expectLater(repo.inspect(), throwsException);
  });

  test('filter conversion leaves staged bytes for inspection without a commit', () async {
    write('.gitattributes', '*.json filter=change\n');
    git(['config', 'filter.change.clean', 'tr a-z A-Z']);
    final plan = await preview();
    await expectLater(repo.commit(plan, 'filtered'), throwsException);
    expect(git(['show', ':$path']), 'SAVED');
    expect(git(['rev-parse', 'HEAD']), plan.target.head);
  });

  test('a late worktree edit is not reread during commit; prompts cannot read stdin', () async {
    final plan = await preview();
    hook('$root/.git/hooks/pre-commit', '''
test "\$GIT_TERMINAL_PROMPT" = 0 || exit 1
if read answer; then exit 1; fi
echo late > "$path"
''');
    final oid = await repo.commit(plan, 'verified index');
    expect(git(['show', '$oid:$path']), 'saved');
    expect(File('$root/$path').readAsStringSync(), 'late\n');
  });

  test('a changed remote URL invalidates a confirmed destination', () async {
    final plan = await preview();
    final oid = await repo.commit(plan, 'publish');
    git(['remote', 'set-url', 'origin', '$remote/']);
    await expectLater(repo.push(plan.target, oid), throwsException);
    expect(git(['rev-parse', 'HEAD'], bare: true), plan.target.head);
  });

  test('process startup failures do not disclose paths', () async {
    await expectLater(
      GitRepository('$root/private-missing-folder').inspect(),
      throwsA(predicate<Object>((e) => e.toString().contains('Cannot start Git') && !e.toString().contains(root))),
    );
  });

  test('hook changes to index fail verification even if commit succeeds', () async {
    final plan = await preview();
    hook('$root/.git/hooks/pre-commit', 'echo changed > outside\ngit add outside');
    await expectLater(repo.commit(plan, 'hook'), throwsException);
    expect(git(['show', 'HEAD:outside']), 'changed');
    expect(git(['rev-parse', 'HEAD'], bare: true), plan.target.head);
  });

  test('retry pushes original commit despite later edits; accepted tip skips hooks; changed HEAD stops', () async {
    final plan = await preview();
    final oid = await repo.commit(plan, 'publish');
    final reject = '$remote/hooks/pre-receive';
    hook(reject, 'exit 1');
    await expectLater(repo.push(plan.target, oid), throwsException);
    expect(git(['rev-parse', 'HEAD'], bare: true), plan.target.head);
    write(path, 'next revision');
    File(reject).deleteSync();
    await repo.push(plan.target, oid);
    expect(git(['show', 'HEAD:$path'], bare: true), 'saved');
    hook('$root/.git/hooks/pre-push', 'exit 1');
    await repo.push(plan.target, oid);
    git(['commit', '--allow-empty', '-m', 'external']);
    await expectLater(repo.push(plan.target, oid), throwsException);
    expect(git(['rev-parse', 'HEAD'], bare: true), oid);
  });
}
