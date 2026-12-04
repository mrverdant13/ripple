/// One [runProcess] child that records a stdin line.
///
/// Not a `*_test.dart` file, so coverde optimize-tests does not pick it up.
/// The test starts this process under `script` so stdin is a real terminal.
/// `--capture` is the grandchild: it writes `got:` plus the line it read.
library;

import 'dart:io';

import 'package:ripple_cli/src/exec.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && args.first == '--capture') {
    if (args.length != 2) {
      stderr.writeln('usage: terminal_stdin_forward --capture <outfile>');
      exit(64);
    }
    final line = stdin.readLineSync() ?? '';
    File(args[1]).writeAsStringSync('got:$line');
    return;
  }
  if (args.length != 1) {
    stderr.writeln('usage: terminal_stdin_forward <outfile>');
    exit(64);
  }

  final result = await runProcess(
    [
      Platform.resolvedExecutable,
      Platform.script.toFilePath(),
      '--capture',
      args.single,
    ],
    workingDirectory: Directory.current.path,
  );
  exit(result.exitCode);
}
