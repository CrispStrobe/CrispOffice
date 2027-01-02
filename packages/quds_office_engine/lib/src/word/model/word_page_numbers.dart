import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../serial/word_property_io.dart';
import 'wml_document.dart';
import 'word_notes.dart';

/// The numbers of a page: what the fields for them show in its header, its
/// footer and the shapes there.
final class WordPageNumbers {
  const WordPageNumbers({
    required this.number,
    required this.pages,
    this.section = 1,
    int? sectionPages,
    this.format = 'decimal',
  }) : sectionPages = sectionPages ?? pages;

  /// The number that the page shows. It can begin anew in a section.
  final int number;

  /// How many pages there are in the document, and in its section.
  final int pages;
  final int sectionPages;

  /// The number of the section.
  final int section;

  /// How the section writes page numbers, as `w:pgNumType` names it.
  final String format;

  static final _settings = Expando<({int? start, String format})>();

  /// With which number the pages of [section] begin, if they don't go on from
  /// those before, and how they are written.
  static ({int? start, String format}) of(WmlSection section) {
    const none = (start: null, format: 'decimal');
    final source = section.sourceProperties;
    if (source == null) return none;
    return _settings[source] ??= () {
      if (!source.xml.contains('pgNumType')) return none;
      final XmlElement? type;
      try {
        type = WordPropertyIo.parse(
          source.xml,
          'sectPr',
        ).firstChild('pgNumType', namespaceUri: OfficeNamespaces.w);
      } on FormatException {
        return none;
      }
      String? value(String name) =>
          type?.getAttribute(name, namespaceUri: OfficeNamespaces.w);
      return (
        start: int.tryParse(value('start') ?? ''),
        format: value('fmt') ?? 'decimal',
      );
    }();
  }

  /// What a field with this [instruction] shows, or null if it is not one for
  /// the number of pages, or has a form that is not known here.
  String? valueOf(String? instruction) {
    final words = (instruction ?? '').trim().split(RegExp(r'\s+'));
    final (value, own) = switch (words.first.toUpperCase()) {
      'PAGE' => (number, format),
      'NUMPAGES' => (pages, 'decimal'),
      'SECTIONPAGES' => (sectionPages, 'decimal'),
      'SECTION' => (section, 'decimal'),
      _ => (null, ''),
    };
    if (value == null) return null;
    var form = own;
    for (var i = 1; i < words.length; i += 2) {
      if (words[i] != r'\*' || i + 1 == words.length) return null;
      switch (words[i + 1]) {
        case 'roman':
          form = 'lowerRoman';
        case 'ROMAN' || 'Roman':
          form = 'upperRoman';
        case 'alphabetic':
          form = 'lowerLetter';
        case 'ALPHABETIC' || 'Alphabetic':
          form = 'upperLetter';
        case final name:
          switch (name.toUpperCase()) {
            case 'ARABIC':
              form = 'decimal';
            case 'ARABICDASH':
              form = 'numberInDash';
            case 'HEBREW1':
              form = 'hebrew1';
            case 'HEBREW2':
              form = 'hebrew2';
            case 'ARABICALPHA':
              form = 'arabicAlpha';
            case 'ARABICABJAD':
              form = 'arabicAbjad';
            case 'MERGEFORMAT' || 'CHARFORMAT':
              break;
            default:
              return null;
          }
      }
    }
    return written(value, form);
  }

  /// [number] as a format of Word writes it.
  static String written(int number, String format) {
    if (number < 1) return '$number';
    return switch (format) {
      'numberInDash' => '- $number -',
      'hebrew1' => _hebrewNumber(number),
      'hebrew2' => _letters(number, 'אבגדהוזחטיכלמנסעפצקרשת'),
      'arabicAlpha' => _letters(number, 'أبتثجحخدذرزسشصضطظعغفقكلمنهوي'),
      'arabicAbjad' => _letters(number, 'أبجدهوزحطيكلمنسعفصقرشتثخذضظغ'),
      'hindiNumbers' => String.fromCharCodes([
        for (final digit in '$number'.codeUnits) digit - 0x30 + 0x660,
      ]),
      _ => WordNoteNumbering.formatLabel(number, format) ?? '$number',
    };
  }

  /// A letter, and the same one again and again after the last.
  static String _letters(int number, String letters) {
    final times = (number - 1) ~/ letters.length + 1;
    return times > 20
        ? '$number'
        : letters[(number - 1) % letters.length] * times;
  }

