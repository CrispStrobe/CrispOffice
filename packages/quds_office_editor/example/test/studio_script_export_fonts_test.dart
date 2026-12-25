import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PDF export has a face for every script of the keyboards', () async {
    await StudioFiles.installBundledAssets();
    for (final text in const [
      'בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים',
      'ܒ݁ܪܺܫܺܝܬ݂ ܐܝܬܰܘܗ̱ܝ',
      'Ϩⲛ ⲧⲉϩⲟⲩⲉⲓⲧⲉ',
      'گچپژ ٹڈڑے ڭ',
      'ἐν ἀρχῇ ἦν ὁ λόγος',
    ]) {
      final fonts = StudioFiles.exportFontSetCovering([text]);
      final faces = [?fonts.primary, ...fonts.fallbacks];
      expect(
        text.runes.where(
          (rune) =>
              rune > 0x20 && !faces.any((face) => face.glyphIdFor(rune) != 0),
        ),
        isEmpty,
        reason: text,
      );
    }
  });
}
