/// Two sequential [runProcess] children, for the macOS stdin-EOF hang.
///
/// Not a `*_test.dart` file, so coverde optimize-tests does not pick it up.
/// The test starts this process with stdin on the null device (`/dev/null`
/// or `NUL`). Parent stdin must already be that device before `main`.
///
/// Each child listens to its own stdin and runs a grandchild. That is the
/// case where a closed parent fd 0 makes `Process.exitCode` stay pending.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:ripple_cli/src/exec.dart';

Future<void> main(List<String> args) async {
  final root = Directory.current.path;
  if (args.contains('--child')) {
    await _listenAndRunGrandchild(root);
    return;
  }

  final command = [
    Platform.resolvedExecutable,
    p.join(root, 'test', 'helpers', 'stdin_eof_children.dart'),
    '--child',
  ];
  final first = await runProcess(command, workingDirectory: root);
  stdout.writeln('first ${first.exitCode}');
  final second = await runProcess(command, workingDirectory: root);
  stdout.writeln('second ${second.exitCode}');
}

Future<void> _listenAndRunGrandchild(String root) async {
  final subscription = stdin.listen((_) {}, onError: (_) {});
  try {
    final result = await Process.run(Platform.resolvedExecutable, [
      p.join(root, 'test', 'helpers', 'probe.dart'),
      'exit',
      '0',
    ]);
    if (result.exitCode != 0) {
      exit(result.exitCode);
    }
  } finally {
    await subscription.cancel();
  }
}
