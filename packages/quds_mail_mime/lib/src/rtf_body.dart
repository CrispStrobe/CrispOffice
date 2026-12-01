part of 'codec.dart';

final _rtfCodePage = RegExp(
  r'\\ansicpg(-?[0-9]+)|\\(?:mac|pc|pca)(?![a-zA-Z])',
);

extension _RtfFallback on _Reader {
  _Body withRtfFallback(_Body body) {
    final rtf = rtfBody;
    if (rtf == null || body.html != null) return body;
    currentPath = rtf.partPath;
    try {
      if (rtf.observedSize > wordRtfInputLimit) {
        throw const _RtfProjectionLimit();
      }
      final source = latin1.decode(rtf.content.bytes);
      final firstGroup = source.indexOf('{', 1);
      final header = firstGroup < 0 ? source : source.substring(0, firstGroup);
      if (_rtfCodePage.allMatches(header).any((match) => match[1] != '1252')) {
        note(
          MailDiagnosticCode.unsupportedCharset,
          'The RTF body uses an unsupported character set and remains an attachment.',
        );
        return body;
      }
      final blocks = readWordRtf(source);
      if (blocks.isEmpty) throw const FormatException();
      final remaining = [
        budget.maxBodyBytes - bodyBytes,
        budget.maxDecodedBytes - decodedBytes + rtf.observedSize,
        budget.maxRenderTextBytes - renderBytes,
        wordRtfInputLimit,
      ].reduce(math.min);
      final writer = _RtfBodyWriter(
        bytesRemaining: remaining,
        nodesRemaining: budget.maxHtmlNodes,
        includePlain: body.plain == null,
      );
      for (final paragraph in blocks.whereType<WmlParagraph>()) {
        cancellation?.throwIfCancelled();
        writer.addParagraph(paragraph);
      }
      attachments.remove(rtf);
      return _Body(
        plain: body.plain ?? writer.plain.toString(),
        plainPath: body.plainPath ?? rtf.partPath,
        html: writer.html.toString(),
        htmlPath: rtf.partPath,
      );
    } on _RtfProjectionLimit {
      note(
        MailDiagnosticCode.renderLimit,
        'The RTF body exceeds the display limits and remains an attachment.',
      );
    } on FormatException {
      note(
        MailDiagnosticCode.malformedMime,
        'The RTF body could not be displayed and remains an attachment.',
      );
    }
    return body;
  }
}

final class _RtfProjectionLimit implements Exception {
  const _RtfProjectionLimit();
}

final class _RtfBodyWriter {
  _RtfBodyWriter({
    required this._bytesRemaining,
    required this._nodesRemaining,
    required this.includePlain,
  });

  static const _escape = HtmlEscape(HtmlEscapeMode.element);
  static final _rgbPattern = RegExp(r'^[0-9A-Fa-f]{6}$');

  final bool includePlain;
  final plain = StringBuffer();
  final html = StringBuffer();
  int _bytesRemaining;
  int _nodesRemaining;
  bool _firstParagraph = true;

  void addParagraph(WmlParagraph paragraph) {
    if (!_firstParagraph) _addPlain('\n');
    _firstParagraph = false;
    final props = paragraph.properties;
    final direction = switch (props.rightToLeft) {
      true => ' dir="rtl"',
      false => ' dir="ltr"',
      null => '',
    };
    final alignment = switch (props.justification) {
      WmlJustification.center => 'center',
      WmlJustification.right => 'right',
      WmlJustification.justify => 'justify',
      _ => 'left',
    };
    final style = props.explicitJustification
        ? ' style="text-align:$alignment"'
        : '';
    _addHtml('<p$direction$style>', nodes: 1);
    for (final inline in paragraph.inlines) {
      if (inline is WmlRun) _addRun(inline);
      if (inline is WmlBreak) {
        _addPlain('\n');
        _addHtml('<br>', nodes: 1);
      }
    }
    _addHtml('</p>');
  }

  void _addRun(WmlRun run) {
    final props = run.properties;
    final tags = [
      if (props.bold) 'strong',
      if (props.italic) 'em',
      if (props.underline != WmlUnderline.none) 'u',
      if (props.strike) 's',
      if (props.vertAlign == WmlVertAlign.superscript) 'sup',
      if (props.vertAlign == WmlVertAlign.subscript) 'sub',
    ];
    final color = props.color;
    final highlight = props.highlight;
    final style = [
      if (props.explicitProperties.contains('color') &&
          _rgbPattern.hasMatch(color))
        'color:#$color',
      if (highlight != null && _rgbPattern.hasMatch(highlight))
        'background-color:#$highlight',
    ];
    final span = style.isEmpty ? '' : '<span style="${style.join(';')}">';
    _addPlain(run.text);
    final text = _escape.convert(run.text);
    _addHtml(
      '$span'
      '${tags.map((tag) => '<$tag>').join()}'
      '$text'
      '${tags.reversed.map((tag) => '</$tag>').join()}'
      '${span.isEmpty ? '' : '</span>'}',
      nodes: 1 + tags.length + (span.isEmpty ? 0 : 1),
    );
  }

  void _addPlain(String text) {
    if (includePlain) _add(plain, text);
  }

  void _addHtml(String text, {int nodes = 0}) {
    _nodesRemaining -= nodes;
    if (_nodesRemaining < 0) throw const _RtfProjectionLimit();
    _add(html, text);
  }

  void _add(StringBuffer output, String text) {
    if (text.length > _bytesRemaining) throw const _RtfProjectionLimit();
    _bytesRemaining -= utf8.encode(text).length;
    if (_bytesRemaining < 0) throw const _RtfProjectionLimit();
    output.write(text);
  }
}
