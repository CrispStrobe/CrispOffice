part of 'suite_workspace.dart';

extension _DocumentSaving on _SuiteWorkspaceState {
  bool get _isSaving => _savePhase != _SavePhase.idle;

  String? get _activePath => _activeSession.writablePath;

  String get _defaultSaveName {
    final String name = _activeName.trim();
    if (name.isNotEmpty) {
      return name;
    }
    return _untitledName;
  }

  OpcPackageKind get _activeKind => switch (_app) {
    SuiteApp.word => OpcPackageKind.word,
    SuiteApp.excel => OpcPackageKind.sheet,
    SuiteApp.powerpoint => OpcPackageKind.slide,
    SuiteApp.pdf => OpcPackageKind.unknown,
  };

  bool _documentSaveIsHeavy(SuiteApp app) => switch (app) {
    SuiteApp.word => OfficeSaveCost.isHeavyWord(_word.document),
    SuiteApp.excel => OfficeSaveCost.isHeavyWorkbook(_sheet.workbook),
    SuiteApp.powerpoint => OfficeSaveCost.isHeavyPresentation(
      _slides.presentation,
    ),
    SuiteApp.pdf => false,
  };

  String get _saveStatusLabel {
    if (_savePhase == _SavePhase.picking) {
      return _t(
        'Choose save location',
        StudioStrings.de('Choose save location'),
        'اختر مكان الحفظ',
      );
    }
    final int percent = (_saveProgress * 100).round();
    final String name = _saveDisplayName ?? '';
    final String action = name.isEmpty
        ? (_t('Saving', StudioStrings.de('Saving'), 'جاري الحفظ'))
        : _t('Saving $name', '„$name“ wird gespeichert', 'جاري حفظ $name');
    final String heavy = _saveHeavy
        ? (_t(
            ' · large file',
            StudioStrings.de(' · large file'),
            ' · ملف كبير',
          ))
        : '';
    return '$action$heavy · $percent%';
  }

