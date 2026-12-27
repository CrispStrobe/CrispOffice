part of 'suite_workspace.dart';

extension _WorkspaceShortcuts on _SuiteWorkspaceState {
  Map<ShortcutActivator, VoidCallback>
  _baseShortcutBindings() => <ShortcutActivator, VoidCallback>{
    if (StudioWindow.isDesktop) ...<ShortcutActivator, VoidCallback>{
      _fileShortcut(LogicalKeyboardKey.keyN): _newActiveFile,
      _fileShortcut(LogicalKeyboardKey.keyO): _openFile,
      _fileShortcut(LogicalKeyboardKey.keyW): _closeActiveFile,
    },
    if (_app == SuiteApp.word) ...{
      const SingleActivator(LogicalKeyboardKey.digit8, meta: true):
          _toggleWordFormattingMarks,
      const SingleActivator(
        LogicalKeyboardKey.digit8,
        control: true,
        shift: true,
      ): _toggleWordFormattingMarks,
    },
    const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true):
        _saveFileAs,
    const SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true):
        _saveFileAs,
    const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
    const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _undo,
    const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
    const SingleActivator(LogicalKeyboardKey.keyY, meta: true): _redo,
    const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true):
        _redo,
    const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true):
        _redo,
    const SingleActivator(LogicalKeyboardKey.keyA, control: true): _selectAll,
    const SingleActivator(LogicalKeyboardKey.keyA, meta: true): _selectAll,
    const SingleActivator(LogicalKeyboardKey.keyC, control: true): _copy,
    const SingleActivator(LogicalKeyboardKey.keyC, meta: true): _copy,
    if (studioZoteroDesktopAvailable) ...{
      const SingleActivator(LogicalKeyboardKey.keyC, control: true, alt: true):
          _addEditZoteroCitation,
      const SingleActivator(LogicalKeyboardKey.keyC, meta: true, alt: true):
          _addEditZoteroCitation,
      const SingleActivator(LogicalKeyboardKey.keyR, control: true, alt: true):
          _refreshZoteroCitations,
      const SingleActivator(LogicalKeyboardKey.keyR, meta: true, alt: true):
          _refreshZoteroCitations,
    },
    const SingleActivator(LogicalKeyboardKey.keyX, control: true): _cut,
    const SingleActivator(LogicalKeyboardKey.keyX, meta: true): _cut,
    const SingleActivator(LogicalKeyboardKey.keyV, control: true): _paste,
    const SingleActivator(LogicalKeyboardKey.keyV, meta: true): _paste,
    const SingleActivator(
      LogicalKeyboardKey.keyV,
      control: true,
      shift: true,
    ): () =>
        _pasteMode(OfficePasteMode.keepTextOnly),
    const SingleActivator(
      LogicalKeyboardKey.keyV,
      meta: true,
      shift: true,
    ): () =>
        _pasteMode(OfficePasteMode.keepTextOnly),
    const SingleActivator(LogicalKeyboardKey.escape): _workspaceEscape,
    const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openFind,
    const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _openFind,
    const SingleActivator(LogicalKeyboardKey.keyH, control: true): _openReplace,
    const SingleActivator(LogicalKeyboardKey.f3): _findNext,
    const SingleActivator(LogicalKeyboardKey.f7): _showSpelling,
    const SingleActivator(LogicalKeyboardKey.f7, shift: true):
        _word.requestThesaurus,
    const SingleActivator(LogicalKeyboardKey.keyB, control: true): _toggleBold,
    const SingleActivator(LogicalKeyboardKey.keyB, meta: true): _toggleBold,
    const SingleActivator(LogicalKeyboardKey.keyI, control: true):
        _toggleItalic,
    const SingleActivator(LogicalKeyboardKey.keyI, meta: true): _toggleItalic,
    const SingleActivator(LogicalKeyboardKey.keyU, control: true):
        _toggleUnderline,
    const SingleActivator(LogicalKeyboardKey.keyU, meta: true):
        _toggleUnderline,
    const SingleActivator(LogicalKeyboardKey.keyS, control: true): _saveFile,
    const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _saveFile,
    const SingleActivator(LogicalKeyboardKey.equal, control: true):
        _shortcutZoomIn,
    const SingleActivator(LogicalKeyboardKey.equal, meta: true):
        _shortcutZoomIn,
    const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true):
        _shortcutZoomIn,
    const SingleActivator(LogicalKeyboardKey.add, control: true):
        _shortcutZoomIn,
    const SingleActivator(LogicalKeyboardKey.minus, control: true):
        _shortcutZoomOut,
    const SingleActivator(LogicalKeyboardKey.minus, meta: true):
        _shortcutZoomOut,
    const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true):
        _shortcutZoomOut,
    const SingleActivator(LogicalKeyboardKey.digit0, control: true):
        _shortcutZoomReset,
    const SingleActivator(LogicalKeyboardKey.digit0, meta: true):
        _shortcutZoomReset,
  };

  Map<SingleActivator, VoidCallback> _contextualShortcuts() {
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return {};
    final help = {
      const SingleActivator(LogicalKeyboardKey.f1): _openWorkspaceHelp,
      if (_fileActionsAvailable) _commandSearchKey: _findCommand,
    };
    if (!_hasActiveFile || !_fileActionsAvailable) return help;
    final mac = StudioWindow.isMacOS;
    return {
      ...help,
      if (!mac) const SingleActivator(LogicalKeyboardKey.f12): _saveFileAs,
      if (mac) ...{
        const SingleActivator(LogicalKeyboardKey.keyG, meta: true): _findNext,
        const SingleActivator(LogicalKeyboardKey.keyG, meta: true, shift: true):
            _findPrevious,
      },
      if (_app != SuiteApp.powerpoint) ...{
        const SingleActivator(LogicalKeyboardKey.f5): _goTo,
        if (!mac)
          const SingleActivator(LogicalKeyboardKey.keyG, control: true): _goTo,
      },
      if (_app == SuiteApp.pdf) ...{
        _pdfHistoryShortcut(forward: false): _pdf.goBack,
        _pdfHistoryShortcut(forward: true): _pdf.goForward,
        if (_canEditPdfNavigation) _pdfAddBookmarkShortcut: _editPdfBookmark,
        _pdfPropertiesShortcut: _openPdfProperties,
      },
      if (_app == SuiteApp.word && _wordFullFormat)
        const SingleActivator(LogicalKeyboardKey.f3, shift: true):
            _word.cycleTextCase,
      if (_app == SuiteApp.excel && _canMutate)
        const SingleActivator(LogicalKeyboardKey.f3, shift: true):
            _openFunctionGuide,
      if (_app == SuiteApp.excel && _canMutate)
        const SingleActivator(LogicalKeyboardKey.f11, shift: true): _addSheet,
      if (_app == SuiteApp.powerpoint) ...{
        const SingleActivator(LogicalKeyboardKey.f5): _slideShowFromStart,
        const SingleActivator(LogicalKeyboardKey.f5, shift: true):
            _slideShowFromCurrent,
        if (mac) ...{
          const SingleActivator(
            LogicalKeyboardKey.enter,
            meta: true,
            shift: true,
          ): _slideShowFromStart,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true):
              _slideShowFromCurrent,
        },
        if (_canMutate) ...{
          if (mac)
            const SingleActivator(
              LogicalKeyboardKey.keyN,
              meta: true,
              shift: true,
            ): _addSlide
          else
            const SingleActivator(LogicalKeyboardKey.keyM, control: true):
                _addSlide,
          SingleActivator(
            LogicalKeyboardKey.keyD,
            control: !mac,
            meta: mac,
            shift: mac,
          ): _duplicateSlide,
        },
      },
    };
  }

  SingleActivator get _commandSearchKey =>
      _fileShortcut(LogicalKeyboardKey.slash);

  Future<void> _findCommand() async {
    if (!_fileActionsAvailable) return;
    final session = _activeSession;
    final id = session.documentId;
    final commands = _shortcutCallbacks();
    final actions = StudioShortcutCatalog.actions
        .where(
          (a) =>
              commands.containsKey(a.id) &&
              _shortcutAllowed(a.id) &&
              (a.id != 'edit.undo' || _canUndo) &&
              (a.id != 'edit.redo' || _canRedo) &&
              (a.id != 'file.print' || _canPrintActive) &&
              (_app != SuiteApp.pdf ||
                  ![
                    'navigate.replace',
                    'file.exportPdf',
                    'edit.pastePlain',
                  ].contains(a.id)),
        )
        .toList();
    final bindings = StudioShortcutCatalog.menuBindings(
      _acceptedShortcutOverrides(_baseShortcutBindings()),
      mac: StudioWindow.isMacOS,
    );
    final strings = _strings;
    final dialog = DialogRoute<String>(
      context: _themedContext,
      builder: (context) => Directionality(
        textDirection: strings.language == StudioLanguage.ar
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: StudioCommandSearch(
          strings: strings,
          bindings: bindings,
          actions: actions,
        ),
      ),
    );
    final selected = await Navigator.of(
      _themedContext,
      rootNavigator: true,
    ).push(dialog);
    if (selected == null) return;
    // The search field owns text actions until the dialog has left the overlay.
    await dialog.completed;
    if (!mounted ||
        _productivityActive ||
        !_wordRouteIsCurrent ||
        !identical(session, _activeSession) ||
        !identical(id, session.documentId) ||
        !_shortcutAllowed(selected)) {
      return;
    }
    commands[selected]?.call();
  }

  Future<void> _openWorkspaceHelp() async {
    final mac = StudioWindow.isMacOS;
    final command = mac ? '⌘' : 'Ctrl+';
    await showDialog<void>(
      context: _themedContext,
      builder: (context) => AlertDialog(
        title: Text(
          _t('CrispOffice Help', 'CrispOffice-Hilfe', 'مساعدة CrispOffice'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t(
                '${command}O opens a file. ${command}W closes the current file.',
                '${command}O öffnet eine Datei. ${command}W schließt die aktuelle Datei.',
                'يفتح ${command}O ملفًا، ويغلق ${command}W الملف الحالي.',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _t(
                '${command}P prints. ${command}Shift+P exports PDF.',
                '${command}P druckt. ${command}Shift+P exportiert als PDF.',
                'يطبع ${command}P، ويصدر ${command}Shift+P إلى PDF.',
              ),
            ),
            if (_app == SuiteApp.excel) ...[
              const SizedBox(height: 8),
              Text(
                _t(
                  'F2 edits a cell. ${mac ? 'Option' : 'Alt'}+Enter inserts a line break.',
                  'F2 bearbeitet eine Zelle. ${mac ? 'Option' : 'Alt'}+Eingabe fügt einen Zeilenumbruch ein.',
                  'يحرر F2 خلية، ويضيف ${mac ? 'Option' : 'Alt'}+Enter فاصل أسطر.',
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              unawaited(_openShortcutSettings());
            },
            child: Text(
              _t(
                'Keyboard shortcuts…',
                'Tastenkürzel…',
                'اختصارات لوحة المفاتيح…',
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_strings.close),
          ),
        ],
      ),
    );
  }

  Future<void> _goTo() async {
    final targetApp = _app;
    if (targetApp == SuiteApp.pdf) {
      final file = _pdf.file;
      if (file == null) return;
      final target = await showStudioPdfGoTo(
        _themedContext,
        file: file,
        currentPage: _pdf.pageIndex,
        t: _t,
      );
      if (!mounted ||
          target == null ||
          _app != targetApp ||
          !identical(file, _pdf.file)) {
        return;
      }
      if (target.destination case final destination?) {
        _pdf.goToDestination(destination);
      } else {
        _pdf.goToPage(target.pageIndex);
      }
      return;
    }
    final sheet = targetApp == SuiteApp.excel;
    final label = sheet
        ? _t('Cell reference', 'Zellbezug', 'مرجع الخلية')
        : _t('Page number', 'Seitenzahl', 'رقم الصفحة');
    var input = '';
    final target = await showDialog<String>(
      context: _themedContext,
      builder: (context) => AlertDialog(
        title: Text(_t('Go To…', 'Gehe zu…', 'انتقال إلى…')),
        content: TextField(
          autofocus: true,
          decoration: InputDecoration(labelText: label),
          onChanged: (value) => input = value,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('Cancel', 'Abbrechen', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input),
            child: Text(_t('Go', 'Gehe zu', 'انتقال')),
          ),
        ],
      ),
    );
    if (!mounted || target == null || targetApp != _app) return;
    try {
      if (sheet) {
        final address = target.trim();
        if (address.length > 16) throw const FormatException();
        final ref =
            _sheet.workbook
                .namedRange(address, onSheet: _sheet.sheet)
                ?.range
                .start ??
            SmlCellRef.parse(address);
        if (ref.col < 0 ||
            ref.col >= SmlWorksheet.excelColumnCount ||
            ref.row < 0 ||
            ref.row >= SmlWorksheet.excelRowCount) {
          throw const FormatException();
        }
        _navigateOffice(_sheet, () {
          _sheet.commitPendingEdits();
          _sheet.moveSelectionTo(ref);
        });
        _sheetFocus.requestFocus();
      } else {
        final page = int.tryParse(target.trim()) ?? 0;
        final pages = _word.pagedLayout.pages;
        if (page < 1 || page > pages.length) throw const FormatException();
        final first = pages[page - 1].lines.firstOrNull;
        if (first != null) _word.jumpToParagraph(first.paragraphIndex);
        if (_word.wrapsToWindow) {
          _wordFocus.requestFocus();
          return;
        }
        final viewport = _word.viewport;
        viewport.origin = Offset(
          viewport.origin.dx,
          _word.documentLaidOut.pageStackTop(
            page - 1,
            viewport.scale * 96 / 72,
          ),
        );
        _word.refresh();
        _wordFocus.requestFocus();
      }
    } on FormatException {
      _toast(_t('Invalid destination.', 'Ungültiges Ziel.', 'وجهة غير صالحة.'));
    }
  }

  String _shortcutCode(SingleActivator key) => StudioShortcutBinding(
    keyId: key.trigger.keyId,
    control: key.control,
    shift: key.shift,
    alt: key.alt,
    meta: key.meta,
  ).encode();

  static final Map<String, List<SingleActivator>> _shortcutAliases = {
    'edit.redo': [
      const SingleActivator(LogicalKeyboardKey.keyY, meta: true),
      const SingleActivator(
        LogicalKeyboardKey.keyZ,
        control: true,
        shift: true,
      ),
    ],
    'view.zoomIn': [
      const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true),
      const SingleActivator(LogicalKeyboardKey.add, control: true),
    ],
    'view.zoomOut': [
      const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true),
    ],
  };

  Set<String> _reservedShortcutCodes(
    Map<ShortcutActivator, VoidCallback> base,
  ) {
    final configurable = <String>{
      for (final action in StudioShortcutCatalog.actions)
        for (final mac in [false, true])
          if (action.defaultBinding(mac: mac) case final binding?)
            binding.encode(),
      for (final aliases in _shortcutAliases.values)
        for (final alias in aliases) _shortcutCode(alias),
    };
    return {
      for (final key in _contextualShortcuts().keys) _shortcutCode(key),
      if (StudioWindow.isMacOS) ...[
        _shortcutCode(
          const SingleActivator(LogicalKeyboardKey.keyH, meta: true),
        ),
        _shortcutCode(
          const SingleActivator(LogicalKeyboardKey.keyH, meta: true, alt: true),
        ),
        _shortcutCode(
          const SingleActivator(LogicalKeyboardKey.keyM, meta: true),
        ),
        _shortcutCode(
          const SingleActivator(LogicalKeyboardKey.keyM, meta: true, alt: true),
        ),
        _shortcutCode(
          const SingleActivator(LogicalKeyboardKey.keyQ, meta: true),
        ),
      ],
      for (final key in base.keys.whereType<SingleActivator>())
        if (!configurable.contains(_shortcutCode(key))) _shortcutCode(key),
    };
  }

  Map<String, String> _acceptedShortcutOverrides(
    Map<ShortcutActivator, VoidCallback> base,
  ) {
    final reserved = _reservedShortcutCodes(base);
    return {
      for (final entry in _shortcutOverrides.entries)
        if (StudioShortcutBinding.tryParse(entry.value) case final binding?)
          if (!reserved.contains(binding.encode())) entry.key: entry.value,
    };
  }

  Map<ShortcutActivator, VoidCallback> _withShortcutOverrides(
    Map<ShortcutActivator, VoidCallback> base, {
    void Function(String id, VoidCallback callback)? onMatch,
  }) {
    // Mail owns its focused key handlers. Keep the incoming empty shortcut map
    // so native text editing can reach Flutter's default text shortcuts.
    if (_productivityActive) {
      return const <ShortcutActivator, VoidCallback>{};
    }
    final overrides = _acceptedShortcutOverrides(base);
    final aliasCodes = {
      for (final aliases in _shortcutAliases.values)
        for (final alias in aliases) _shortcutCode(alias),
    };
    base.removeWhere(
      (key, _) =>
          key is SingleActivator && aliasCodes.contains(_shortcutCode(key)),
    );
    final callbacks = _shortcutCallbacks();
    if (!StudioWindow.isDesktop) {
      callbacks.remove('file.new');
      callbacks.remove('file.open');
      callbacks.remove('file.close');
    }
    final guarded = <String, VoidCallback>{
      for (final entry in callbacks.entries)
        entry.key: () {
          if (onMatch != null) {
            onMatch(entry.key, entry.value);
          } else if (_shortcutAllowed(entry.key)) {
            entry.value();
          }
        },
    };
    final merged = StudioShortcutCatalog.mergeBindings(
      base,
      overrides: overrides,
      callbacks: guarded,
      mac: StudioWindow.isMacOS,
    );
    final occupied = {
      for (final key in merged.keys.whereType<SingleActivator>())
        _shortcutCode(key),
    };
    // Preserve established alternate keys only while that action still uses
    // its default. A remap must remove the old Ctrl+Y/keypad route as well.
    for (final entry in _shortcutAliases.entries) {
      final callback = guarded[entry.key];
      if (callback == null || overrides.containsKey(entry.key)) continue;
      for (final alias in entry.value) {
        if (occupied.add(_shortcutCode(alias))) merged[alias] = callback;
      }
    }
    return merged;
  }

  Map<ShortcutActivator, VoidCallback> _reservedShortcutBindings() {
    if (_productivityActive || !_hasActiveFile) {
      return const <ShortcutActivator, VoidCallback>{};
    }
    final base = _baseShortcutBindings();
    final reserved = _reservedShortcutCodes(base);
    return {
      for (final entry in base.entries)
        if (entry.key is! SingleActivator ||
            reserved.contains(_shortcutCode(entry.key as SingleActivator)))
          entry.key: entry.value,
    };
  }

  Set<String> _managedShortcutCodes(Map<ShortcutActivator, VoidCallback> base) {
    final overrides = _acceptedShortcutOverrides(base);
    final callbacks = _shortcutCallbacks();
    if (!StudioWindow.isDesktop) {
      callbacks.remove('file.new');
      callbacks.remove('file.open');
      callbacks.remove('file.close');
    }
    return {
      for (final action in StudioShortcutCatalog.actions)
        if (callbacks.containsKey(action.id)) ...{
          for (final mac in [false, true])
            if (action.defaultBinding(mac: mac) case final binding?)
              binding.encode(),
          if (overrides[action.id] case final stored?)
            StudioShortcutBinding.tryParse(stored)!.encode(),
          for (final alias
              in _shortcutAliases[action.id] ?? <SingleActivator>[])
            _shortcutCode(alias),
        },
    };
  }

  KeyEventResult _dispatchConfiguredShortcut(
    KeyEvent event, {
    OfficeController? document,
  }) {
    if (!mounted || (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (event is KeyDownEvent &&
        (key.keyId >= LogicalKeyboardKey.f1.keyId &&
                key.keyId <= LogicalKeyboardKey.f12.keyId ||
            keyboard.isControlPressed ||
            keyboard.isMetaPressed ||
            (_app == SuiteApp.pdf && keyboard.isAltPressed)) &&
        _focusedTextInput == null &&
        (document == null ||
            (_app != SuiteApp.pdf && identical(document, _active)))) {
      for (final entry in _contextualShortcuts().entries) {
        if (entry.key.accepts(event, keyboard)) {
          _workspaceDirectionChord.reset();
          entry.value();
          return KeyEventResult.handled;
        }
      }
    }
    final code = StudioShortcutBinding(
      keyId: event.logicalKey.keyId,
      control: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
      meta: keyboard.isMetaPressed,
    ).encode();
    final base = _baseShortcutBindings();
    if (!_managedShortcutCodes(base).contains(code)) {
      return KeyEventResult.ignored;
    }
    // A document must not fall back to an old default after its host retired
    // the chord. Native text fields, however, retain their own default keys.
    final declined = document == null
        ? KeyEventResult.ignored
        : KeyEventResult.handled;
    if (document != null) _workspaceDirectionChord.reset();
    if (_productivityActive ||
        !mounted ||
        !_wordRouteIsCurrent ||
        (document != null &&
            (_app == SuiteApp.pdf || !identical(document, _active)))) {
      return declined;
    }
    if (document != null) {
      final composing = switch (document) {
        WordEditorController controller => controller.input.composing,
        SheetEditorController controller =>
          controller.cellEditor.bridge.composing,
        SlideEditorController controller =>
          controller.textEditor.bridge.composing,
        _ => TextRange.empty,
      };
      if (composing.isValid && !composing.isCollapsed) return declined;
    }
    var dispatched = false;
    final bindings = _withShortcutOverrides(
      base,
      onMatch: (id, callback) {
        if (_shortcutAllowed(id)) {
          dispatched = true;
          callback();
        }
      },
    );
    for (final entry in bindings.entries) {
      if (entry.key.accepts(event, keyboard)) {
        entry.value();
        break;
      }
    }
    if (dispatched) _workspaceDirectionChord.reset();
    return dispatched ? KeyEventResult.handled : declined;
  }

  EditableText? get _focusedTextInput {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final widget = focusContext?.widget;
    return widget is EditableText
        ? widget
        : focusContext?.findAncestorWidgetOfExactType<EditableText>();
  }

  KeyEventResult _onWorkspaceKey(FocusNode node, KeyEvent event) {
    if (_productivityActive &&
        event is KeyDownEvent &&
        (_menuBinding('file.new')?.accepts(event, HardwareKeyboard.instance) ??
            false)) {
      _createProductivityItem();
      return KeyEventResult.handled;
    }
    final shortcut = _dispatchConfiguredShortcut(event);
    if (shortcut != KeyEventResult.ignored) return shortcut;
    if (_focusedTextInput != null) {
      _workspaceDirectionChord.reset();
      return KeyEventResult.ignored;
    }
    return _onWorkspaceDirectionKey(node, event);
  }

  bool _shortcutAllowed(String id) {
    if (!mounted) return false;
    // Native text Actions remain valid in Mail or a dialog. Their fallback
    // separately refuses to reach a hidden document.
    if (id.startsWith('edit.')) {
      return _hasActiveFile || _focusedTextInput != null;
    }
    if (_productivityActive || !_wordRouteIsCurrent) {
      return false;
    }
    if (id == 'file.new' || id == 'file.open') return _fileActionsAvailable;
    if (!_hasActiveFile) return false;
    if (id == 'view.nextDocument' || id == 'view.previousDocument') {
      return _canSwitchDocument && _openDocuments[_app]!.length > 1;
    }
    if (id.startsWith('file.')) return _fileActionsAvailable;
    if (id == 'view.scriptKeyboard') return _app != SuiteApp.pdf;
    final textInput = _focusedTextInput != null;
    if (id == 'view.formattingMarks') {
      return _app == SuiteApp.word && !_printPreview && !textInput;
    }
    final commentFormatting =
        id == 'format.bold' ||
        id == 'format.italic' ||
        id == 'format.underline';
    if (id == 'format.bold' && _app != SuiteApp.word) {
      return _canMutate &&
          !textInput &&
          (_app == SuiteApp.excel ||
              _app == SuiteApp.powerpoint && _canEditSlideText);
    }
    if (id.startsWith('format.') ||
        id.startsWith('insert.') ||
        id == 'review.trackChanges') {
      return _app == SuiteApp.word &&
          _word.config.allowsMutation &&
          (commentFormatting ? _canMutate : _wordFullFormat) &&
          !textInput;
    }
    if (id.startsWith('review.')) {
      return _app == SuiteApp.word && !textInput;
    }
    return true;
  }

  Map<String, VoidCallback> _shortcutCallbacks() => <String, VoidCallback>{
    'file.new': () => unawaited(_newActiveFile()),
    'file.open': () => unawaited(_openFile()),
    'file.save': () => unawaited(_saveFile()),
    'file.saveAs': () => unawaited(_saveFileAs()),
    'file.close': () => unawaited(_closeActiveFile()),
    'view.nextDocument': () => _cycleDocument(1),
    'view.previousDocument': () => _cycleDocument(-1),
    'file.print': _printFile,
    'file.exportPdf': _exportPdf,
    'edit.undo': () => _dispatchTextAction(
      const UndoTextIntent(SelectionChangedCause.keyboard),
      _undo,
    ),
    'edit.redo': () => _dispatchTextAction(
      const RedoTextIntent(SelectionChangedCause.keyboard),
      _redo,
    ),
    'edit.cut': () => _dispatchTextAction(
      const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
      _cut,
    ),
    'edit.copy': () => _dispatchTextAction(CopySelectionTextIntent.copy, _copy),
    'edit.paste': () => _dispatchTextAction(
      const PasteTextIntent(SelectionChangedCause.keyboard),
      _paste,
    ),
    'edit.pastePlain': () => _dispatchTextAction(
      const PasteTextIntent(SelectionChangedCause.keyboard),
      () => unawaited(_pasteMode(OfficePasteMode.keepTextOnly)),
    ),
    'edit.selectAll': () => _dispatchTextAction(
      const SelectAllTextIntent(SelectionChangedCause.keyboard),
      _selectAll,
    ),
    'format.bold': _toggleBold,
    'format.italic': _toggleItalic,
    'format.underline': _toggleUnderline,
    'format.superscript': () => _toggleVertAlign(WmlVertAlign.superscript),
    'format.subscript': () => _toggleVertAlign(WmlVertAlign.subscript),
    'format.alignLeft': () => _setAlign(WmlJustification.left),
    'format.center': () => _setAlign(WmlJustification.center),
    'format.alignRight': () => _setAlign(WmlJustification.right),
    'format.justify': () => _setAlign(WmlJustification.justify),
    'format.bullets': () => _word.toggleList(numbered: false),
    'format.normalStyle': () => _word.applyStyle('Normal'),
    'format.numbering': () => _word.toggleList(numbered: true),
    'format.indent': () => _nudgeIndent(18),
    'format.outdent': () => _nudgeIndent(-18),
    'format.growFont': () => _nudgeFontSize(2),
    'format.shrinkFont': () => _nudgeFontSize(-2),
    'format.singleSpacing': () => _setLineSpacing(1.0),
    'format.doubleSpacing': () => _setLineSpacing(2.0),
    'format.oneAndHalfSpacing': () => _setLineSpacing(1.5),
    for (var level = 1; level <= 3; level++)
      'format.heading$level': () => _word.applyHeading(level),
    'insert.pageBreak': _insertPageBreak,
    'insert.columnBreak': _word.insertColumnBreak,
    'insert.link': () => unawaited(_insertWordLink(kind: StudioLinkKind.web)),
    'insert.comment': _newWordComment,
    'review.trackChanges': () =>
        _word.setTrackRevisions(!_word.document.trackRevisions),
    'review.spelling': () => unawaited(_showSpelling()),
    'review.thesaurus': _word.requestThesaurus,
    'navigate.find': _openFind,
    'navigate.replace': _openReplace,
    'view.formattingMarks': _toggleWordFormattingMarks,
    'view.scriptKeyboard': _toggleScriptKeyboard,
    'view.zoomIn': _shortcutZoomIn,
    'view.zoomOut': _shortcutZoomOut,
    'view.zoomReset': _shortcutZoomReset,
  };

  SingleActivator _fileShortcut(LogicalKeyboardKey key, {bool shift = false}) =>
      SingleActivator(
        key,
        meta: StudioWindow.isMacOS,
        control: !StudioWindow.isMacOS,
        shift: shift,
      );

  SingleActivator? _menuBinding(String id) =>
      StudioShortcutCatalog.menuBindings(
        _acceptedShortcutOverrides(_baseShortcutBindings()),
        mac: StudioWindow.isMacOS,
      )[id]?.activator;
}
