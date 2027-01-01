@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:elseplane/sync/publishing/git_repository_native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/error_matchers.dart';
import '../../support/git_fixture.dart';

final Matcher _unsupportedRouting = failsWith('Use one remote upstream');
final Matcher _targetChanged = failsWith('The branch, destination or commit changed');
final Matcher _mirrorChanged = failsWith('The Elseplane files changed or contain unsafe entries');
final Matcher _indexBusy = failsWith('Resolve staged changes, conflicts or unfinished Git operations');

void main() {
  late Directory temp;
  late String root;
  late String remote;
  late GitRepository repo;

  String git(List<String> args, {bool bare = false}) => runGit(bare ? remote : root, args);

  File write(String path, String text) => File('$root/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  const name = 'Home [1].json';
  const path = 'Elseplane/$name';
  final files = {name: sha256.convert(utf8.encode('saved')).toString()};
  Future<GitPreview> preview() => repo.preview(files, {});

  setUp(() {
    temp = Directory.systemTemp.createTempSync('publishing');
    root = (Directory('${temp.path}/local checkout')..createSync()).path;
    remote = '${temp.path}/remote.git';
    write('outside', 'original');
    createGitRepository(root, remote, remoteBranch: 'published');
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
    await expectLater(repo.commit(plan, '  '), failsWith('nonblank message'));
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
    await expectLater(repo.preview({}, {}), _mirrorChanged);
    final deletion = await repo.preview({}, {name});
    expect(deletion.changes, [path]);
    await repo.commit(deletion, 'delete');
    expect(git(['ls-tree', 'HEAD', 'Elseplane']), isEmpty);
  });

  test('tracked but absent subtree, detached HEAD and switched branch block publication', () async {
    final plan = await preview();
    git(['switch', '-c', 'other', '--track', 'origin/published']);
    await expectLater(repo.commit(plan, 'wrong branch'), _targetChanged);
    git(['switch', '--detach']);
    await expectLater(repo.inspect(), failsWith('Check out a branch'));
    git(['switch', 'main']);
    await repo.commit(plan, 'first');
    File('$root/$path').deleteSync();
    await expectLater(repo.inspect(initial: true), failsWith('Git already tracks Elseplane'));
  });

  test('external edits, added files, nested repositories and staged changes stop before add', () async {
    final plan = await preview();
    write(path, 'external');
    await expectLater(repo.commit(plan, 'changed'), _mirrorChanged);
    write(path, 'saved');
    write('Elseplane/new', 'unknown');
    await expectLater(preview(), _mirrorChanged);
    File('$root/Elseplane/new').deleteSync();
    Directory('$root/Elseplane/nested/.git').createSync(recursive: true);
    await expectLater(preview(), _mirrorChanged);
    Directory('$root/Elseplane/nested/.git').deleteSync();
    write('outside', 'staged');
    git(['add', 'outside']);
    await expectLater(repo.commit(plan, 'unexpected'), _indexBusy);
    expect(git(['diff', '--cached', '--name-only']), 'outside');
  });

  test('ignored output and operations in progress block staging', () async {
    write('.gitignore', 'Elseplane/\n');
    await expectLater(preview(), failsWith('Git ignores mirror files'));
    File('$root/.gitignore').deleteSync();
    write('.git/MERGE_HEAD', '${git(['rev-parse', 'HEAD'])}\n');
    await expectLater(preview(), _indexBusy);
    expect(git(['diff', '--cached', '--name-only']), isEmpty);
  });

  test('ambiguous push destinations and mirror remotes are unsupported', () async {
    git(['remote', 'set-url', '--add', '--push', 'origin', remote]);
    git(['remote', 'set-url', '--add', '--push', 'origin', '$remote-secret']);
    await expectLater(repo.inspect(), failsWith('Use one remote upstream', withoutDisclosing: 'secret'));
    git(['config', '--unset-all', 'remote.origin.pushurl']);
    git(['config', 'remote.origin.mirror', 'true']);
    await expectLater(repo.inspect(), _unsupportedRouting);
  });

  test('filter conversion leaves staged bytes for inspection without a commit', () async {
    write('.gitattributes', '*.json filter=change\n');
    git(['config', 'filter.change.clean', 'tr a-z A-Z']);
    final plan = await preview();
    await expectLater(repo.commit(plan, 'filtered'), failsWith('Staged files differ from the preview'));
    expect(git(['show', ':$path']), 'SAVED');
    expect(git(['rev-parse', 'HEAD']), plan.target.head);
  });

  test('a late worktree edit is not reread during commit; prompts cannot read stdin', () async {
    final plan = await preview();
    writeExecutable('$root/.git/hooks/pre-commit', '''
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
    await expectLater(repo.push(plan.target, oid), _targetChanged);
    expect(git(['rev-parse', 'HEAD'], bare: true), plan.target.head);
  });

  test('a diverged remote is reported and left unchanged', () async {
    final plan = await preview();
    final oid = await repo.commit(plan, 'publish');
    final other = (Directory('${temp.path}/other')..createSync()).path;
    runGit(other, ['clone', '--branch', 'published', remote, '.']);
    runGit(other, [
      '-c',
      'user.name=Other',
      '-c',
      'user.email=other@example.invalid',
      '-c',
      'commit.gpgSign=false',
      'commit',
      '--allow-empty',
      '-m',
      'theirs',
    ]);
    runGit(other, ['push']);
    final theirs = git(['rev-parse', 'HEAD'], bare: true);
    await expectLater(
      repo.push(plan.target, oid),
      failsWith('Remote history changed. Reconcile it outside Elseplane.'),
    );
    expect(git(['rev-parse', 'HEAD'], bare: true), theirs);
    expect(git(['rev-parse', 'HEAD']), oid);
  });

  test('a commit that reaches the remote during the push is never overwritten', () async {
    final plan = await preview();
    final oid = await repo.commit(plan, 'publish');
    final theirs = git([
      '-c',
      'user.name=Other',
      '-c',
      'user.email=other@example.invalid',
      'commit-tree',
      'HEAD^{tree}',
      '-p',
      'HEAD',
      '-m',
      'theirs',
    ], bare: true);
    final receive = '${temp.path}/receive-pack';
    // Git runs this only for the push itself, after the remote branch was checked.
    writeExecutable(receive, 'git -C "\$1" update-ref refs/heads/published $theirs\nexec git receive-pack "\$1"');
    git(['config', 'remote.origin.receivepack', receive]);
    await expectLater(
      repo.push(plan.target, oid),
      failsWith('Remote history changed. Reconcile it outside Elseplane.'),
    );
    expect(git(['rev-parse', 'HEAD'], bare: true), theirs);
    expect(git(['rev-parse', 'HEAD']), oid);
  });

  test('authentication and connection failures are explained separately', () async {
    final script = '${temp.path}/transport';
    // The ext transport runs a local script, so Git reports a failure without any network access.
    git(['config', 'protocol.ext.allow', 'always']);
    git(['remote', 'set-url', 'origin', 'ext::$script']);
    final target = await repo.inspect();
    const authentication = 'Git authentication failed. Check your system credentials.';
    const offline = 'Cannot reach the Git remote. Check your connection.';
    for (final (diagnostic, explanation) in [
      ('git@example.invalid: Permission denied (publickey).', authentication),
      ("fatal: Authentication failed for 'https://example.invalid/library.git/'", authentication),
      (
        "fatal: could not read Username for 'https://example.invalid': terminal prompts disabled",
        authentication,
      ),
      ('ssh: Could not resolve hostname example.invalid: Name or service not known', offline),
      (
        "fatal: unable to access 'https://example.invalid/': Failed to connect to example.invalid port 443",
        offline,
      ),
      ('ssh: connect to host example.invalid port 22: Network is unreachable', offline),
      ('fatal: the remote end hung up unexpectedly', 'Cannot verify the remote branch.'),
    ]) {
      writeExecutable(script, 'cat >&2 <<"EOF"\n$diagnostic\nEOF\nexit 1');
      await expectLater(
        repo.push(target, target.head),
        failsWith(explanation, withoutDisclosing: 'example.invalid'),
        reason: diagnostic,
      );
    }
  });

  test('process startup failures do not disclose paths', () async {
    await expectLater(
      GitRepository('$root/private-missing-folder').inspect(),
      failsWith('Cannot start Git', withoutDisclosing: root),
    );
  });

  test('hook changes to index fail verification even if commit succeeds', () async {
    final plan = await preview();
    writeExecutable('$root/.git/hooks/pre-commit', 'echo changed > outside\ngit add outside');
    await expectLater(repo.commit(plan, 'hook'), failsWith('differs from the preview'));
    expect(git(['show', 'HEAD:outside']), 'changed');
    expect(git(['rev-parse', 'HEAD'], bare: true), plan.target.head);
  });

  test('retry pushes original commit despite later edits; accepted tip skips hooks; changed HEAD stops', () async {
    final plan = await preview();
    final oid = await repo.commit(plan, 'publish');
    final reject = '$remote/hooks/pre-receive';
    writeExecutable(reject, 'exit 1');
    await expectLater(repo.push(plan.target, oid), failsWith('Git rejected the push'));
    expect(git(['rev-parse', 'HEAD'], bare: true), plan.target.head);
    write(path, 'next revision');
    File(reject).deleteSync();
    await repo.push(plan.target, oid);
    expect(git(['show', 'HEAD:$path'], bare: true), 'saved');
    writeExecutable('$root/.git/hooks/pre-push', 'exit 1');
    await repo.push(plan.target, oid);
    git(['commit', '--allow-empty', '-m', 'external']);
    await expectLater(repo.push(plan.target, oid), _targetChanged);
    expect(git(['rev-parse', 'HEAD'], bare: true), oid);
  });
}
