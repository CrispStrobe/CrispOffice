import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

// The first scenario also compiles Dart and its native assets. The tests
// enforce their own shorter deadline once the fixture process has started.
const nativeCrashTestTimeout = Timeout(Duration(minutes: 8));

/// Builds each fixture once per suite with the same native asset hooks as the
/// test runner. Each scenario still starts and kills a fresh OS process.
final class NativeCrashFixture {
  NativeCrashFixture(this.name);

  final String name;
  Future<String>? _executable;
  Directory? _output;

  Future<Process> start(List<String> arguments) async {
    return Process.start(await (_executable ??= _build()), arguments);
  }

  Future<String> _build() async {
    final library = await Isolate.resolvePackageUri(
      Uri.parse('package:quds_mail_store/quds_mail_store.dart'),
    );
    final package = File.fromUri(library!).parent.parent;
    final output = _output = await Directory.systemTemp.createTemp(
      'mail-crash-fixture-',
    );
    // The test runner can be dartvm rather than the SDK's Dart CLI.
    final dart = p.join(p.dirname(Platform.resolvedExecutable), 'dart');
    final build = await Process.run(dart, [
      'build',
      'cli',
      '--target',
      'tool/$name.dart',
      '--output',
      output.path,
    ], workingDirectory: package.path);
    if (build.exitCode != 0) {
      throw StateError(
        'Building $name failed (exit ${build.exitCode}).\n'
        '${build.stdout}\n${build.stderr}',
      );
    }
    return p.join(output.path, 'bundle', 'bin', name);
  }

  Future<void> close() async {
    await _output?.delete(recursive: true);
  }
}
