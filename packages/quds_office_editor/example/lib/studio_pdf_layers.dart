import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

Future<void> showStudioPdfLayers(
  BuildContext context, {
  required PdfEditorController controller,
  required String Function(String, String, String) t,
}) {
  final source = controller.file;
  if (source == null || source.layers.isEmpty) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (_) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final active = identical(controller.file, source);
        final layers = active ? source.layers : const <PdfLayer>[];
        final totals = <String, int>{};
        final occurrences = <int>[];
        for (final layer in layers) {
          occurrences.add(
            totals.update(layer.name, (count) => count + 1, ifAbsent: () => 1),
          );
        }
        final locale = MaterialLocalizations.of(context);
        return AlertDialog(
          title: Text(t('Layers', 'Ebenen', 'الطبقات')),
          content: SizedBox(
            width: 400,
            height: 320,
            child: ListView.builder(
              itemCount: layers.length,
              itemBuilder: (_, index) {
                final layer = layers[index];
                final objectId = layer.objectId;
                return CheckboxListTile(
                  key: ValueKey(objectId ?? index),
                  title: Text(
                    totals[layer.name] == 1
                        ? layer.name
                        : '${layer.name} (${locale.formatDecimal(occurrences[index])})',
                  ),
                  subtitle: layer.locked
                      ? Text(t('Locked', 'Gesperrt', 'مقفلة'))
                      : null,
                  value: layer.visible,
                  onChanged: layer.locked || objectId == null
                      ? null
                      : (value) =>
                            controller.setLayerVisible(objectId, value == true),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed:
                  layers.any((layer) => layer.visible != layer.visibleByDefault)
                  ? controller.resetLayers
                  : null,
              child: Text(
                t(
                  'Reset visibility',
                  'Sichtbarkeit zurücksetzen',
                  'إعادة ضبط الرؤية',
                ),
              ),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: Text(t('Done', 'Fertig', 'تم')),
            ),
          ],
        );
      },
    ),
  );
}
