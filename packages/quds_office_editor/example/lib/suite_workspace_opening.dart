part of 'suite_workspace.dart';

extension _DocumentOpening on _SuiteWorkspaceState {
  String get _recentFilesLabel =>
      _t('Recent files…', 'Zuletzt geöffnet…', 'الملفات الأخيرة…');

  Future<void> _openRecentFiles() async {
    if (!_fileActionsAvailable) return;
    try {
      final files = await _recentFiles.read();
      if (!mounted || !_fileActionsAvailable) return;
      final selected = await showDialog<StudioRecentFile>(
        context: _themedContext,
        builder: (dialogContext) => AlertDialog(
          title: Text(_recentFilesLabel.replaceFirst('…', '')),
          content: SizedBox(
            width: 520,
            child: files.isEmpty
                ? Text(
                    _t(
                      'No recently opened files.',
                      'Keine kürzlich geöffneten Dateien.',
                      'لا توجد ملفات مفتوحة مؤخرًا.',
                    ),
                  )
                : SizedBox(
                    height: math.min(files.length * 72.0, 390.0),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: files.length,
                      itemBuilder: (_, index) {
                        final file = files[index];
                        return ListTile(
                          leading: const Icon(Icons.insert_drive_file_outlined),
                          title: Text(
                            file.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            file.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.pop(dialogContext, file),
                        );
                      },
                    ),
                  ),
          ),
          actions: [
            if (files.isNotEmpty)
              TextButton(
                onPressed: () {
                  unawaited(_recentFiles.clear().catchError((Object _) {}));
                  Navigator.pop(dialogContext);
                },
                child: Text(_t('Clear list', 'Liste leeren', 'مسح القائمة')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_strings.close),
            ),
          ],
        ),
      );
      if (selected == null || !mounted || !_fileActionsAvailable) return;
      final access = await _recentFiles.begin(selected);
      try {
        if (!mounted || !_fileActionsAvailable) return;
        final name = StudioFiles.nameOf(access.path);
        final opened = await _openPickedFile(
          PickedOfficeFile(
            bytes: Uint8List(0),
            name: name,
            kind: StudioFiles.kindOf(name, Uint8List(0)),
            path: access.path,
          ),
          recentAccess: access,
          reportFailure: false,
        );
        if (!opened && mounted) _showRecentOpenFailure();
      } finally {
        await _releaseUnclaimedFileAccess(access);
      }
    } on Object {
      if (mounted) _showRecentOpenFailure();
    }
  }

  Future<void> _releaseUnclaimedFileAccess(StudioRecentAccess? access) async {
    if (access != null &&
        !_openDocuments.values.any(
          (open) => open.any((session) => session.hasAccess(access)),
        )) {
      await access.close();
    }
  }

  void _showRecentOpenFailure() => _toast(
    _t(
      'Could not reopen the file. Choose it again with File › Open.',
      'Datei konnte nicht erneut geöffnet werden. Wählen Sie sie über Datei › Öffnen erneut aus.',
      'تعذّر إعادة فتح الملف. اختره مجددًا من ملف › فتح.',
    ),
  );

  void _didOpenFile(
    PickedOfficeFile picked,
    SuiteApp app,
    StudioRecentAccess? access, {
    required String name,
    required String? writablePath,
    required String? sourceIdentity,
  }) {
    final path = picked.path;
    _updateWorkspace(() {
      _session(app).replace(
        name,
        sourceIdentity: sourceIdentity,
        writablePath: writablePath,
        access: access,
      );
    });
    if (_app == app && !_productivityActive) {
      unawaited(StudioWindow.setTitle('$_chromeTitle — CrispOffice'));
    }
    if (path != null && path.isNotEmpty && !kIsWeb) {
      unawaited(
        _recentFiles
            .remember(path, _nameFromPicked(picked))
            .catchError((Object _) {}),
      );
    }
  }

  Future<void> _openFile() async {
    if (!_fileActionsAvailable) return;
    try {
      await StudioWindow.show();
      final picked = await StudioFiles.open();
      if (picked == null || !mounted) return;
      await _openPickedFile(picked);
    } on Object catch (error) {
      if (mounted) _toast(_openFailureMessage(error));
    }
  }

