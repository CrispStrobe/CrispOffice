import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_engine/quds_office_engine.dart';

import '../lib/studio_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('workbook PDF fonts include the substitutes for pasted names', () async {
    await OfficeHostFonts.ensureRegistered();
    const pasted = '"Helvetica Neue"';
    final workbook = SmlWorkbook(
      styles: SmlStyleSheet.parse(
        '<styleSheet xmlns="${OfficeNamespaces.x}">'
        '<fonts count="1"><font><sz val="10"/>'
        '<name val="&quot;Helvetica Neue&quot;"/>'
        '</font></fonts></styleSheet>',
      ),
    );
    final fonts = StudioFiles.exportFontSetForWorkbook(
      workbook,
    ).forWorksheetPrint();
    final regular = fonts.resolve(0x57, family: pasted);
    final bold = fonts.resolve(0x57, family: pasted, weight: 700);
    expect(regular?.matches('Times New Roman'), isTrue);
    expect(bold?.matches('Helvetica'), isTrue);
    expect(bold?.weight, 700);
  });
}
