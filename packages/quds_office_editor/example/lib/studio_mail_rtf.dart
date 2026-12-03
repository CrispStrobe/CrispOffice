import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_office_engine/quds_word_rtf.dart' show wordRtfInputLimit;

/// Writes only the same bounded formatting used by the Mail HTML alternative.
/// All authored text becomes escaped ASCII, including signed RTF UTF-16 units.
String writeStudioMailRtf(String plain, MailComposeBody? rich) {
  final paragraphs = rich?.paragraphs ?? _plainParagraphs(plain);
  final colors = <int, int>{};
  for (final paragraph in paragraphs) {
    for (final run in paragraph.runs) {
      if (run.colorRgb case final color?) {
        colors.putIfAbsent(color, () => colors.length + 1);
      }
    }
  }

  final output = StringBuffer(r'{\rtf1\ansi\ansicpg1252\uc1\deff0');
  if (colors.isNotEmpty) {
    output.write(r'{\colortbl;');
    for (final rgb in colors.keys) {
      output.write(
        '\\red${(rgb >> 16) & 255}'
        '\\green${(rgb >> 8) & 255}\\blue${rgb & 255};',
      );
    }
    output.write('}');
  }
  for (var index = 0; index < paragraphs.length; index++) {
    final paragraph = paragraphs[index];
    if (index > 0) output.write(r'\par ');
    output.write(r'\pard');
    output.write(switch (paragraph.alignment) {
      MailComposeAlignment.left => r'\ql',
      MailComposeAlignment.center => r'\qc',
      MailComposeAlignment.right => r'\qr',
      MailComposeAlignment.justify => r'\qj',
    });
    if (paragraph.rightToLeft case final rtl?) {
      output.write(rtl ? r'\rtlpar' : r'\ltrpar');
    }
    output.write(' ');
    for (final run in paragraph.runs) {
      output.write('{');
      if (run.bold) output.write(r'\b');
      if (run.italic) output.write(r'\i');
      if (run.underline) output.write(r'\ul');
      if (run.strike) output.write(r'\strike');
      if (run.colorRgb case final color?) {
        output.write('\\cf${colors[color]}');
      }
      if (run.fontSizeHalfPoints case final size?) {
        output.write('\\fs$size');
      }
      if (run.bold ||
          run.italic ||
          run.underline ||
          run.strike ||
          run.colorRgb != null ||
          run.fontSizeHalfPoints != null) {
        output.write(' ');
      }
      if (run.link case final link?) {
        output.write(r'{\field{\*\fldinst HYPERLINK "');
        _escape(output, link.replaceAll('"', '%22'));
        output.write(r'"}{\fldrslt ');
      }
      _escape(output, run.text);
      if (run.link != null) output.write('}}');
      output.write('}');
      if (output.length >= wordRtfInputLimit) {
        throw const FormatException('Mail RTF alternative exceeds its limit.');
      }
    }
  }
  output.write('}');
  return output.toString();
}

List<MailComposeParagraph> _plainParagraphs(String plain) {
  if (plain.length > MailComposeBody.maxPlainTextBytes) {
    throw const FormatException('Mail RTF alternative exceeds its limit.');
  }
  final lines = plain
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  if (lines.length > MailComposeBody.maxParagraphs) {
    throw const FormatException(
      'Mail RTF alternative exceeds its paragraph limit.',
    );
  }
  return [
    for (final line in lines)
      MailComposeParagraph(runs: [MailComposeRun(text: line)]),
  ];
}

void _escape(StringBuffer output, String text) {
  for (final unit in text.codeUnits) {
    switch (unit) {
      case 0x5c:
      case 0x7b:
      case 0x7d:
        output.writeCharCode(0x5c);
        output.writeCharCode(unit);
      case 0x0a:
        output.write(r'\line ');
      case 0x09:
        output.write(r'\tab ');
      default:
        if (unit >= 0x20 && unit < 0x7f) {
          output.writeCharCode(unit);
        } else {
          output.write('\\u${unit >= 0x8000 ? unit - 0x10000 : unit}?');
        }
    }
  }
}
