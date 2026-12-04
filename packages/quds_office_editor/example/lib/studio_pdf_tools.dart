import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:quds_office_engine/pdf_file.dart';

/// Bytes produced by the PDF tools lab, ready to open in the editor.
class PdfToolOutput {
  /// PdfToolOutput API.
  const PdfToolOutput({required this.bytes, required this.name});

  /// File bytes.
  final Uint8List bytes;

  /// Suggested file name.
  final String name;
}

/// PDF assembly and appearance tools. Writes new files via [PdfToolbox].
class PdfToolsLabDialog extends StatefulWidget {
  /// PdfToolsLabDialog API.
  const PdfToolsLabDialog({
    super.key,
    required this.arabic,
    required this.accent,
    this.german = false,
    this.currentBytes,
    this.currentName,
    this.confirmOpen,
  });

  /// Arabic chrome.
  final bool arabic;

  /// German chrome.
  final bool german;

  /// Accent from the studio theme.
  final Color accent;

  /// Optional bytes of the PDF already open in the editor.
  final Uint8List? currentBytes;

  /// Name of [currentBytes].
  final String? currentName;

  /// Allows the host to confirm replacing the current workspace document.
  final Future<bool> Function()? confirmOpen;

  @override
  State<PdfToolsLabDialog> createState() => _PdfToolsLabDialogState();
}

class _Job {
  _Job({required this.name, required this.bytes, required this.pages});

  final String name;
  final Uint8List bytes;
  final int pages;
  final TextEditingController ranges = TextEditingController();

  PdfPageSource get source =>
      PdfPageSource(bytes, ranges: _groups(ranges.text));

  void dispose() => ranges.dispose();
}

class _PdfToolsLabDialogState extends State<PdfToolsLabDialog> {
  final List<_Job> _jobs = <_Job>[];
  final TextEditingController _order = TextEditingController();
  final TextEditingController _at = TextEditingController(text: '1');
  final TextEditingController _chunk = TextEditingController(text: '2');
  final TextEditingController _stamp = TextEditingController(text: 'DRAFT');
  final TextEditingController _headText = TextEditingController();
  final TextEditingController _bates = TextEditingController();
  final TextEditingController _crop = TextEditingController(
    text: '18, 18, 18, 18',
  );
  int _selected = 0;
  PdfSplitKind _split = PdfSplitKind.every;
  PdfExtractMode _extractMode = PdfExtractMode.oneFile;
  int _degrees = 90;
  String? _error;
  String? _working;
  String? _savedPath;
  bool _saving = false;

  bool get _busy => _working != null;
  bool get _isCurrent => mounted && ModalRoute.of(context)?.isCurrent != false;
  bool get _canRun => !_busy && _jobs.isNotEmpty;
  List<PdfToolOutput> _outputs = const <PdfToolOutput>[];

  @override
  void dispose() {
    for (final _Job job in _jobs) {
      job.dispose();
    }
    _order.dispose();
    _at.dispose();
    _chunk.dispose();
    _stamp.dispose();
    _headText.dispose();
    _bates.dispose();
    _crop.dispose();
    super.dispose();
  }

  String _t(String en, String ar, [String? de]) => widget.arabic
      ? ar
      : widget.german
      ? de ?? en
      : en;

