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

  test('declared HTML wins over an RTF alternative', () {
    final parsed = _codec.parse(
      eml(
        mixed([
          'Content-Type: text/html\r\n\r\n<p>Actual HTML</p>',
          _rtf(r'{\rtf1\ansi Do not replace HTML}'),
        ], type: 'alternative'),
      ),
    );

    expect(parsed.status, MailParseStatus.complete);
    expect(parsed.message!.body.html, '<p>Actual HTML</p>');
    expect(parsed.message!.attachments.single.mediaType, 'text/rtf');
  });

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
