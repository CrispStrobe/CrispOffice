part of 'suite_workspace.dart';

extension _DocumentTabs on _SuiteWorkspaceState {
  bool _activateOpenDocument(SuiteApp app, String? sourceIdentity) {
    for (final session in _openDocuments[app]!) {
      if (!session.matchesPath(sourceIdentity)) continue;
      if (_app != app) _switchApp(app);
      _activateDocument(app, session);
      return true;
    }
    return false;
  }

  bool _isUnsaved(StudioDocumentSession<Object> session) =>
      !session.isClosed &&
      (session.needsSave ||
          switch (session.controller) {
            final OfficeController controller => controller.isDirty,
            final PdfEditorController controller => controller.isDirty,
            _ => false,
          });

  void _disposeDocument(StudioDocumentSession<Object> session) =>
      (session.controller as ChangeNotifier?)?.dispose();

  /// Whether the next document may take the active slot of [app]: nothing is
  /// open there, or only starter content that was never edited.
  bool _canReplaceDocument(SuiteApp app, {bool keepBlank = false}) {
    final session = _session(app);
    if (session.isClosed) return true;
    final starter =
        session.origin == StudioDocumentOrigin.sample ||
        !keepBlank && session.origin == StudioDocumentOrigin.blank;
    return starter && !_isUnsaved(session);
  }

  StudioDocumentSession<Object> _newSession(SuiteApp app) => switch (app) {
    SuiteApp.word => StudioDocumentSession<WordEditorController>(
      _untitledNameFor(app),
    )..controller = _createWord(),
    SuiteApp.excel => StudioDocumentSession<SheetEditorController>(
      _untitledNameFor(app),
    )..controller = _createSheet(SmlWorkbook()),
    SuiteApp.powerpoint => StudioDocumentSession<SlideEditorController>(
      _untitledNameFor(app),
    )..controller = _createSlides(PmlPresentation()),
    SuiteApp.pdf => StudioDocumentSession<PdfEditorController>(
      _untitledNameFor(app),
    )..controller = _createPdf(),
  };

  void _replaceWithBlank(SuiteApp app) {
    final session = _session(app);
    var number = 1;
    while (_openDocuments[app]!.any(
      (other) =>
          !identical(other, session) &&
          other.name == _untitledNameFor(app, number),
    )) {
      number++;
    }
    session.replace(
      _untitledNameFor(app, number),
      origin: StudioDocumentOrigin.blank,
    );
  }

  String _untitledNameFor(SuiteApp app, [int number = 1]) => switch (app) {
    SuiteApp.word => 'Document$number.docx',
    SuiteApp.excel => 'Book$number.xlsx',
    SuiteApp.powerpoint => 'Presentation$number.pptx',
    SuiteApp.pdf => number == 1 ? 'Document.pdf' : 'Document$number.pdf',
  };

  bool get _canSwitchDocument =>
      _fileActionsAvailable &&
      !_closingFile &&
      !(_app == SuiteApp.powerpoint && _slides.isPresenting);

  void _cycleDocument(int step) {
    final open = _openDocuments[_app]!;
    if (!_canSwitchDocument || open.length < 2) return;
    _activateDocument(
      _app,
      open[(open.indexOf(_activeSession) + step) % open.length],
    );
  }

  Widget _documentTabs(bool dark) {
    final app = _app;
    final open = _openDocuments[app]!;
    void withOpen(
      Object id,
      void Function(StudioDocumentSession<Object> session) action,
    ) {
      if (!_canSwitchDocument || _app != app) return;
      for (final session in List.of(open)) {
        if (identical(session, id)) action(session);
      }
    }

    return StudioDocumentTabs(
      tabs: [
        for (final session in open)
          (
            id: session,
            name: session.name,
            path: session.writablePath,
            unsaved: _isUnsaved(session),
          ),
      ],
      activeId: _activeSession,
      accent: _accent,
      dark: dark,
      closeLabel: _t('Close', 'Schließen', 'إغلاق'),
      unsavedLabel: _t(
        'Unsaved changes',
        'Ungespeicherte Änderungen',
        'تغييرات غير محفوظة',
      ),
      onSelect: _opening || _isSaving
          ? null
          : (id) => withOpen(id, (session) => _activateDocument(app, session)),
      onClose: _opening || _isSaving
          ? null
          : (id) =>
                withOpen(id, (session) => unawaited(_closeDocument(session))),
    );
  }

