part of 'suite_workspace.dart';

extension _DocumentRecovery on _SuiteWorkspaceState {
  void _toggleRecovery() {
    _updateWorkspace(() {
      if (_checkpointTimer != null) {
        _checkpointTimer?.cancel();
        _checkpointTimer = null;
      } else {
        _checkpointTimer = Timer.periodic(
          widget.recoveryInterval!,
          (_) => unawaited(_checkpointDocuments()),
        );
      }
    });
  }

  Future<StudioRecoveryStore> _documentRecovery() async {
    final injected = widget.documentRecovery;
    if (injected != null) return injected;
    if (kIsWeb) return browserRecovery();
    final support = await getApplicationSupportDirectory();
    return StudioDocumentRecovery(
      Directory(
        '${support.path}${Platform.pathSeparator}CrispOffice'
        '${Platform.pathSeparator}DocumentRecovery',
      ),
    );
  }

  Future<Uint8List>? _recoveryBytes(
    Object? controller, {
    required bool automatic,
  }) {
    if (controller is PdfEditorController) {
      final file = controller.file;
      if (file == null || file.encrypted || file.redactions.isNotEmpty) {
        return null;
      }
      return controller.saveBytesAsync();
    }
    if (controller is! OfficeController || controller.isDisposed) return null;
    // A background timer must never end an in-progress edit.
    if (automatic &&
        switch (controller) {
          WordEditorController c =>
            c.noteEditingTarget != null || !c.input.composing.isCollapsed,
          SheetEditorController c => c.cellEditor.editing,
          SlideEditorController c => c.textEditor.editing,
          _ => true,
        }) {
      return null;
    }
    return controller.saveBytesAsync();
  }

  Future<void> _checkpointDocuments() async {
    if (!mounted ||
        _checkpointRunning ||
        _opening ||
        _isSaving ||
        _closingFile) {
      return;
    }
    _checkpointRunning = true;
    var failed = false;
    try {
      final sessions = _openDocuments.values.expand((items) => items).toList();
      for (final session in sessions) {
        if (!mounted || _opening || _isSaving || _closingFile) return;
        final controller = session.controller;
        final id = session.documentId;
        if (!_isUnsaved(session) ||
            controller is PdfEditorController &&
                (controller.file?.encrypted != false ||
                    controller.file?.redactions.isNotEmpty != false)) {
          _checkpoints.retire(id);
          continue;
        }
        final revision = switch (controller) {
          OfficeController c => c.contentRevision,
          PdfEditorController c => c.contentRevision,
          _ => null,
        };
        if (revision == null) continue;
        try {
          await _checkpoints.capture(
            id,
            revision,
            session.name,
            store: _documentRecovery,
            encode: () => _recoveryBytes(controller, automatic: true),
            current: () =>
                mounted &&
                session.owns(id) &&
                identical(session.controller, controller) &&
                _isUnsaved(session) &&
                (controller is! PdfEditorController ||
                    controller.file?.redactions.isEmpty == true),
          );
        } on Object {
          failed = true;
        }
      }
      if (failed && mounted && !_checkpointWarning) _showRecoveryFailure();
      _checkpointWarning = failed;
    } finally {
      _checkpointRunning = false;
    }
  }

