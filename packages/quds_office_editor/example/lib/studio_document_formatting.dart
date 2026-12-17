import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_assistant_document.dart';

/// Inspect the shared portion of a paragraph using native UTF-16 offsets.
Map<String, Object?> studioDocumentFormatting(
  StudioAssistantDocument document,
  Map<String, Object?> arguments,
) {
  const invalid = {
    'error': 'Choose a paragraph and start offset within the shared text.',
  };
  final index = arguments['paragraph'];
  final requestedOffset = arguments['start'];
  if (index is! int ||
      (requestedOffset != null && requestedOffset is! int) ||
      arguments.keys.any((key) => key != 'paragraph' && key != 'start')) {
    return invalid;
  }
  final context = document.context;
  final selection = context.scope == DocAssistantScope.selection
      ? context.selection
      : null;
  if (context.truncated ||
      context.scope == DocAssistantScope.none ||
      (context.scope == DocAssistantScope.selection &&
          (selection == null ||
              selection.isCollapsed ||
              context.selectionTruncated)) ||
      (selection != null &&
          (index < selection.startParagraph ||
              index > selection.endParagraph))) {
    return invalid;
  }
  final paragraphs = document.controller.document.paragraphs;
  if (index < 0 || index >= paragraphs.length) return invalid;
  final paragraph = paragraphs.elementAt(index);
  final text = paragraph.text;
  final first = selection?.startParagraph == index ? selection!.startOffset : 0;
  final end = selection?.endParagraph == index
      ? selection!.endOffset
      : text.length;
  final start = requestedOffset as int? ?? first;
  bool splitsSurrogate(int offset) =>
      offset > 0 &&
      offset < text.length &&
      text.codeUnitAt(offset) >= 0xDC00 &&
      text.codeUnitAt(offset) <= 0xDFFF;
  if (start < first || start > end || splitsSurrogate(start)) return invalid;
  var windowEnd = (start + 1200).clamp(start, end);
  if (splitsSurrogate(windowEnd)) windowEnd--;
  final runs = <Map<String, Object?>>[];
  var offset = 0;
  var nextOffset = windowEnd;
  for (final (runIndex, run) in paragraph.inlines.whereType<WmlRun>().indexed) {
    if (run.paragraphAnchoredPicture != null) continue;
    final next = offset + run.text.length;
    if (next > start && offset < windowEnd) {
      final from = offset.clamp(start, windowEnd);
      if (runs.length == 20) {
        nextOffset = from;
        break;
      }
      final to = next.clamp(start, windowEnd);
      final props = run.properties;
      runs.add({
        'run': runIndex,
        'start': from,
        'end': to,
        'text': text.substring(from, to),
        'characterStyle': ?props.styleId,
        'bold': props.bold,
        'italic': props.italic,
        'underline': props.underline.name,
        'strike': props.strike,
        'allCaps': props.allCaps,
        'smallCaps': props.smallCaps,
        'color': props.color,
        'highlight': ?props.highlight,
        'size': props.fontSizePoints,
        'font': props.asciiFont,
        'csFont': props.csFont,
        'verticalAlignment': props.vertAlign.name,
        'language': ?props.proofingLanguage,
        if (run.hyperlink != null) 'hasLink': true,
        if (run.isAtomic) 'atomic': true,
      });
    }
    offset = next;
  }
  final props = paragraph.properties;
  return {
    'paragraph': index,
    'start': start,
    'end': nextOffset,
    'text': text.substring(start, nextOffset),
    if (nextOffset < end) 'nextStart': nextOffset,
    'style': props.styleId ?? 'Normal',
    'headingLevel': ?props.headingLevel,
    'alignment': props.justification.name,
    'spacingBefore': props.spacingBefore,
    'spacingAfter': props.spacingAfter,
    'lineSpacing': props.lineSpacing,
    'lineSpacingRule': props.lineSpacingRule.name,
    'indent': {
      'left': props.indent.left,
      'right': props.indent.right,
      'firstLine': props.indent.firstLine,
      'hanging': props.indent.hanging,
    },
    'listId': ?props.numId,
    if (props.numId != null) 'listLevel': props.ilvl,
    'keepWithNext': props.keepWithNext,
    'pageBreakBefore': props.pageBreakBefore,
    'runs': runs,
  };
}

Map<String, Object?> studioDocumentStyles(
  WmlDocument document,
  Map<String, Object?> arguments,
) {
  final offset = arguments['offset'] ?? 0;
  if (offset is! int ||
      offset < 0 ||
      arguments.keys.any((key) => key != 'offset')) {
    return {'error': 'Use a nonnegative style list offset.'};
  }
  final native = WordDeserializer().nativeStyles(document);
  final styles = <String, Map<String, Object?>>{
    for (final style in native)
      style.id: {
        'id': style.id,
        'name': style.name,
        'type': style.type,
        'basedOn': ?style.basedOn,
      },
  };
  for (final style in [...WordStyles.catalog, ...document.styles]) {
    if (styles[style.id] case {
      'type': final String type,
    } when type != 'paragraph') {
      continue;
    }
    styles[style.id] = {
      'id': style.id,
      'name': style.name,
      'type': 'paragraph',
      'basedOn': ?style.basedOn,
      'headingLevel': ?style.headingLevel,
      'alignment': style.justification.name,
      'size': style.fontSizePoints,
      'bold': style.bold,
      'italic': style.italic,
      'color': style.color,
      'font': ?style.font,
    };
  }
  final end = offset + 24;
  return {
    'total': styles.length,
    'styles': styles.values.skip(offset).take(24).toList(),
    if (end < styles.length) 'nextOffset': end,
  };
}
