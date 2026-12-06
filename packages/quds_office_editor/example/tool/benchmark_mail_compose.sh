#!/usr/bin/env bash
# Compare the current compose pipeline with a repository reference under the
# same Flutter test engine. Timings include Dart UI work, without OS raster or
# compositor timing. Run without other builds for less sampling noise.
set -euo pipefail

project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
reference="${1:-d1c4bd5f4}"
baseline_file="$(mktemp "$project/lib/mail_compose_reference.XXXXXXXX")"
probe_file=""
cleanup() {
  rm -f -- "$baseline_file"
  if [[ -n "$probe_file" ]]; then
    rm -f -- "$probe_file"
  fi
}
trap cleanup EXIT
mv -- "$baseline_file" "$baseline_file.dart"
baseline_file="$baseline_file.dart"
probe_file="$(mktemp "$project/test/mail_compose_timing.XXXXXXXX")"
mv -- "$probe_file" "${probe_file}_test.dart"
probe_file="${probe_file}_test.dart"

git -C "$project" show \
  "$reference:packages/quds_office_editor/example/lib/studio_mail_compose.dart" > "$baseline_file"
sed "s/studio_mail_compose_timing_reference.dart/${baseline_file##*/}/" > "$probe_file" <<'DART'
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_mail_compose.dart' as current;
import 'package:quds_office_studio/studio_mail_compose_timing_reference.dart' as baseline;
import 'package:quds_office_studio/studio_strings.dart';

const _frame = Duration(milliseconds: 16);
const _strings = StudioStrings(StudioLanguage.en);
const _from = 'sender@example.test';

void main() {
  testWidgets('compare previous and current Mail composer', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final richBody = MailComposeBody(paragraphs: [
      for (var paragraph = 0; paragraph < 72; paragraph++)
        MailComposeParagraph(runs: [
          MailComposeRun(text: 'Paragraph ${paragraph + 1} ', bold: true),
          for (var run = 0; run < 6; run++)
            MailComposeRun(
              text: 'a formatted sentence with several words and spaces ',
              italic: run.isEven,
            ),
        ]),
    ]);
    final drafts = {
      'short': const current.StudioMailDraft(
        to: 'recipient@example.test',
        subject: 'Benchmark',
        body: '',
      ),
      'rich': current.StudioMailDraft(
        to: 'recipient@example.test',
        subject: 'Benchmark',
        body: richBody.plainText,
        richBody: richBody,
      ),
    };
    final samples = <String, List<int>>{};
    final scroll = <String, List<double>>{};
    for (var repeat = 0; repeat < 4; repeat++) {
      for (final (scenario, draft) in drafts.entries.map((e) => (e.key, e.value))) {
        for (final previous in repeat.isEven ? [true, false] : [false, true]) {
          final variant = previous ? 'previous' : 'current';
          Future<void> save(current.StudioMailDraft _) async {}
          final dialog = previous
              ? baseline.StudioMailComposeDialog(
                  strings: _strings, from: _from, initialDraft: draft,
                  onSaveDraft: save,
                )
              : current.StudioMailComposeDialog(
                  strings: _strings, from: _from, initialDraft: draft,
                  onSaveDraft: save,
                );
          await tester.pumpWidget(MaterialApp(home: Material(child: dialog)));
          await tester.pump(const Duration(milliseconds: 550));
          await tester.pump();
          final editor = find.byKey(const ValueKey('studio-mail-compose-body'));
          final controller = tester.widget<QudsWordEditor>(editor).controller;
          final location = tester.getCenter(editor);
          final input = samples.putIfAbsent('$variant $scenario typing', () => []);
          final edit = samples.putIfAbsent('$variant $scenario edit', () => []);
          final paint = samples.putIfAbsent('$variant $scenario frame', () => []);
          for (var i = 0; i < 38; i++) {
            final watch = Stopwatch()..start();
            controller.insertText('x');
            final editTime = watch.elapsedMicroseconds;
            await tester.pump(_frame);
            if (i >= 8) {
              input.add(watch.elapsedMicroseconds);
              edit.add(editTime);
              paint.add(watch.elapsedMicroseconds - editTime);
            }
          }
          await tester.pump(const Duration(milliseconds: 550));
          controller.viewport.origin = Offset.zero;
          controller.refreshView();
          await tester.pump();
          final wheel = samples.putIfAbsent('$variant $scenario scroll', () => []);
          for (var i = 0; i < 38; i++) {
            final watch = Stopwatch()..start();
            await tester.sendEventToBinding(PointerScrollEvent(
              position: location,
              scrollDelta: const Offset(0, 92),
              kind: PointerDeviceKind.trackpad,
            ));
            await tester.pump(_frame);
            if (i >= 8) wheel.add(watch.elapsedMicroseconds);
          }
          scroll.putIfAbsent('$variant $scenario', () => [])
              .add(controller.viewport.origin.dy);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      }
    }
    for (final entry in samples.entries) {
      final values = entry.value..sort();
      String percentile(double p) =>
          (values[(values.length * p).ceil() - 1] / 1000).toStringAsFixed(2);
      // ignore: avoid_print
      print('MAIL TIMING ${entry.key} p50=${percentile(.5)}ms p95=${percentile(.95)}ms n=${values.length}');
    }
    for (final entry in scroll.entries) {
      // ignore: avoid_print
      print('MAIL SCROLL ${entry.key} final-offset=${entry.value.map((x) => x.toStringAsFixed(0)).join(' ')}px');
    }
  });
}
DART
cd "$project"
"${FLUTTER_BIN:-flutter}" test --no-pub --reporter expanded --concurrency=1 "$probe_file"
