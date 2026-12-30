@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:quds_office_studio/studio_recovery_web.dart';
import 'package:test/test.dart';

void main() {
  test(
    'browser recovery survives reopening, replaces one version and deletes it',
    () async {
      final first = browserRecovery();
      final id = await first.write('مراجعة.docx', Uint8List.fromList([1, 2]));
      addTearDown(() => first.deleteById(id));
      final next = browserRecovery();
      final copy = (await next.list()).singleWhere((c) => c.id == id);
      expect(copy.name, 'مراجعة.docx');
      expect(await next.read(copy), [1, 2]);
      await first.write('مراجعة.docx', Uint8List.fromList([3]), id: id);
      expect(await next.read(copy), [3]);
      await first.delete(copy);
      expect((await next.list()).where((c) => c.id == id), isEmpty);
      await expectLater(next.read(copy), throwsFormatException);
    },
  );
}
