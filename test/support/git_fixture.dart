import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs Git in a temporary repository and returns its trimmed output.
String runGit(String directory, List<String> args) {
  final result = Process.runSync('git', args, workingDirectory: directory);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return result.stdout.toString().trimRight();
}

/// Commits the current contents of [root] and pushes them to a new local bare [remote].
/// Settings stay in the repository, so the user's Git configuration is never changed.
void createGitRepository(String root, String remote, {String remoteBranch = 'main'}) {
  void git(List<String> args) => runGit(root, args);
  git(['init', '-b', 'main']);
  git(['init', '--bare', '-b', remoteBranch, remote]);
  git(['config', 'user.name', 'Test']);
  git(['config', 'user.email', 'test@example.invalid']);
  git(['config', 'commit.gpgSign', 'false']);
  git(['config', 'core.hooksPath', '$root/.git/hooks']);
  git(['remote', 'add', 'origin', remote]);
  git(['add', '.']);
  git(['commit', '--allow-empty', '-m', 'initial']);
  git(['push', '-u', 'origin', 'main:$remoteBranch']);
}

File writeExecutable(String path, String script) {
  final file = File(path)..writeAsStringSync('#!/bin/sh\n$script\n');
  expect(Process.runSync('chmod', ['+x', path]).exitCode, 0);
  return file;
}
