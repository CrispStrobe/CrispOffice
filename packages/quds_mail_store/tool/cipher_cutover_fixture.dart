import 'dart:io';
import 'dart:typed_data';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store_cipher_migration.dart';

Future<void> main(List<String> arguments) async {
  final checkpoint = NativeMailCipherCutoverCheckpoint.values.byName(
    arguments[1],
  );
  final result = await cutoverNativeMailStoreEncryption(
    appDirectory: Directory(arguments[0]),
    profile: MailProfileId('cipher-fixture', hostId: 'office-test'),
    encryptionKey: Uint8List.fromList(List.generate(32, (index) => index + 10)),
    faultInjector: (phase) {
      // Terminate from the worker isolate before any finally block runs.
      if (phase == checkpoint) exit(70 + phase.index);
    },
  );
  if (result case MailFailure(:final problem)) {
    stderr.writeln(problem.code.name);
  }
  exit(1);
}