  @override
  Widget build(BuildContext context) {
    final Color surface = Theme.of(context).colorScheme.surface;
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    return Directionality(
      textDirection: widget.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: PopScope(
        canPop: !_saving,
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920, maxHeight: 680),
            child: Material(
              color: surface,
              elevation: 18,
              shadowColor: Colors.black45,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: DefaultTabController(
                length: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _header(context, onSurface),
                    TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      indicatorColor: widget.accent,
                      labelColor: widget.accent,
                      unselectedLabelColor: onSurface.withValues(alpha: 0.55),
                      tabs: <Widget>[
                        Tab(text: _t('Merge', 'دمج', 'Zusammenführen')),
                        Tab(text: _t('Split', 'تقسيم', 'Teilen')),
                        Tab(text: _t('Extract', 'استخراج', 'Extrahieren')),
                        Tab(text: _t('Organize', 'ترتيب', 'Organisieren')),
                        Tab(text: _t('Rotate', 'تدوير', 'Drehen')),
                        Tab(text: _t('Appearance', 'مظهر', 'Darstellung')),
                      ],
                    ),
                    if (_working case final working?)
                      Semantics(
                        liveRegion: true,
                        child: LinearProgressIndicator(semanticsLabel: working),
                      ),
                    if (_working case final working?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(working),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final Widget panes = TabBarView(
                            children: <Widget>[
                              _mergePane(),
                              _splitPane(),
                              _extractPane(),
                              _organizePane(),
                              _rotatePane(),
                              _appearancePane(),
                            ],
                          );
                          if (constraints.maxWidth < 610) {
                            return Column(
                              children: <Widget>[
                                SizedBox(
                                  height: (constraints.maxHeight * 0.48)
                                      .clamp(0, 180)
                                      .toDouble(),
                                  child: _files(onSurface),
                                ),
                                const Divider(height: 1),
                                Expanded(child: panes),
                              ],
                            );
                          }
                          return Row(
                            children: <Widget>[
                              SizedBox(width: 250, child: _files(onSurface)),
                              const VerticalDivider(width: 1),
                              Expanded(child: panes),
                            ],
                          );
                        },
                      ),
                    ),
                    if (_outputs.isNotEmpty) _results(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, Color onSurface) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
      child: Row(
        children: <Widget>[
          Icon(Icons.picture_as_pdf_outlined, color: widget.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _t('PDF tools', 'أدوات PDF', 'PDF-Werkzeuge'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: onSurface,
                  ),
                ),
                Text(
                  _t(
                    'New files. Fonts and images stay with each page.',
                    'ملفات جديدة. الخطوط والصور تبقى مع كل صفحة.',
                    'Erstellt neue Dateien mit den Schriften und Bildern der jeweiligen Seiten.',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: onSurface.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _t('Close', 'إغلاق', 'Schließen'),
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _files(Color onSurface) {
    return CustomScrollView(
      primary: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          sliver: SliverToBoxAdapter(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pick,
                  icon: const Icon(Icons.note_add_outlined, size: 16),
                  label: Text(_t('Add PDFs', 'إضافة ملفات', 'PDFs hinzufügen')),
                ),
                if (widget.currentBytes != null &&
                    widget.currentBytes!.isNotEmpty)
                  TextButton(
                    onPressed: _busy ? null : _useCurrent,
                    child: Text(
                      _t(
                        'Use open PDF',
                        'الملف المفتوح',
                        'Geöffnetes PDF verwenden',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_jobs.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _t(
                    'Add one or more PDFs. A semicolon separates range groups: 1-3; 8-10; 15',
                    'أضف ملفاً أو أكثر. الفاصلة المنقوطة تفصل مجموعات المدى: 1-3; 8-10; 15',
                    'Ein oder mehrere PDFs hinzufügen. Semikolons trennen Seitenbereiche, etwa 1–3; 8–10; 15.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: onSurface.withValues(alpha: 0.6)),
                ),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: _jobs.length,
            findChildIndexCallback: (key) {
              final index = _jobs.indexOf((key as ObjectKey).value as _Job);
              return index < 0 ? null : index;
            },
            itemBuilder: (BuildContext context, int index) {
              final _Job job = _jobs[index];
              final bool on = index == _selected;
              return Material(
                key: ObjectKey(job),
                color: on
                    ? widget.accent.withValues(alpha: 0.1)
                    : Colors.transparent,
                child: InkWell(
                  onTap: _busy || on
                      ? null
                      : () => _change(() => _selected = index),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                job.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            PopupMenuButton<_SourceAction>(
                              tooltip: _t(
                                'Input actions',
                                'خيارات الإدخال',
                                'Dateiaktionen',
                              ),
                              enabled: !_busy,
                              onSelected: (action) =>
                                  _editSource(index, action),
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: _SourceAction.earlier,
                                  enabled: index > 0,
                                  child: Text(
                                    _t(
                                      'Move earlier',
                                      'نقل إلى الأمام',
                                      'Nach oben',
                                    ),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _SourceAction.later,
                                  enabled: index < _jobs.length - 1,
                                  child: Text(
                                    _t(
                                      'Move later',
                                      'نقل إلى الخلف',
                                      'Nach unten',
                                    ),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _SourceAction.remove,
                                  child: Text(
                                    _t('Remove', 'إزالة', 'Entfernen'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Text(
                          _t(
                            '${job.pages} pages',
                            '${job.pages} صفحات',
                            '${job.pages} Seiten',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                        TextField(
                          controller: job.ranges,
                          enabled: !_busy,
                          onChanged: _settingsChanged,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: _t('Ranges', 'المدى', 'Seitenbereiche'),
                            hintText: '1-3; 8-',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _mergePane() {
    return _pad(<Widget>[
      _note(
        _t(
          'Joins the selected ranges in file order. Mix alternates between two files.',
          'يدمج النطاقات المحددة بترتيب الملفات. المزج يتناوب بين ملفين.',
          'Fügt die Seitenbereiche in Dateireihenfolge zusammen. Mischen wechselt zwischen zwei Dateien.',
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: <Widget>[
          FilledButton(
            onPressed: !_canRun ? null : _merge,
            child: Text(_t('Merge', 'دمج', 'Zusammenführen')),
          ),
          OutlinedButton(
            onPressed: _canRun && _jobs.length == 2 ? _mix : null,
            child: Text(_t('Mix two', 'مزج ملفين', 'Zwei Dateien mischen')),
          ),
        ],
      ),
    ]);
  }

  Widget _splitPane() {
    return _pad(<Widget>[
      _note(
        _t(
          'Cuts the selected file. Bookmark split starts a file at each outline page.',
          'يقص الملف المحدد. التقسيم حسب الإشارات يبدأ ملفاً عند كل إشارة.',
          'Teilt die ausgewählte Datei. Beim Teilen nach Lesezeichen beginnt jedes Lesezeichen eine Datei.',
        ),
      ),
      const SizedBox(height: 12),
      DropdownButton<PdfSplitKind>(
        value: _split,
        items: <DropdownMenuItem<PdfSplitKind>>[
          DropdownMenuItem(
            value: PdfSplitKind.every,
            child: Text(
              _t('Every N pages', 'كل عدد من الصفحات', 'Alle N Seiten'),
            ),
          ),
          DropdownMenuItem(
            value: PdfSplitKind.burst,
            child: Text(
              _t('One file per page', 'ملف لكل صفحة', 'Eine Datei je Seite'),
            ),
          ),
          DropdownMenuItem(
            value: PdfSplitKind.odd,
            child: Text(_t('Odd pages', 'الصفحات الفردية', 'Ungerade Seiten')),
          ),
          DropdownMenuItem(
            value: PdfSplitKind.even,
            child: Text(_t('Even pages', 'الصفحات الزوجية', 'Gerade Seiten')),
          ),
          DropdownMenuItem(
            value: PdfSplitKind.bookmarks,
            child: Text(_t('By bookmarks', 'حسب الإشارات', 'Nach Lesezeichen')),
          ),
        ],
        onChanged: _busy
            ? null
            : (PdfSplitKind? value) {
                if (value != null) {
                  _change(() => _split = value);
                }
              },
      ),
      if (_split == PdfSplitKind.every)
        SizedBox(
          width: 120,
          child: TextField(
            controller: _chunk,
            enabled: !_busy,
            onChanged: _settingsChanged,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: _t('Pages each', 'صفحات كل ملف', 'Seiten je Datei'),
            ),
          ),
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: !_canRun ? null : _splitFile,
        child: Text(
          _t('Split selected', 'تقسيم المحدد', 'Ausgewählte Datei teilen'),
        ),
      ),
    ]);
  }

  Widget _extractPane() {
    return _pad(<Widget>[
      _note(
        _t(
          'Each file keeps its own groups. Empty means the whole file. 1-3; 8-10; 15 from one file is three groups.',
          'كل ملف يحتفظ بمجموعاته. الفراغ يعني الملف كله. 1-3; 8-10; 15 من ملف واحد هي ثلاث مجموعات.',
          'Bereiche gelten pro Datei. Leer steht für alle Seiten. 1–3; 8–10; 15 ergibt drei Bereiche.',
        ),
      ),
      const SizedBox(height: 8),
      SegmentedButton<PdfExtractMode>(
        segments: <ButtonSegment<PdfExtractMode>>[
          ButtonSegment(
            value: PdfExtractMode.oneFile,
            label: Text(_t('One file', 'ملف واحد', 'Eine Datei')),
          ),
          ButtonSegment(
            value: PdfExtractMode.perRange,
            label: Text(
              _t('One file per range', 'ملف لكل مدى', 'Eine Datei pro Bereich'),
            ),
          ),
        ],
        selected: <PdfExtractMode>{_extractMode},
        onSelectionChanged: _busy
            ? null
            : (Set<PdfExtractMode> next) {
                _change(() => _extractMode = next.first);
              },
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: !_canRun ? null : _extract,
        child: Text(_t('Extract', 'استخراج', 'Extrahieren')),
      ),
    ]);
  }

  Widget _organizePane() {
    return _pad(<Widget>[
      _note(
        _t(
          'Order is 1-based. Repeating a number repeats the page. Remove uses the range field of the selected file.',
          'الترتيب يبدأ من 1. تكرار الرقم يكرر الصفحة. الحذف يستخدم مدى الملف المحدد.',
          'Die Reihenfolge beginnt bei 1. Wiederholte Zahlen vervielfältigen die Seite. Entfernen verwendet die Bereiche der ausgewählten Datei.',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _order,
        enabled: !_busy,
        onChanged: _settingsChanged,
        decoration: InputDecoration(
          labelText: _t('Page order', 'ترتيب الصفحات', 'Seitenreihenfolge'),
          hintText: '3, 1, 2, 2',
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          FilledButton(
            onPressed: !_canRun ? null : _reorder,
            child: Text(
              _t('Apply order', 'تطبيق الترتيب', 'Reihenfolge anwenden'),
            ),
          ),
          OutlinedButton(
            onPressed: !_canRun ? null : _reverse,
            child: Text(_t('Reverse', 'عكس', 'Umkehren')),
          ),
          OutlinedButton(
            onPressed: !_canRun ? null : _remove,
            child: Text(_t('Remove ranges', 'حذف المدى', 'Bereiche entfernen')),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: <Widget>[
          SizedBox(
            width: 140,
            child: TextField(
              controller: _at,
              enabled: !_busy,
              onChanged: _settingsChanged,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _t('Insert at', 'إدراج عند', 'Einfügen bei'),
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: !_canRun ? null : _blank,
            child: Text(_t('Blank page', 'صفحة فارغة', 'Leere Seite')),
          ),
        ],
      ),
    ]);
  }

  Widget _rotatePane() {
    return _pad(<Widget>[
      _note(
        _t(
          'A real 90° turn. A point at the top moves to the side. The page box is not rewritten into the other orientation.',
          'دوران حقيقي 90°. النقطة التي كانت في الأعلى تنتقل إلى الجانب. صندوق الصفحة لا يُعاد كتابته ليصبح بالاتجاه الآخر.',
          'Dreht den Seiteninhalt. Das ursprüngliche Seitenformat bleibt erhalten.',
        ),
      ),
      const SizedBox(height: 8),
      SegmentedButton<int>(
        segments: <ButtonSegment<int>>[
          ButtonSegment(
            value: -90,
            label: Text(_t('90° left', '90° يساراً', '90° links')),
          ),
          ButtonSegment(
            value: 90,
            label: Text(_t('90° right', '90° يميناً', '90° rechts')),
          ),
          ButtonSegment(value: 180, label: Text('180°')),
        ],
        selected: <int>{_degrees},
        onSelectionChanged: _busy
            ? null
            : (Set<int> next) {
                _change(() => _degrees = next.first);
              },
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: !_canRun ? null : _rotate,
        child: Text(
          _t('Rotate selected', 'تدوير المحدد', 'Ausgewählte Datei drehen'),
        ),
      ),
    ]);
  }

  Widget _appearancePane() {
    return _pad(<Widget>[
      _note(
        _t(
          'Overlay uses Helvetica and an opacity flag. It does not reshape Arabic, embed a font, or rewrite the page content. Crop only shrinks CropBox.',
          'الطبقة العلوية بخط Helvetica وعلامة شفافية. لا تشكّل العربية ولا تُضمّن خطاً ولا تعيد كتابة محتوى الصفحة. القصّ يصغّر CropBox فقط.',
          'Die Überlagerung verwendet Helvetica und Transparenz. Beim Zuschneiden wird der sichtbare Seitenbereich angepasst.',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _stamp,
        enabled: !_busy,
        onChanged: _settingsChanged,
        decoration: InputDecoration(
          labelText: _t(
            'Stamp (Latin)',
            'الختم (لاتيني)',
            'Stempel (lateinisch)',
          ),
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _headText,
        enabled: !_busy,
        onChanged: _settingsChanged,
        decoration: InputDecoration(
          labelText: _t('Header', 'ترويسة', 'Kopfzeile'),
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _bates,
        enabled: !_busy,
        onChanged: _settingsChanged,
        decoration: InputDecoration(
          labelText: _t('Bates prefix', 'بادئة الترقيم', 'Bates-Präfix'),
          hintText: 'QD',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _crop,
        enabled: !_busy,
        onChanged: _settingsChanged,
        decoration: InputDecoration(
          labelText: _t(
            'Crop left, bottom, right, top',
            'قص يسار، أسفل، يمين، أعلى',
            'Beschnitt links, unten, rechts, oben',
          ),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          FilledButton(
            onPressed: !_canRun ? null : _stampFile,
            child: Text(_t('Stamp', 'ختم', 'Stempeln')),
          ),
          OutlinedButton(
            onPressed: !_canRun ? null : _numberFile,
            child: Text(_t('Numbers', 'أرقام', 'Nummerieren')),
          ),
          OutlinedButton(
            onPressed: !_canRun ? null : _cropFile,
            child: Text(_t('Crop', 'قص', 'Zuschneiden')),
          ),
        ],
      ),
    ]);
  }

  Widget _results() {
    return Material(
      color: widget.accent.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: [
                Expanded(
                  child: Text(
                    _t(
                      'Results (${_outputs.length})',
                      'النتائج (${_outputs.length})',
                      'Ergebnisse (${_outputs.length})',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (!kIsWeb)
                  TextButton(
                    onPressed: _busy ? null : _saveAll,
                    child: Text(
                      _t('Save all…', 'حفظ الكل…', 'Alle speichern…'),
                    ),
                  ),
              ],
            ),
            if (_savedPath case final path?)
              Tooltip(
                message: path,
                child: Text(
                  _t(
                    'Saved to $path',
                    'تم الحفظ في $path',
                    'Gespeichert in $path',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            SizedBox(
              height: (_outputs.length.clamp(1, 3) * 40).toDouble(),
              child: ListView.builder(
                itemCount: _outputs.length,
                itemExtent: 40,
                itemBuilder: (context, index) {
                  final output = _outputs[index];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: _busy ? null : () => _openOutput(output),
                    leading: const Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 18,
                    ),
                    title: Text(
                      output.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(_t('Open', 'فتح', 'Öffnen')),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pad(List<Widget> children) {
    return ListView(padding: const EdgeInsets.all(16), children: children);
  }

  Widget _note(String text) {
    return Text(
      text,
      style: TextStyle(
        height: 1.35,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72),
      ),
    );
  }

  _Job? get _current {
    if (_jobs.isEmpty) {
      return null;
    }
    final int index = _selected.clamp(0, _jobs.length - 1);
    return _jobs[index];
  }

  Future<void> _pick() => _work(
    _t('Reading PDFs…', 'جارٍ قراءة الملفات…', 'PDFs werden gelesen…'),
    () async {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['pdf'],
        allowMultiple: true,
        // On desktop only request paths. The worker reads and parses each PDF.
        withData: kIsWeb,
      );
      if (result == null || !_isCurrent) return;
      await _import([
        for (final file in result.files)
          (name: file.name, bytes: file.bytes, path: kIsWeb ? null : file.path),
      ]);
    },
  );

  Future<void> _useCurrent() async {
    final bytes = widget.currentBytes;
    if (bytes == null || bytes.isEmpty) return;
    await _work(
      _t('Reading PDF…', 'جارٍ قراءة الملف…', 'PDF wird gelesen…'),
      () => _import([
        (name: widget.currentName ?? 'Document.pdf', bytes: bytes, path: null),
      ]),
    );
  }

  Future<void> _import(List<_ReadInput> inputs) async {
    final imported = await compute(
      _readInputs,
      inputs,
      debugLabel: 'read PDF tools sources',
    );
    if (!_isCurrent) return;
    setState(() {
      for (final file in imported.files) {
        _jobs.add(_Job(name: file.name, bytes: file.bytes, pages: file.pages));
      }
      if (imported.files.isNotEmpty) {
        _selected = _jobs.length - 1;
        _clearResults();
      }
      if (imported.failures.isNotEmpty) {
        _error = _t(
          'Could not add: ${imported.failures.join(', ')}',
          'تعذّرت إضافة: ${imported.failures.join('، ')}',
          'Dateien konnten nicht hinzugefügt werden: ${imported.failures.join(', ')}',
        );
      }
    });
  }

  void _editSource(int index, _SourceAction action) {
    if (_busy || index >= _jobs.length) return;
    final selected = _current;
    _change(() {
      final job = _jobs.removeAt(index);
      switch (action) {
        case _SourceAction.earlier:
          _jobs.insert(index - 1, job);
        case _SourceAction.later:
          _jobs.insert(index + 1, job);
        case _SourceAction.remove:
          job.dispose();
      }
      _selected = _jobs.indexOf(selected ?? job);
      if (_selected == -1) {
        _selected = _jobs.isEmpty ? 0 : index.clamp(0, _jobs.length - 1);
      }
    });
  }

  void _clearResults() {
    _outputs = const [];
    _savedPath = null;
  }

  void _change(VoidCallback change) {
    if (_busy) return;
    setState(() {
      change();
      _clearResults();
      _error = null;
    });
  }

  void _settingsChanged(String _) {
    if (_outputs.isNotEmpty || _error != null) {
      _change(() {});
    }
  }

  Future<void> _work(
    String description,
    AsyncCallback task, {
    bool saving = false,
    bool clearResults = false,
  }) async {
    if (_busy || !_isCurrent) return;
    setState(() {
      _working = description;
      _saving = saving;
      _error = null;
      if (clearResults) _clearResults();
    });
    try {
      await task();
    } on _ToolInputError catch (error) {
      if (_isCurrent) setState(() => _error = _inputError(error));
    } on FormatException catch (error) {
      if (_isCurrent) setState(() => _error = error.message);
    } on ArgumentError catch (error) {
      if (_isCurrent) {
        setState(() => _error = error.message?.toString() ?? '$error');
      }
    } on Object {
      if (_isCurrent) {
        setState(
          () => _error = saving
              ? _t(
                  'Could not save the results.',
                  'تعذّر حفظ النتائج.',
                  'Die Ergebnisse konnten nicht gespeichert werden.',
                )
              : _t(
                  'Could not process the PDF files.',
                  'تعذّرت معالجة ملفات PDF.',
                  'Die PDF-Dateien konnten nicht verarbeitet werden.',
                ),
        );
      }
    } finally {
      if (_isCurrent) {
        setState(() {
          _working = null;
          _saving = false;
        });
      }
    }
  }

  String _inputError(_ToolInputError error) => switch (error) {
    _ToolInputError.chunk => _t(
      'Enter a positive number of pages per file.',
      'أدخل عدداً موجباً من الصفحات لكل ملف.',
      'Eine positive Seitenzahl pro Datei eingeben.',
    ),
    _ToolInputError.order => _t(
      'Enter valid page numbers separated by commas.',
      'أدخل أرقام صفحات صحيحة تفصل بينها فواصل.',
      'Gültige, durch Kommas getrennte Seitenzahlen eingeben.',
    ),
    _ToolInputError.insert => _t(
      'Enter an insertion position from 1 through the page count plus one.',
      'أدخل موضع إدراج من 1 إلى عدد الصفحات زائد واحد.',
      'Eine Einfügeposition von 1 bis Seitenanzahl plus eins eingeben.',
    ),
    _ToolInputError.remove => _t(
      'Enter a range to remove.',
      'أدخل نطاقاً لحذفه.',
      'Einen Bereich zum Entfernen eingeben.',
    ),
    _ToolInputError.crop => _t(
      'Enter four non-negative crop values separated by commas.',
      'أدخل أربع قيم قص غير سالبة تفصل بينها فواصل.',
      'Vier nichtnegative, durch Kommas getrennte Beschnittwerte eingeben.',
    ),
    _ToolInputError.empty => _t(
      'No pages match the selected options.',
      'لا توجد صفحات تطابق الخيارات المحددة.',
      'Keine Seiten passen zu den ausgewählten Optionen.',
    ),
  };

  Future<void> _openOutput(PdfToolOutput output) async {
    final navigator = Navigator.of(context);
    final confirm = widget.confirmOpen;
    if (confirm == null) {
      navigator.pop(output);
      return;
    }
    await _work(
      _t('Opening result…', 'جارٍ فتح النتيجة…', 'Ergebnis wird geöffnet…'),
      () async {
        if (await confirm() && _isCurrent) navigator.pop(output);
      },
    );
  }

  Future<void> _saveAll() => _work(
    _t(
      'Saving results…',
      'جارٍ حفظ النتائج…',
      'Ergebnisse werden gespeichert…',
    ),
    () async {
      final directory = await FilePicker.platform.getDirectoryPath();
      if (directory == null || !_isCurrent) return;
      final path = await compute(_saveOutputs, (
        directory,
        _outputs,
      ), debugLabel: 'save PDF tools outputs');
      if (_isCurrent) setState(() => _savedPath = path);
    },
    saving: true,
  );

  void _merge() => _run(_Tool.merge, allSources: true);
  void _mix() => _run(_Tool.mix, allSources: true);
  void _splitFile() => _run(_Tool.split);
  void _extract() => _run(_Tool.extract, allSources: true);
  void _reorder() => _run(_Tool.reorder);
  void _reverse() => _run(_Tool.reverse);
  void _remove() => _run(_Tool.remove);
  void _blank() => _run(_Tool.blank);
  void _stampFile() => _run(_Tool.stamp);
  void _numberFile() => _run(_Tool.number);
  void _cropFile() => _run(_Tool.crop);
  void _rotate() => _run(_Tool.rotate);

  Future<void> _run(_Tool tool, {bool allSources = false}) async {
    final current = _current;
    if (_busy || current == null) return;
    final request = (
      tool: tool,
      sources: allSources
          ? _jobs.map((job) => job.source).toList()
          : [current.source],
      stem: p.basenameWithoutExtension(current.name),
      pages: current.pages,
      split: _split,
      extractMode: _extractMode,
      degrees: _degrees,
      order: _order.text,
      at: _at.text,
      chunk: _chunk.text,
      stamp: _stamp.text,
      header: _headText.text,
      bates: _bates.text,
      crop: _crop.text,
    );
    await _work(
      _t(
        'Processing PDF pages…',
        'جارٍ معالجة صفحات PDF…',
        'PDF-Seiten werden verarbeitet…',
      ),
      () async {
        final outputs = await compute(
          _runTool,
          request,
          debugLabel: 'run PDF tool',
        );
        if (_isCurrent) setState(() => _outputs = outputs);
      },
      clearResults: true,
    );
  }
}

enum _SourceAction { earlier, later, remove }

enum _Tool {
  merge,
  mix,
  split,
  extract,
  reorder,
  reverse,
  remove,
  blank,
  stamp,
  number,
  crop,
  rotate,
}

enum _ToolInputError implements Exception {
  chunk,
  order,
  insert,
  remove,
  crop,
  empty,
}

typedef _ReadInput = ({String name, Uint8List? bytes, String? path});
typedef _ReadOutput = ({String name, Uint8List bytes, int pages});

Future<({List<_ReadOutput> files, List<String> failures})> _readInputs(
  List<_ReadInput> inputs,
) async {
  final files = <_ReadOutput>[];
  final failures = <String>[];
  for (final input in inputs) {
    final name = input.name.isEmpty ? 'Document.pdf' : input.name;
    try {
      final path = input.path;
      final bytes =
          input.bytes ?? (path == null ? null : await File(path).readAsBytes());
      if (bytes == null || bytes.isEmpty) {
        failures.add(name);
        continue;
      }
      final file = PdfFile.open(bytes);
      if (file.pageCount == 0 || file.encrypted) {
        failures.add(name);
        continue;
      }
      files.add((name: name, bytes: bytes, pages: file.pageCount));
    } on Object {
      failures.add(name);
    }
  }
  return (files: files, failures: failures);
}

typedef _ToolRequest = ({
  _Tool tool,
  List<PdfPageSource> sources,
  String stem,
  int pages,
  PdfSplitKind split,
  PdfExtractMode extractMode,
  int degrees,
  String order,
  String at,
  String chunk,
  String stamp,
  String header,
  String bates,
  String crop,
});

List<PdfToolOutput> _runTool(_ToolRequest request) {
  final source = request.sources.first;
  final bytes = source.bytes;
  final ranges = source.ranges;
  switch (request.tool) {
    case _Tool.merge:
      return _single('merged', PdfToolbox.merge(request.sources));
    case _Tool.mix:
      return _single('mixed', PdfToolbox.mix(source, request.sources[1]));
    case _Tool.split:
      final spec = switch (request.split) {
        PdfSplitKind.every => PdfSplitSpec.every(
          _positive(request.chunk, _ToolInputError.chunk),
        ),
        PdfSplitKind.burst => const PdfSplitSpec.burst(),
        PdfSplitKind.odd => const PdfSplitSpec.odd(),
        PdfSplitKind.even => const PdfSplitSpec.even(),
        PdfSplitKind.bookmarks => const PdfSplitSpec.bookmarks(),
      };
      return _multiple(request.stem, PdfToolbox.split(bytes, spec));
    case _Tool.extract:
      final files = PdfToolbox.extract(
        request.sources,
        mode: request.extractMode,
      );
      return request.extractMode == PdfExtractMode.oneFile
          ? _single('extract', files.single)
          : _multiple('extract', files);
    case _Tool.reorder:
      final order = [
        for (final part in request.order.split(','))
          _positive(part, _ToolInputError.order) - 1,
      ];
      if (order.any((page) => page >= request.pages)) {
        throw _ToolInputError.order;
      }
      return _single('reordered', PdfToolbox.reorder(bytes, order));
    case _Tool.reverse:
      return _single('reversed', PdfToolbox.reverse(bytes));
    case _Tool.remove:
      if (ranges.isEmpty) throw _ToolInputError.remove;
      return _single('removed', PdfToolbox.remove(bytes, ranges));
    case _Tool.blank:
      final at = _positive(request.at, _ToolInputError.insert);
      if (at > request.pages + 1) throw _ToolInputError.insert;
      return _single('inserted', PdfToolbox.insertBlank(bytes, at - 1));
    case _Tool.stamp:
      return _single(
        'stamped',
        PdfToolbox.stamp(bytes, text: request.stamp, ranges: ranges),
      );
    case _Tool.number:
      return _single(
        'numbered',
        PdfToolbox.numberPages(
          bytes,
          bates: request.bates,
          header: request.header,
          ranges: ranges,
        ),
      );
    case _Tool.crop:
      final inset = request.crop
          .split(',')
          .map((part) => double.tryParse(part.trim()))
          .toList();
      if (inset.length != 4 ||
          inset.any((value) => value == null || !value.isFinite || value < 0)) {
        throw _ToolInputError.crop;
      }
      return _single(
        'cropped',
        PdfToolbox.crop(
          bytes,
          left: inset[0]!,
          bottom: inset[1]!,
          right: inset[2]!,
          top: inset[3]!,
          ranges: ranges,
        ),
      );
    case _Tool.rotate:
      return _single(
        'rotated',
        PdfToolbox.rotate(bytes, degrees: request.degrees, ranges: ranges),
      );
  }
}

int _positive(String raw, _ToolInputError error) {
  final value = int.tryParse(raw.trim());
  if (value == null || value < 1) throw error;
  return value;
}

List<PdfToolOutput> _single(String stem, Uint8List bytes) => [
  PdfToolOutput(bytes: bytes, name: '$stem.pdf'),
];

List<PdfToolOutput> _multiple(String stem, List<Uint8List> files) {
  if (files.isEmpty) throw _ToolInputError.empty;
  return [
    for (var index = 0; index < files.length; index++)
      PdfToolOutput(bytes: files[index], name: '$stem-${index + 1}.pdf'),
  ];
}

List<String> _groups(String raw) => [
  for (final part in raw.split(';'))
    if (part.trim().isNotEmpty) part.trim(),
];

Future<String> _saveOutputs(
  (String directory, List<PdfToolOutput> outputs) args,
) async {
  final (directory, outputs) = args;
  // A new directory avoids replacing files from earlier exports.
  final folder = await Directory(directory).createTemp('PDF results-');
  try {
    for (final output in outputs) {
      final name = output.name.replaceAll(RegExp(r'[/\\:\x00-\x1f]'), '_');
      final file = await File(
        p.join(folder.path, name),
      ).create(exclusive: true);
      await file.writeAsBytes(output.bytes, flush: true);
    }
    return folder.path;
  } on Object {
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // Preserve the original write failure.
    }
    rethrow;
  }
}
