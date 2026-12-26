import 'dart:io';
import '../lib/studio_crispnlp.dart';
import '../lib/studio_crispnlp_native.dart';

/// End-to-end desktop adapter smoke test. An empty directory downloads models.
Future<void> main(List<String> args) async {
  final host = NativeCrispNlpHost(
    executable: File(args.first).absolute.path,
    directory: Directory(args[1]).absolute,
  );
  const texts = {
    'ar': 'وقال الفيلسوف إن العقل جوهر.',
    'he': 'הכנסת דנה בהצעה.',
    'fa': 'کتاب را می‌خوانم.',
    'la': 'Mārcus librum legit.',
    'grc': 'Ὁ παῖς γράφει.',
  };
  try {
    for (final model in CrispNlpModel.values) {
      final text = texts[model.code]!;
      if (!host.installed(model)) await host.install(model);
      final result = await host.analyze(model, text);
      if (result.tokens.isEmpty ||
          result.tokens.any(
            (t) => text.substring(t.start, t.end) != t.text || t.pos.isEmpty,
          ) ||
          result.tokens
                  .where((t) => t.head == result.tokens.indexOf(t))
                  .length !=
              1) {
        throw StateError(model.filename);
      }
      stdout.writeln(
        '${model.code} ${result.tokens.map((t) => t.pos).join(" ")}',
      );
    }
  } finally {
    host.close();
  }
}
