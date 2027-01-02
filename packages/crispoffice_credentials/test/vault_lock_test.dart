import 'dart:ffi';
import 'dart:io';

import 'package:crispoffice_credentials/crispoffice_credentials_io.dart';
import 'package:crispoffice_credentials/src/posix_vault_lock.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

typedef _FdCall = Int32 Function(Int32);

void main() {
  test(
    'a forked descriptor cannot prolong a finished vault transaction',
    () async {
      final dir = await Directory.systemTemp.createTemp('vault-lock');
      addTearDown(() => dir.delete(recursive: true));
      final file = File(p.join(dir.path, 'vault.json'));
      final backend = FileStorageBackend(file);
      final lockFile = await File('${file.path}.lock').create();
      final libc = DynamicLibrary.process();
      final dup = libc.lookupFunction<_FdCall, int Function(int)>('dup');
      final close = libc.lookupFunction<_FdCall, int Function(int)>('close');

      final lock = PosixVaultLock.acquire(lockFile.path);
      try {
        // dup shares the open file description, just as fork does before exec.
        final copy = dup(lock.descriptor);
        expect(copy, isNonNegative);
        addTearDown(() => close(copy));
        await expectLater(backend.allKeys(), throwsStateError);
      } finally {
        lock.close();
      }
      // The copy is still open, but the transaction has ended.
      expect(await backend.allKeys(), isEmpty);
    },
    skip: Platform.isWindows,
  );
}