  void _startSaveTicker() {
    _saveTicker?.cancel();
    _saveTicker = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!mounted || _savePhase != _SavePhase.saving) {
        return;
      }
      _updateWorkspace(() {
        final double cap = _saveHeavy ? 0.78 : 0.88;
        final double step = _saveHeavy ? 0.006 : 0.018;
        if (_saveProgress < cap) {
          _saveProgress += step;
        }
      });
    });
  }

  void _stopSaveTicker() {
    _saveTicker?.cancel();
    _saveTicker = null;
  }

  Future<bool> _saveFile({
    bool saveAs = false,
    bool fromPdfTools = false,
  }) async {
    final canSave = fromPdfTools
        ? _app == SuiteApp.pdf && _fileActionIdle
        : _fileActionsAvailable;
    if (!canSave || !_hasActiveFile) return false;
    if (_app == SuiteApp.pdf && _pdf.file?.redactions.isNotEmpty == true) {
      _toast(
        _t(
          'Use Redact PDF to export the pending removals.',
          'Exportieren Sie die ausstehenden Schwärzungen über „PDF schwärzen“.',
          'استخدم «تنقيح PDF» لتصدير عمليات الإزالة المعلّقة.',
        ),
      );
      return false;
    }
    final SuiteApp savedApp = _app;
    final savedSession = _activeSession;
    final documentId = savedSession.documentId;
    final OfficeController? controller = savedApp == SuiteApp.pdf
        ? null
        : _active;
    final String name = _defaultSaveName;
    final String? existingPath = saveAs ? null : _activePath;
    final OpcPackageKind kind = _activeKind;
    _updateWorkspace(() {
      _saveDisplayName = name;
      _savePhase = _SavePhase.picking;
    });
    try {
      controller?.commitPendingEdits();
      final saveIsHeavy = _documentSaveIsHeavy(savedApp);
      final int revision = controller?.contentRevision ?? _pdf.contentRevision;
      final WmlDocument? word = savedApp == SuiteApp.word
          ? _word.document
          : null;
      final SmlWorkbook? workbook = savedApp == SuiteApp.excel
          ? _sheet.workbook
          : null;
      final PmlPresentation? presentation = savedApp == SuiteApp.powerpoint
          ? _slides.presentation
          : null;
      final PdfFile? pdfFile = savedApp == SuiteApp.pdf ? _pdf.file : null;
      bool sameDocument() =>
          savedSession.owns(documentId) &&
          switch (savedApp) {
            SuiteApp.word => identical(word, _word.document),
            SuiteApp.excel => identical(workbook, _sheet.workbook),
            SuiteApp.powerpoint => identical(
              presentation,
              _slides.presentation,
            ),
            SuiteApp.pdf => identical(pdfFile, _pdf.file),
          };
      bool markCleanIfUnchanged() {
        if (!sameDocument()) return false;
        final currentRevision =
            controller?.contentRevision ?? _pdf.contentRevision;
        if (currentRevision != revision) return false;
        _checkpoints.retire(documentId);
        savedSession.needsSave = false;
        controller != null ? controller.markClean() : _pdf.markClean();
        return true;
      }

      final editedPdf = pdfFile != null && _pdf.isDirty ? pdfFile : null;
      final Uint8List? pdfBytes = savedApp == SuiteApp.pdf
          ? await _pdf.saveBytesAsync()
          : null;
      if (!mounted) return false;

      if (kIsWeb) {
        _updateWorkspace(() {
          _saveHeavy = saveIsHeavy;
          _savePhase = _SavePhase.saving;
          _saveProgress = 0.04;
        });
        _startSaveTicker();
        await WidgetsBinding.instance.endOfFrame;
        final Uint8List bytes = pdfBytes ?? await controller!.saveBytesAsync();
        if (!mounted) return false;
        final bool saved = await StudioFiles.save(bytes: bytes, fileName: name);
        if (saved && mounted) markCleanIfUnchanged();
        if (saved && editedPdf != null) _reportPdfStandardsAfterSave(editedPdf);
        return saved;
      }

      String? path = existingPath;
      if (path == null) {
        _updateWorkspace(() => _savePhase = _SavePhase.picking);
        path = await StudioFiles.pickSavePath(fileName: name);
        if (path == null || !mounted) return false;
        path = StudioFiles.withExtension(path, name);
      }
      final sourceIdentity = await StudioDocumentSession.resolvePath(path);
      if (!mounted || !sameDocument()) return false;
      if (_openDocuments[savedApp]!.any(
        (session) =>
            !identical(session, savedSession) &&
            session.matchesPath(sourceIdentity),
      )) {
        _toast(
          _t(
            'That file is already open in another document.',
            'Diese Datei ist bereits in einem anderen Dokument geöffnet.',
            'هذا الملف مفتوح بالفعل في مستند آخر.',
          ),
        );
        return false;
      }
      _updateWorkspace(() {
        _saveHeavy = saveIsHeavy;
        _savePhase = _SavePhase.saving;
        _saveProgress = 0.04;
      });
      _startSaveTicker();
      await WidgetsBinding.instance.endOfFrame;
      if (pdfBytes != null) {
        await saveStudioBytes(path, pdfBytes);
      } else {
        await StudioFiles.saveOfficeToPath(
          path: path,
          kind: kind,
          word: word,
          workbook: workbook,
          presentation: presentation,
        );
      }
      if (!mounted) return false;
      if (sameDocument()) {
        savedSession.recordSave(
          path,
          name: StudioFiles.nameOf(path),
          sourceIdentity: sourceIdentity,
        );
      }
      final unchanged = markCleanIfUnchanged();
      if (editedPdf != null) _reportPdfStandardsAfterSave(editedPdf);
      _updateWorkspace(() => _saveProgress = 1);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      return unchanged;
    } catch (error) {
      if (mounted) {
        _toast(
          _t(
            'Could not save the file.',
            StudioStrings.de('Could not save the file.'),
            'تعذر حفظ الملف.',
          ),
        );
      }
      return false;
    } finally {
      _stopSaveTicker();
      if (mounted) {
        _updateWorkspace(() {
          _savePhase = _SavePhase.idle;
          _saveHeavy = false;
          _saveProgress = 0;
          _saveDisplayName = null;
        });
      }
    }
  }

  void _reportPdfStandardsAfterSave(PdfFile file) {
    if (!mounted) return;
    final PdfConformanceInspection standards;
    try {
      standards = PdfConformanceInspection.inspect(file);
    } on Object {
      return;
    }
    if (standards.hasPdfAIdentification || standards.hasPdfUaIdentification) {
      _toast(
        _t(
          'PDF saved. Its declared standard needs validation after editing.',
          'PDF gespeichert. Der deklarierte Standard muss nach der Bearbeitung validiert werden.',
          'تم حفظ ملف PDF. يتطلب المعيار المعلن تحققًا بعد التحرير.',
        ),
      );
    }
  }
}