  static String _hebrewNumber(int number) {
    if (number > 999) return '$number';
    const hundreds = ['', 'ק', 'ר', 'ש', 'ת', 'תק', 'תר', 'תש', 'תת', 'תתק'];
    const tens = ['', 'י', 'כ', 'ל', 'מ', 'נ', 'ס', 'ע', 'פ', 'צ'];
    const ones = ['', 'א', 'ב', 'ג', 'ד', 'ה', 'ו', 'ז', 'ח', 'ט'];
    final rest = number % 100;
    return hundreds[number ~/ 100] +
        switch (rest) {
          // The others would be parts of the name of God.
          15 => 'טו',
          16 => 'טז',
          _ => tens[rest ~/ 10] + ones[rest % 10],
        };
  }

  /// Whether [paragraph] has a field whose text comes from here.
  static bool isIn(WmlParagraph paragraph) =>
      paragraph.properties.pageNumberField ||
      _isOne(paragraph.properties.fieldInstruction) ||
      paragraph.inlines.any(
        (inline) => switch (inline) {
          WmlRun() => _isOne(inline.fieldInstruction),
          WmlFieldBoundary(kind: WmlFieldBoundaryKind.instruction) =>
            inline.text.toUpperCase().contains(_names),
          _ => false,
        },
      );

  static final _names = RegExp('PAGE|SECTION');

  static bool _isOne(String? instruction) =>
      instruction != null && instruction.toUpperCase().contains(_names);

  /// The text of [paragraph] with these numbers in its fields, and for each
  /// character, and the end, where it is in the text of the paragraph. What a
  /// field shows is nowhere there.
  ({String text, List<int?> offsets}) textOf(WmlParagraph paragraph) {
    final shown = shownIn(paragraph);
    return (text: shown.paragraph.text, offsets: shown.offsets);
  }

  /// As [textOf], with the looks: [paragraph] as it is on the page.
  ({WmlParagraph paragraph, List<int?> offsets}) shownIn(
    WmlParagraph paragraph,
  ) {
    final inlines = <WmlInline>[];
    final offsets = <int?>[];
    var at = 0;
    // A field without a result looks as the text before it.
    WmlRun? last;
    void add(WmlRun like, String text) {
      offsets.addAll(List.filled(text.length, null));
      inlines.add(
        WmlRun(
          text: text,
          properties: like.properties,
          hyperlink: like.hyperlink,
          commentIds: like.commentIds,
        ),
      );
    }

    final fields = <_Field>[];
    for (final inline in paragraph.inlines) {
      switch (inline) {
        case WmlRun():
          final field = fields
              .where((field) => field.shown != null)
              .firstOrNull;
          final own = inline.fieldLocked || inline.fieldInstruction == null
              ? null
              : valueOf(inline.fieldInstruction);
          if (field != null) {
            if (!field.written) add(inline, field.shown!);
            field.written = true;
          } else if (own != null) {
            add(inline, own);
          } else {
            inlines.add(inline);
            for (var i = 0; i < inline.text.length; i++) {
              offsets.add(at + i);
            }
          }
          at += inline.text.length;
          last = inline;
          continue;
        case WmlFieldBoundary(kind: WmlFieldBoundaryKind.begin):
          fields.add(_Field(locked: _isLocked(inline.sourceXml)));
        case WmlFieldBoundary(kind: WmlFieldBoundaryKind.instruction):
          fields.lastOrNull?.code.write(inline.text);
        case WmlFieldBoundary(kind: WmlFieldBoundaryKind.separate):
          if (fields.isEmpty) break;
          final field = fields.last..begun = true;
          final within = fields.take(fields.length - 1);
          if (field.locked ||
              within.any((outer) => outer.shown != null || !outer.begun)) {
            break;
          }
          field.shown = valueOf('${field.code}');
        case WmlFieldBoundary(kind: WmlFieldBoundaryKind.end):
          if (fields.isEmpty) break;
          final field = fields.removeLast();
          if (field.shown != null && !field.written) {
            add(
              last ??
                  WmlRun(
                    properties: paragraph.properties.importedParagraphMark,
                  ),
              field.shown!,
            );
          }
        default:
          break;
      }
      inlines.add(inline);
    }
    offsets.add(at);
    return (
      paragraph: WmlParagraph(
        properties: paragraph.properties,
        inlines: inlines,
        contentControlWrappers: paragraph.contentControlWrappers,
      ),
      offsets: offsets,
    );
  }

  static bool _isLocked(String? source) =>
      source != null &&
      RegExp(r'''fldLock\s*=\s*["'](?:1|true|on)["']''').hasMatch(source);
}

final class _Field {
  _Field({required this.locked});

  final bool locked;
  final code = StringBuffer();

  /// Whether its result has begun.
  bool begun = false;

  /// What it shows instead of the result in the file, and whether that is
  /// there already.
  String? shown;
  bool written = false;
}