  /// Closing a background tab shows it for the save question, then returns.
  Future<void> _closeDocument(StudioDocumentSession<Object> session) async {
    final app = _app;
    final previous = _activeSession;
    _activateDocument(app, session);
    await _closeActiveFile();
    if (mounted &&
        _app == app &&
        session.isClosed &&
        _openDocuments[app]!.contains(previous)) {
      _activateDocument(app, previous);
    }
  }

  /// Makes [session] the document of [app], adding it after the current tab
  /// when it is new. Each controller keeps its own caret, selection, scroll
  /// position, zoom and undo history.
  void _activateDocument(SuiteApp app, StudioDocumentSession<Object> session) {
    final current = _session(app);
    if (identical(current, session)) return;
    if (app == _app && _findOpen) _closeFind();
    _dismissCommentContext();
    _dismissPdfNavigationMenu();
    _zoteroHostGeneration++;
    switch (app) {
      case SuiteApp.word:
        _word.commitPendingEdits();
        _word
          ..removeListener(_rebuildWord)
          ..proofing.removeListener(_rebuildWordProofing);
        _wordChromeTimer?.cancel();
        _wordChromeTimer = null;
        _lastWordChromeKey = null;
        _wordFooterTimer?.cancel();
      case SuiteApp.excel:
        // An unfinished cell entry stays in its own controller, as it does
        // when switching to another editor.
        _sheetController?.removeListener(_rebuild);
      case SuiteApp.powerpoint:
        _slidesController?.removeListener(_rebuild);
        _notesSlideIndex = -1;
      case SuiteApp.pdf:
        _pdfController?.removeListener(_rebuildPdfChrome);
        _lastPdfChromeKey = null;
        _pdfFind.clear();
    }
    _updateWorkspace(() {
      final open = _openDocuments[app]!;
      if (!open.contains(session)) {
        open.insert(open.indexOf(current) + 1, session);
      }
      switch (app) {
        case SuiteApp.word:
          _wordSession = session as StudioDocumentSession<WordEditorController>;
          _word.addListener(_rebuildWord);
          _wordProofing = _word.proofing..addListener(_rebuildWordProofing);
          _wordStatusChanges = Listenable.merge([_word, _wordViewportPage]);
          _wordPointerScale = _word.viewport.scale;
          _wordViewportPage.value = _word.visiblePageIndex;
          _printPreview = false;
        case SuiteApp.excel:
          _sheetSession =
              session as StudioDocumentSession<SheetEditorController>;
          _sheetController?.addListener(_rebuild);
        case SuiteApp.powerpoint:
          _slideSession =
              session as StudioDocumentSession<SlideEditorController>;
          _slidesController?.addListener(_rebuild);
        case SuiteApp.pdf:
          _pdfSession = session as StudioDocumentSession<PdfEditorController>;
          _pdfController?.addListener(_rebuildPdfChrome);
          _pdfViewportPage.value = _pdfController?.pageIndex ?? 0;
      }
      _clearPasteOptions();
    });
    if (app == SuiteApp.word) {
      _word.proofing.configure(_wordProofingService(_word));
      _syncLanguageId();
      _spacyGrammarEpoch++;
      _spacyGrammarKey = null;
      _word.proofing.configureManual(null);
      unawaited(_syncSpacyGrammar());
    }
    if (app != _app) return;
    unawaited(StudioWindow.setTitle('$_chromeTitle — CrispOffice'));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _app != app ||
          _productivityActive ||
          !identical(session, _session(app))) {
        return;
      }
      switch (app) {
        case SuiteApp.word:
          _wordFocus.requestFocus();
        case SuiteApp.excel:
          _sheetFocus.requestFocus();
        case SuiteApp.powerpoint:
          _slideFocus.requestFocus();
        case SuiteApp.pdf:
          break;
      }
    });
  }
}
