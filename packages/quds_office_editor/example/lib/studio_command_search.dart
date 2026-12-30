import 'package:flutter/material.dart';

import 'studio_shortcuts.dart';
import 'studio_strings.dart';

/// Uses the same command ids, localized labels and winning bindings as menus.
class StudioCommandSearch extends StatefulWidget {
  const StudioCommandSearch({
    super.key,
    required this.strings,
    required this.bindings,
    required this.actions,
  });
  final StudioStrings strings;
  final Map<String, StudioShortcutBinding> bindings;
  final List<StudioShortcutAction> actions;
  @override
  State<StudioCommandSearch> createState() => _CommandSearchState();
}

class _CommandSearchState extends State<StudioCommandSearch> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final t = widget.strings.productivity;
    final matches = widget.actions.where((action) {
      final label = t(action.label);
      final shortcut = widget.bindings[action.id]?.label ?? '';
      return '$label ${action.label} $shortcut'.toLowerCase().contains(query);
    }).toList();
    void choose(StudioShortcutAction action) =>
        Navigator.pop(context, action.id);
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: t('Find a command'),
                suffixIcon: CloseButton(
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              onChanged: (s) => setState(() => query = s.trim().toLowerCase()),
              onSubmitted: (_) {
                if (matches.isNotEmpty) choose(matches.first);
              },
            ),
            Expanded(
              child: matches.isEmpty
                  ? Center(child: Text(t('No matching commands')))
                  : ListView.builder(
                      key: ValueKey(query),
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final action = matches[index];
                        final key = widget.bindings[action.id]?.label;
                        return ListTile(
                          key: ValueKey('command-${action.id}'),
                          title: Text(t(action.label)),
                          subtitle: key == null
                              ? null
                              : Text(key, textDirection: TextDirection.ltr),
                          onTap: () => choose(action),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