  Future<void> _createRecoveryCopy() async {
    if (!_fileActionsAvailable || !_hasActiveFile) return;
    final session = _activeSession;
    final id = session.documentId;
    _updateWorkspace(() {
      _saveDisplayName = session.name;
      _savePhase = _SavePhase.saving;
    });
    try {
      final recovery = await _documentRecovery();
      if (!mounted || !session.owns(id)) return;
      final bytes = await _recoveryBytes(session.controller, automatic: false);
      if (bytes == null) {
        if (mounted) {
          _toast(
            _t(
              'Recovery is unavailable for encrypted PDFs or pending redactions.',
              'Keine Wiederherstellung für verschlüsselte PDFs oder offene Schwärzungen.',
              'الاسترداد غير متاح لملفات PDF المشفرة أو عند وجود تنقيحات معلّقة.',
            ),
          );
        }
        return;
      }
      if (!mounted || !session.owns(id)) return;
      final copy = await recovery.write(
        session.name,
        bytes,
        id: _manualCopies[id],
      );
      _manualCopies[id] = copy;
      if (mounted) {
        _toast(
          _t(
            'Recovery copy created.',
            'Wiederherstellungskopie erstellt.',
            'تم إنشاء نسخة الاسترداد.',
          ),
        );
      }
    } on Object {
      if (mounted) _showRecoveryFailure();
    } finally {
      if (mounted) {
        _updateWorkspace(() {
          _savePhase = _SavePhase.idle;
          _saveDisplayName = null;
        });
      }
    }
  }

  Future<void> _showRecoveryCopies() async {
    if (!_fileActionsAvailable) return;
    try {
      final recovery = await _documentRecovery();
      final copies = await recovery.list();
      if (!mounted || !_fileActionsAvailable) return;
      final selected = await showDialog<({StudioRecoveryCopy copy, bool delete})>(
        context: _themedContext,
        builder: (context) => AlertDialog(
          title: Text(
            _t('Recovery Copies', 'Wiederherstellungskopien', 'نسخ الاسترداد'),
          ),
          content: SizedBox(
            width: 420,
            height: copies.isEmpty ? null : 280,
            child: copies.isEmpty
                ? Text(
                    _t(
                      'No recovery copies',
                      'Keine Wiederherstellungskopien',
                      'لا توجد نسخ استرداد',
                    ),
                  )
                : ListView(
                    children: [
                      for (final copy in copies)
                        ListTile(
                          title: Text(copy.name),
                          subtitle: Text(
                            '${MaterialLocalizations.of(context).formatCompactDate(copy.modified.toLocal())} '
                            '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(copy.modified.toLocal()))}',
                          ),
                          onTap: () => Navigator.pop(context, (
                            copy: copy,
                            delete: false,
                          )),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: _t(
                              'Delete Recovery Copy',
                              'Wiederherstellungskopie löschen',
                              'حذف نسخة الاسترداد',
                            ),
                            onPressed: () => Navigator.pop(context, (
                              copy: copy,
                              delete: true,
                            )),
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_strings.close),
            ),
          ],
        ),
      );
      if (selected == null || !mounted || !_fileActionsAvailable) {
        return;
      }
      if (selected.delete) {
        final confirmed = await showDialog<bool>(
          context: _themedContext,
          builder: (context) => AlertDialog(
            title: Text(
              _t(
                'Delete this recovery copy?',
                'Diese Wiederherstellungskopie löschen?',
                'حذف نسخة الاسترداد هذه؟',
              ),
            ),
            content: Text(selected.copy.name),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_t('Cancel', 'Abbrechen', 'إلغاء')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(_t('Delete', 'Löschen', 'حذف')),
              ),
            ],
          ),
        );
        if (confirmed == true) await recovery.delete(selected.copy);
        return;
      }
      final bytes = await recovery.read(selected.copy);
      if (!mounted || !_fileActionsAvailable) return;
      final opened = await _openPickedFile(
        PickedOfficeFile(
          bytes: bytes,
          name: selected.copy.name,
          kind: StudioFiles.kindOf(selected.copy.name, bytes),
        ),
        reportFailure: false,
      );
      if (!mounted) return;
      if (opened) {
        _activeSession.needsSave = true;
        _updateWorkspace(() {});
      } else {
        _showRecoveryFailure();
      }
    } on Object {
      if (mounted) _showRecoveryFailure();
    }
  }

  void _showRecoveryFailure() => _toast(
    _t(
      'Could not access the recovery copy.',
      'Auf die Wiederherstellungskopie konnte nicht zugegriffen werden.',
      'تعذر الوصول إلى نسخة الاسترداد.',
    ),
  );
}
