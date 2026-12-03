import 'dart:convert';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_mime/quds_mail_mime.dart';
import 'package:test/test.dart';

import 'fixtures/messages.dart';

const _codec = QudsMimeCodec();

String _rtf(String body, {String type = 'text/rtf'}) =>
    'Content-Type: $type\r\n\r\n$body';

void main() {
  test('standalone RTF is safe formatted HTML and quotable text', () {
    final raw = eml(
      _rtf(
        r"{\rtf1\ansi\ansicpg1252{\b Bold} {\i Italic}\par Caf\'e9 "
        r"\u8364? <script>{\*\objdata hidden-object}{\pict hidden-picture}}",
      ),
    );
    final parsed = _codec.parse(raw);

    expect(parsed.status, MailParseStatus.complete);
    expect(parsed.original!.copyBytes(), orderedEquals(raw));
    final message = parsed.message!;
    expect(message.attachments, isEmpty);
    expect(message.body.plainText, 'Bold Italic\nCafé € <script>');
    expect(message.body.html, contains('<strong>Bold</strong>'));
    expect(message.body.html, contains('<em>Italic</em>'));
    expect(message.body.html, contains('&lt;script&gt;'));
    expect(message.body.html, isNot(contains('hidden-')));
    expect(message.body.plainPartPath, '1');
    expect(message.body.htmlPartPath, '1');
    expect(message.body.rtfPartPath, '1');
    expect(message.body.rtfHtml, message.body.html);
  });

  test('only authored RTF colors are written into the formatted body', () {
    final parsed = _codec.parse(
      eml(
        _rtf(
          r'{\rtf1{\colortbl;\red32\green64\blue96;}'
          r'Default{\cf1 Colored}\cf0 Default again}',
        ),
      ),
    );
    final html = parsed.message!.body.html;
    expect(
      html,
      '<p>Default<span style="color:#204060">Colored</span>Default again</p>',
    );
  });

  test('base64 application/rtf keeps line and cell separators', () {
    final source = r'{\rtf1\ansi Label\line another\par Left\cell Right\row}';
    final encoded = base64Encode(ascii.encode(source));
    final parsed = _codec.parse(
      eml(
        'Content-Type: application/rtf\r\n'
        'Content-Transfer-Encoding: base64\r\n\r\n$encoded',
      ),
    );

    expect(parsed.status, MailParseStatus.complete);
    expect(parsed.message!.body.plainText, 'Label\nanother\nLeft\tRight');
    expect(parsed.message!.body.html, contains('<br>'));
    expect(parsed.message!.attachments, isEmpty);
  });

  test('RTF table cells retain text, widths, formatting and headers', () {
    final raw = eml(
      _rtf(
        r'{\rtf1\ansi{\colortbl;\red32\green64\blue96;}'
        r'Before\par'
        r'{\trowd\trleft-120\trhdr\clcbpat1\clvertalc'
        r'\clbrdrb\brdrs\brdrw30\brdrcf1\cellx1080\cellx2880'
        r'\pard\intbl {\b Name}\cell Details\cell\row}'
        r'{\trowd\cellx1200\cellx3000'
        r'\pard\intbl Ada\cell First paragraph\par Second paragraph\cell\row}'
        r'\pard After}',
      ),
    );
    final message = _codec.parse(raw).message!;

    expect(message.raw.copyBytes(), orderedEquals(raw));
    expect(message.attachments, isEmpty);
    expect(
      message.body.plainText,
      'Before\nName\tDetails\nAda\tFirst paragraph\nSecond paragraph\nAfter',
    );
    expect(message.body.html, startsWith('<p>Before</p><table'));
    expect(message.body.html, contains('<tr><th style="width:80px'));
    expect(message.body.html, contains('vertical-align:middle'));
    expect(message.body.html, contains('background-color:#204060'));
    expect(message.body.html, contains('border-bottom:1.50pt solid #204060'));
    expect(message.body.html, contains('<strong>Name</strong>'));
    expect(message.body.html, contains('<td style="width:120px'));
    expect(
      message.body.html,
      contains('<p>First paragraph</p><p>Second paragraph</p>'),
    );
    expect(message.body.html, endsWith('</table><p>After</p>'));
  });

  test('RTF definitions can trail cells, repeat, and be inherited', () {
    final parsed = _codec.parse(
      eml(
        _rtf(
          r'{\rtf1\ansi'
          r'\pard\intbl A\cell B\cell\trowd\cellx1200\cellx2400\row '
          r'C\cell D\cell\row'
          r'{\trowd\cellx1200\cellx2400'
          r'\pard\intbl E\cell F\cell\trowd\cellx1500\cellx3000\lastrow\row}'
          r'{\trowd\cellx800\pard\intbl G\cell\row}}',
        ),
      ),
    );
    expect(parsed.status, MailParseStatus.complete);
    final body = parsed.message!.body;
    expect(body.plainText, 'A\tB\nC\tD\nE\tF\nG');
    expect('<table'.allMatches(body.html!), hasLength(2));
    expect('<tr>'.allMatches(body.html!), hasLength(4));
    expect('width:80px'.allMatches(body.html!), hasLength(4));
    expect('width:100px'.allMatches(body.html!), hasLength(2));
  });

  test('horizontal and vertical RTF merges share the grid across rows', () {
    final raw = eml(
      _rtf(
        r'{\rtf1\ansi'
        r'{\trowd\trhdr\clmgf\clvmgf\cellx1200'
        r'\clmrg\clvmgf\clbrdrr\brdrdash\cellx2400\cellx3600'
        r'\pard\intbl {\b Group}\cell Second line\cell Upper\cell\row}'
        r'{\trowd\clvmrg\clbrdrb\brdrdb\cellx2400\cellx3600'
        r'\pard\intbl\cell Lower\cell\row}'
        r'{\trowd\cellx1200\cellx2400\cellx3600'
        r'\pard\intbl A\cell B\cell C\cell\row}}',
      ),
    );
    final message = _codec.parse(raw).message!;
    final html = message.body.html!;

    expect(message.raw.copyBytes(), orderedEquals(raw));
    expect(message.attachments, isEmpty);
    expect(
      message.body.plainText,
      'Group\nSecond line\tUpper\n\tLower\nA\tB\tC',
    );
    expect(html, contains('<th colspan="2" rowspan="2" style="width:160px'));
    expect(html, contains('border-right:0.75pt dashed currentColor'));
    expect(html, contains('border-bottom:0.75pt double currentColor'));
    expect(html, contains('<p><strong>Group</strong></p><p>Second line</p>'));
    expect('<td'.allMatches(html), hasLength(4));
  });

  test('an RTF cell covering two authored columns gets the right colspan', () {
    final parsed = _codec.parse(
      eml(
        _rtf(
          r'{\rtf1'
          r'{\trowd\cellx2400\cellx3600\intbl Wide\cell Right\cell\row}'
          r'{\trowd\cellx1200\cellx2400\cellx3600\intbl A\cell B\cell C\cell\row}}',
        ),
      ),
    );
    final body = parsed.message!.body;
    expect(body.plainText, 'Wide\tRight\nA\tB\tC');
    expect(body.html, contains('<td colspan="2" style="width:160px'));
    expect('colspan'.allMatches(body.html!), hasLength(1));
  });

  test('an unsafe vertical continuation leaves the table text readable', () {
    for (final (edge, continuation) in [(2400, ''), (1200, 'Kept ')]) {
      final result = _codec.parse(
        eml(
          _rtf(
            r'{\rtf1{\trowd\clvmgf\cellx1200\intbl Origin\cell\row}'
            r'{\trowd\clvmrg\cellx'
            '$edge'
            r'\intbl '
            '$continuation'
            r'\cell\row}}',
          ),
        ),
      );
      expect(result.status, MailParseStatus.complete);
      expect(result.message!.body.html, isNot(contains('<table')));
      expect(result.message!.body.plainText, 'Origin\t\n$continuation\t');
    }
  });

  test('malformed and nested RTF tables keep their text', () {
    for (final definition in [
      r'\cellx1200\cellx1100',
      r'\cellx1200',
      r'\clmrg\cellx1200\cellx2400',
      r'\clvmrg\cellx1200\cellx2400',
      r'\cellx1200\cellx2400\itap2',
      r'\trleft-9223372036854775808\cellx1200\cellx2400',
    ]) {
      final result = _codec.parse(
        eml(
          _rtf(
            r'{\rtf1\trowd'
            '$definition'
            r'\intbl Left\cell Right\cell\row}',
          ),
        ),
      );
      expect(result.status, MailParseStatus.complete);
      expect(result.message!.body.plainText, 'Left\tRight\t');
      expect(result.message!.body.html, isNot(contains('<table')));
      expect(result.message!.attachments, isEmpty);
    }
  });

  test('RTF tables keep empty cells and bound very wide grids', () {
    final withEmpty = _codec.parse(
      eml(_rtf(r'{\rtf1\trowd\cellx1200\cellx2400\intbl\cell Value\cell\row}')),
    );
    expect(withEmpty.message!.body.plainText, '\tValue');
    expect(withEmpty.message!.body.html, contains('padding:2px 4px"></td>'));

    final sizes = List.generate(65, (index) => '\\cellx${(index + 1) * 120}');
    final contents = List.generate(65, (index) => 'Value $index\\cell ');
    final wide = _codec.parse(
      eml(
        _rtf(
          r'{\rtf1\trowd'
          '${sizes.join()}'
          r'\intbl '
          '${contents.join()}'
          r'\row}',
        ),
      ),
    );
    expect(wide.status, MailParseStatus.complete);
    expect(wide.message!.body.plainText, contains('Value 63\tValue 64'));
    expect(wide.message!.body.html, isNot(contains('<table')));
  });

  test('RTF logical grids and merge chains keep their display limits', () {
    final unevenRows = List.generate(
      65,
      (index) =>
          r'{\trowd\cellx'
          '${100 + index}'
          r'\intbl Value\cell\row}',
    ).join();
    final longMerge =
        r'{\trowd\clvmgf\cellx1200\intbl Value\cell\row}' +
        r'{\trowd\clvmrg\cellx1200\intbl\cell\row}' * 1000;
    for (final table in [unevenRows, longMerge]) {
      final result = _codec.parse(
        eml(
          _rtf(
            r'{\rtf1 '
            '$table}',
          ),
        ),
      );
      expect(result.status, MailParseStatus.complete);
      expect(result.message!.body.plainText, contains('Value'));
      expect(result.message!.body.html, isNot(contains('<table')));
    }
  });

  test('RTF table markup is charged to the node budget', () {
    final result = _codec.parse(
      eml(_rtf(r'{\rtf1\trowd\cellx1200\intbl Cell\cell\row}')),
      budget: const MailReadBudget(maxHtmlNodes: 3),
    );
    expect(result.status, MailParseStatus.partial);
    expect(result.diagnostics.single.code, MailDiagnosticCode.renderLimit);
    expect(result.message!.body.html, isNull);
    expect(result.message!.attachments.single.mediaType, 'text/rtf');
  });

  test('RTF supplies formatting without replacing the declared plain body', () {
    final parsed = _codec.parse(
      eml(
        mixed([
          _rtf(r'{\rtf1\ansi {\b Formatted}}'),
          withBody('Actual plain alternative'),
        ], type: 'alternative'),
      ),
    );

    expect(parsed.status, MailParseStatus.complete);
    expect(parsed.message!.body.plainText, 'Actual plain alternative');
    expect(parsed.message!.body.plainPartPath, '1.2');
    expect(parsed.message!.body.html, contains('<strong>Formatted</strong>'));
    expect(parsed.message!.body.htmlPartPath, '1.1');
    expect(parsed.message!.attachments, isEmpty);
  });

  test(
    'HTML remains the default and RTF is selectable as a separate projection',
    () {
      final parsed = _codec.parse(
        eml(
          mixed([
            'Content-Type: text/html\r\n\r\n<p>Actual HTML</p>',
            _rtf(
              r'{\rtf1\ansi {\b Separate RTF} {\object hidden-OLE}{\pict hidden-image}}',
            ),
          ], type: 'alternative'),
        ),
      );

      expect(parsed.status, MailParseStatus.complete);
      final message = parsed.message!;
      expect(message.body.html, '<p>Actual HTML</p>');
      expect(message.body.htmlPartPath, '1.1');
      expect(message.body.rtfPartPath, '1.2');
      expect(message.body.rtfHtml, contains('<strong>Separate RTF</strong>'));
      expect(message.body.rtfHtml, isNot(contains('hidden-')));
      expect(message.attachments, isEmpty);
    },
  );

  test('named RTF remains a file even if there is no other body', () {
    final parsed = _codec.parse(
      eml(
        'Content-Type: application/rtf; name=notes.rtf\r\n\r\n'
        r'{\rtf1\ansi Attachment text}',
      ),
    );

    expect(parsed.status, MailParseStatus.complete);
    expect(parsed.message!.body.plainText, isNull);
    expect(parsed.message!.body.html, isNull);
    expect(parsed.message!.attachments.single.displayName, 'notes.rtf');
  });

  test('malformed RTF and trailing data retain exact attachment bytes', () {
    for (final body in [
      r'{\rtf1\ansi Unclosed',
      r'{\rtf1\ansi Closed} trailing payload',
      r'{\rtfoo1\ansi Wrong format}',
    ]) {
      final result = _codec.parse(eml(_rtf(body)));
      expect(result.status, MailParseStatus.partial);
      expect(result.message!.body.html, isNull);
      expect(
        result.message!.attachments.single.content.bytes,
        ascii.encode(body),
      );
    }
  });

  test('legacy RTF code pages remain downloadable without lossy display', () {
    for (final body in [
      r"{\rtf1\ansi\ansicpg1251 Test \'cf}",
      r"{\rtf1\mac Test \'cf}",
    ]) {
      final result = _codec.parse(eml(_rtf(body)));
      expect(result.status, MailParseStatus.unsupported);
      expect(
        result.diagnostics.single.code,
        MailDiagnosticCode.unsupportedCharset,
      );
      expect(result.message!.body.html, isNull);
      expect(
        result.message!.attachments.single.content.bytes,
        ascii.encode(body),
      );
    }
  });

  test('excessive RTF paragraphs and line breaks stay downloadable', () {
    for (final control in [r'\par ', r'\line ']) {
      final result = _codec.parse(eml(_rtf('{\\rtf1 ${control * 20001}}')));
      expect(result.status, MailParseStatus.partial);
      expect(result.message!.body.html, isNull);
      expect(result.message!.attachments.single.mediaType, 'text/rtf');
    }
  });

  test('expansion and markup budgets preserve the RTF attachment', () {
    for (final budget in [
      const MailReadBudget(maxRenderTextBytes: 10),
      const MailReadBudget(maxHtmlNodes: 1),
    ]) {
      final result = _codec.parse(
        eml(_rtf(r'{\rtf1\ansi {\b Long markup}}')),
        budget: budget,
      );
      expect(result.status, MailParseStatus.partial);
      expect(result.diagnostics.single.code, MailDiagnosticCode.renderLimit);
      expect(result.message!.attachments.single.mediaType, 'text/rtf');
      expect(result.message!.body.plainText, isNull);
      expect(result.message!.body.html, isNull);
    }
  });
}