  Future<bool> _openPickedFile(
    PickedOfficeFile picked, {
    StudioRecentAccess? recentAccess,
    bool reportFailure = true,
  }) async {
    if (_handlingPickedFile || !_fileActionIdle) return false;
    _handlingPickedFile = true;
    try {
      return await _readPickedFile(
        picked,
        recentAccess: recentAccess,
        reportFailure: reportFailure,
      );
    } finally {
      _handlingPickedFile = false;
    }
  }

  Future<bool> _readPickedFile(
    PickedOfficeFile picked, {
    required StudioRecentAccess? recentAccess,
    required bool reportFailure,
  }) async {
    var started = false;
    final SuiteApp previousApp = _app;
    // A document that gets its own tab is loaded beside the open ones and
    // joins them only once it could be read.
    StudioDocumentSession<Object>? incoming;
    try {
      final String lowerName = picked.name.toLowerCase();
      if (lowerName.endsWith('.iso') || lowerName.endsWith('.cdr')) {
        final Uint8List imageBytes = await StudioFiles.ensureBytes(picked);
        if (!mounted) return false;
        if (!StudioIsoImage.isIso(imageBytes)) {
          _toast(
            _t(
              'This ISO image is not a supported ISO 9660 image.',
              'Dieses ISO-Abbild ist kein unterstütztes ISO-9660-Abbild.',
              'صورة ISO هذه ليست صورة ISO 9660 مدعومة.',
            ),
          );
          return false;
        }
        await showStudioIsoImageDialog(
          _themedContext,
          strings: _strings,
          image: StudioIsoImage.parse(imageBytes),
          onExtract: (entry, bytes) async {
            final saved = await StudioFiles.save(
              bytes: bytes,
              fileName: entry.name,
            );
            if (saved && mounted) {
              _toast(
                _t(
                  'Extracted ${entry.name}.',
                  '${entry.name} wurde entpackt.',
                  'تم استخراج ${entry.name}.',
                ),
              );
            }
          },
        );
        return true;
      }
      final bool isPdf = lowerName.endsWith('.pdf');
      final SuiteApp? target = isPdf
          ? SuiteApp.pdf
          : switch (picked.kind) {
              OpcPackageKind.word => SuiteApp.word,
              OpcPackageKind.sheet => SuiteApp.excel,
              OpcPackageKind.slide => SuiteApp.powerpoint,
              _ => null,
            };
      final sourceIdentity = await StudioDocumentSession.resolvePath(
        picked.path,
      );
      if (!mounted || !_fileActionIdle) return false;
      if (target != null && _activateOpenDocument(target, sourceIdentity)) {
        return true;
      }
      if (isPdf) {
        return await _openStudioPdf(picked, recentAccess, sourceIdentity);
      }
      if (target == null) {
        _toast(
          _t(
            'Unknown file format.',
            StudioStrings.de('Unknown file format.'),
            'صيغة الملف غير معروفة.',
          ),
        );
        return false;
      }
      if (target != _app) _switchApp(target);
      if (!_canReplaceDocument(target)) incoming = _newSession(target);
      started = true;
      _updateWorkspace(() {
        _opening = true;
        _openHeavy = _pickedFileIsHeavy(picked);
        _openProgress = 0.04;
        _openStage = 'archive';
        _openDetail = null;
        _openName = picked.name;
      });
      _startOpenTicker();
      await WidgetsBinding.instance.endOfFrame;
      Uint8List bytes = await StudioFiles.ensureBytes(picked);
      if (!mounted) {
        return false;
      }
      final bool legacyWord =
          picked.kind == OpcPackageKind.word &&
          StudioFiles.isLegacyWordDoc(picked.name, bytes);
      if (legacyWord) {
        _updateWorkspace(() => _openStage = 'legacy-word');
        bytes = await StudioFiles.convertLegacyWordDoc(bytes);
        if (!mounted) return false;
      }
      final legacySheet =
          picked.kind == OpcPackageKind.sheet && lowerName.endsWith('.xls');
      if (legacySheet) {
        bytes = await StudioFiles.convertLegacySheet(bytes);
        if (!mounted) return false;
      }
      _updateWorkspace(() {
        _openHeavy = OfficeIsolateOpen.isHeavyBytes(bytes);
      });
      void onProgress(OfficeOpenProgress progress) {
        if (!mounted || !_opening) {
          return;
        }
        _updateWorkspace(() {
          _openStage = progress.stage;
          _openDetail = progress.detail;
          _openProgress = progress.value;
        });
      }

      String name = _nameFromPicked(picked);
      String? writablePath = picked.path;
      switch (picked.kind) {
        case OpcPackageKind.word:
          final bool importedOdt = OdtDocumentReader.isOdt(bytes);
          final controller =
              incoming?.controller as WordEditorController? ?? _word;
          await controller.loadBytesAsync(
            bytes,
            onProgress: onProgress,
            onFirstPage: (document, layout) {
              if (!mounted || !_opening) return;
              _updateWorkspace(() {
                _wordOpenPreview = WordEditorController(
                  document: document,
                  initialLayout: layout,
                  config: _word.config.copyWith(
                    mode: OfficeInteractionMode.viewing,
                    autofocus: false,
                  ),
                )..viewport.fit = ViewportFit.narrow;
              });
            },
          );
          if (!mounted) return false;
          // The active representation is DOCX. Never write those bytes over
          // the source ODT path; the first save chooses a new DOCX location.
          if (importedOdt || legacyWord) {
            writablePath = null;
            name = legacyWord
                ? StudioFiles.legacyDocxName(name)
                : StudioFiles.importedOdtSaveName(name);
          }
          final leftOut = controller.document.leftOut;
          if (leftOut.isNotEmpty) {
            _toast(_leftOutNotice(leftOut));
          }
          // Large dissertations can contain thousands of paragraphs and notes.
          // Keep automatic background proofing from competing with layout and
          // initial painting; explicit Check Document remains available.
          if (controller.document.paragraphs.length > 400 &&
              controller.proofing.schedule.backgroundCheck) {
            controller.proofing.schedule = controller.proofing.schedule
                .copyWith(backgroundCheck: false);
            _toast(
              _t(
                'Automatic background proofing is paused for this large document. Use Review › Check Document when ready.',
                'Die automatische Hintergrundprüfung ist für dieses große Dokument pausiert. Verwenden Sie Überprüfen › Dokument prüfen, wenn Sie bereit sind.',
                'تم إيقاف التدقيق التلقائي في الخلفية مؤقتًا لهذا المستند الكبير. استخدم مراجعة › تدقيق المستند عندما تكون جاهزًا.',
              ),
            );
          }
        case OpcPackageKind.sheet:
          final controller =
              incoming?.controller as SheetEditorController? ?? _sheet;
          await controller.loadBytesAsync(bytes, onProgress: onProgress);
          if (!mounted) return false;
          if (legacySheet) {
            writablePath = null;
            name = '${name.substring(0, name.length - 4)}.xlsx';
          }
        case OpcPackageKind.slide:
          final controller =
              incoming?.controller as SlideEditorController? ?? _slides;
          await controller.loadBytesAsync(bytes, onProgress: onProgress);
          if (!mounted) return false;
        case OpcPackageKind.unknown:
          break;
      }
      if (!mounted) return false;
      if (incoming case final session?) {
        incoming = null;
        _activateDocument(target, session);
      }
      _updateWorkspace(() => _openProgress = 1);
      _didOpenFile(
        picked,
        target,
        recentAccess,
        name: name,
        writablePath: writablePath,
        sourceIdentity: sourceIdentity,
      );
      return true;
    } catch (error) {
      if (mounted && started && _app != previousApp) _switchApp(previousApp);
      if (reportFailure && mounted) _toast(_openFailureMessage(error));
      return false;
    } finally {
      if (incoming != null) _disposeDocument(incoming);
      if (started) _stopOpenTicker();
      if (started && mounted) {
        final preview = _wordOpenPreview;
        _updateWorkspace(() {
          _wordOpenPreview = null;
          _opening = false;
          _openProgress = 0;
        });
        if (preview != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => preview.dispose(),
          );
        }
      }
    }
  }

  Future<bool> _openStudioPdf(
    PickedOfficeFile picked,
    StudioRecentAccess? recentAccess,
    String? sourceIdentity,
  ) async {
    final previous = _app;
    var started = false;
    var opened = false;
    var incoming = _canReplaceDocument(SuiteApp.pdf)
        ? null
        : _newSession(SuiteApp.pdf);
    final pdf = incoming?.controller as PdfEditorController? ?? _pdf;
    try {
      final name = _nameFromPicked(picked);
      started = true;
      _updateWorkspace(() {
        _opening = true;
        _openHeavy = false;
        _openName = name;
        _openStage = 'archive';
      });
      final bytes = await StudioFiles.ensureBytes(picked);
      if (!mounted) return false;
      try {
        await pdf.loadBytesAsync(bytes);
      } on PdfOpenException catch (error) {
        if (!_isPdfPasswordError(error) || !mounted) rethrow;
        final unlocked = await showStudioPdfPassword(
          _themedContext,
          name: name,
          t: _t,
          unlock: (password) async {
            try {
              await pdf.loadBytesAsync(bytes, password: password);
              return true;
            } on PdfOpenException catch (error) {
              if (_isPdfPasswordError(error)) return false;
              throw FormatException(_openFailureMessage(error));
            } on Object catch (error) {
              throw FormatException(_openFailureMessage(error));
            }
          },
        );
        if (!unlocked) return true;
      }
      if (!mounted) return false;
      if (_app != SuiteApp.pdf) _switchApp(SuiteApp.pdf);
      if (incoming case final session?) {
        incoming = null;
        _activateDocument(SuiteApp.pdf, session);
      }
      _didOpenFile(
        picked,
        SuiteApp.pdf,
        recentAccess,
        name: name,
        writablePath: picked.path,
        sourceIdentity: sourceIdentity,
      );
      opened = true;
      return true;
    } finally {
      if (incoming != null) _disposeDocument(incoming);
      if (mounted &&
          !opened &&
          previous != SuiteApp.pdf &&
          _app == SuiteApp.pdf) {
        _switchApp(previous);
      }
      if (started && mounted) _updateWorkspace(() => _opening = false);
    }
  }

  bool _isPdfPasswordError(PdfOpenException error) =>
      error.error == PdfOpenError.wrongPassword ||
      error.error == PdfOpenError.encrypted;

  /// What an opened file had that this one has no place for.
  String _leftOutNotice(Set<String> leftOut) {
    final names = [
      for (final (kind, en, de, ar) in const [
        (
          'cells',
          'text in covered table cells',
          'Text in verdeckten Tabellenzellen',
          'نص في خلايا جدول مغطاة',
        ),
        ('comments', 'some comments', 'einige Kommentare', 'بعض التعليقات'),
        ('forms', 'form fields', 'Formularfelder', 'حقول النماذج'),
        ('notes', 'some notes', 'einige Fußnoten', 'بعض الحواشي'),
        (
          'objects',
          'embedded objects',
          'eingebettete Objekte',
          'كائنات مضمّنة',
        ),
        (
          'ruby',
          'readings above words',
          'Lesungen über Wörtern',
          'القراءات فوق الكلمات',
        ),
        ('shapes', 'some shapes', 'einige Formen', 'بعض الأشكال'),
        (
          'zotero',
          'links of some citations to Zotero',
          'die Verbindung einiger Zitate mit Zotero',
          'ارتباط بعض الاستشهادات بـ Zotero',
        ),
      ])
        if (leftOut.contains(kind)) _t(en, de, ar),
    ].join(_t(', ', ', ', '، '));
    return _t(
      'Not taken over from the file: $names. The file itself stays as it is.',
      'Aus der Datei nicht übernommen: $names. Die Datei selbst bleibt, wie sie ist.',
      'لم يُنقل من الملف: $names. يبقى الملف نفسه كما هو.',
    );
  }

  String _openFailureMessage(Object error) {
    final Object root = error is StateError ? error.message : error;
    final PdfOpenError? kind = root is PdfOpenException
        ? root.error
        : _pdfOpenErrorFromText('$error');
    if (kind != null) {
      return switch (kind) {
        PdfOpenError.encrypted || PdfOpenError.wrongPassword => _t(
          'This PDF is password-protected.',
          'Diese PDF-Datei ist mit einem Passwort geschützt.',
          'الملف محمي بكلمة مرور.',
        ),
        PdfOpenError.unsupportedFilter => _t(
          'This PDF uses a stream filter that is not decoded yet.',
          'Diese PDF-Datei nutzt eine Komprimierung, die noch nicht unterstützt wird.',
          'المحرّك لا يفكّ هذا النوع من ضغط مجاري PDF بعد.',
        ),
        PdfOpenError.unsupportedHandler => _t(
          'This PDF uses an unsupported security handler.',
          'Diese PDF-Datei nutzt eine nicht unterstützte Verschlüsselung.',
          'معالج حماية PDF غير مدعوم.',
        ),
        PdfOpenError.limit => _t(
          'The file exceeds the safety limit.',
          'Die Datei überschreitet die Sicherheitsgrenze.',
          'الملف أكبر من حد الأمان.',
        ),
        PdfOpenError.badHeader || PdfOpenError.badXref => _t(
          'The PDF is damaged or its cross-reference table is invalid.',
          'Die PDF-Datei ist beschädigt oder ihre Querverweistabelle ist ungültig.',
          'ملف PDF تالف أو جدول الإسناد غير صالح.',
        ),
      };
    }
    if ('$error'.contains('ZipDeflate') || '$error'.contains('Flate')) {
      return _t(
        'Could not inflate a stream inside the PDF.',
        'Ein Teil der PDF-Datei konnte nicht entpackt werden.',
        'تعذر فك ضغط مجرى في ملف PDF.',
      );
    }
    return _t(
      'Could not open the file. The archive may be damaged or use an unsupported compression stream.',
      'Die Datei konnte nicht geöffnet werden. Sie ist möglicherweise beschädigt oder nutzt eine nicht unterstützte Komprimierung.',
      'تعذر فتح الملف. قد يكون الأرشيف تالفاً أو مضغوطاً بطريقة غير مدعومة بعد.',
    );
  }

  PdfOpenError? _pdfOpenErrorFromText(String text) {
    for (final PdfOpenError value in PdfOpenError.values) {
      if (text.contains('PdfOpenException.$value') ||
          text.contains('PdfOpenError.$value')) {
        return value;
      }
    }
    return null;
  }

  bool _pickedFileIsHeavy(PickedOfficeFile picked) {
    if (OfficeIsolateOpen.isHeavyBytes(picked.bytes)) {
      return true;
    }
    final String? path = picked.path;
    if (path == null || kIsWeb) {
      return false;
    }
    try {
      return File(path).lengthSync() >= OfficeSaveCost.isolateThresholdBytes;
    } on FileSystemException {
      return false;
    }
  }

  void _startOpenTicker() {
    _openTicker?.cancel();
    _openTicker = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!mounted || !_opening) {
        return;
      }
      _updateWorkspace(() {
        // Heavy opens receive real layout progress from the worker isolate.
        // Never invent a percentage while the engine is still working.
        if (_openHeavy) return;
        const double cap = 0.90;
        if (_openProgress < cap) _openProgress += 0.016;
      });
    });
  }

  void _stopOpenTicker() {
    _openTicker?.cancel();
    _openTicker = null;
  }

  String get _openStatusLabel {
    final int percent = (_openProgress * 100).round().clamp(0, 100);
    final String name = _openName;
    final String action = name.isEmpty
        ? (_t('Opening', StudioStrings.de('Opening'), 'جاري الفتح'))
        : (_t('Opening $name', '$name wird geöffnet', 'جاري فتح $name'));
    final String stage =
        _openDetail ??
        switch (_openStage) {
          'archive' => _t('archive', StudioStrings.de('archive'), 'الأرشيف'),
          'document' => _t('document', StudioStrings.de('document'), 'المستند'),
          'layout' => _t('layout', StudioStrings.de('layout'), 'التخطيط'),
          'formulas' => _t('formulas', StudioStrings.de('formulas'), 'الصيغ'),
          'apply' => _t('display', StudioStrings.de('display'), 'العرض'),
          'convert' => _t('convert', StudioStrings.de('convert'), 'التحويل'),
          _ => _openStage,
        };
    final String heavy = _openHeavy
        ? (_t(
            ' · large file',
            StudioStrings.de(' · large file'),
            ' · ملف كبير',
          ))
        : '';
    return '$action$heavy · $stage · $percent%';
  }
}
