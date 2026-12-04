import 'studio_strings.dart';

extension StudioMailSyncStrings on StudioStrings {
  String _text(String en, String de, String ar) => switch (language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  String get mailSync =>
      _text('Offline mail', 'Offline-E-Mails', 'البريد المتاح دون اتصال');
  String get mailSyncStart => _text(
    'Save message list',
    'Nachrichtenliste speichern',
    'حفظ قائمة الرسائل',
  );
  String get mailSyncContinue => _text(
    'Save more list entries',
    'Weitere Listeneinträge speichern',
    'حفظ المزيد من عناصر القائمة',
  );
  String get mailSyncCheckChanges => _text(
    'Update saved list',
    'Gespeicherte Liste aktualisieren',
    'تحديث القائمة المحفوظة',
  );
  String get mailSyncStop => _text('Stop', 'Anhalten', 'إيقاف');
  String get mailSyncStopping =>
      _text('Stopping…', 'Wird angehalten…', 'جارٍ الإيقاف…');
  String get mailSyncClosing =>
      _text('Closing…', 'Wird geschlossen…', 'جارٍ الإغلاق…');
  String get mailSyncPrevious =>
      _text('Previous page', 'Vorherige Seite', 'الصفحة السابقة');
  String get mailSyncNext =>
      _text('Next page', 'Nächste Seite', 'الصفحة التالية');

  String get mailSyncHelp => _text(
    'About offline mail',
    'Über Offline-E-Mails',
    'حول البريد المتاح دون اتصال',
  );
  String get mailSyncSettings => _text(
    'Offline settings and storage',
    'Offline-Einstellungen und Speicher',
    'إعدادات البريد دون اتصال والتخزين',
  );
  String get mailSyncReconnect => _text(
    'Reconnect the account to update its saved list or download messages.',
    'Verbinden Sie das Konto erneut, um die gespeicherte Liste zu aktualisieren oder E-Mails herunterzuladen.',
    'أعد اتصال الحساب لتحديث قائمته المحفوظة أو تنزيل الرسائل.',
  );
  String get mailSyncScope => _text(
    'Save the message list to browse senders, subjects and dates offline. Download messages to read their contents and attachments offline.',
    'Die gespeicherte Nachrichtenliste zeigt offline Absender, Betreff und Datum. Laden Sie E-Mails herunter, um auch Inhalte und Anhänge offline zu lesen.',
    'احفظ قائمة الرسائل لتصفح المرسلين والمواضيع والتواريخ دون اتصال. نزّل الرسائل لقراءة محتواها ومرفقاتها دون اتصال.',
  );

  String get mailDownloadPage => _text(
    'Download messages on this page',
    'E-Mails dieser Seite laden',
    'تنزيل رسائل هذه الصفحة',
  );
  String get mailDownloadMessage => _text(
    'Download this message',
    'Diese E-Mail herunterladen',
    'تنزيل هذه الرسالة',
  );
  String get mailDownloadScope => _text(
    'A download covers this page, including filtered-out entries, up to 100 messages and 64 MiB per run. It skips saved messages and leaves their read status alone.',
    'Ein Download umfasst diese Seite samt ausgefilterten Einträgen, bis zu 100 E-Mails und 64 MiB pro Durchlauf. Vorhandene Kopien und der Lesestatus bleiben erhalten.',
    'يشمل التنزيل هذه الصفحة بما فيها الرسائل المخفية بالفلاتر، حتى 100 رسالة و64 ميبيبايت في كل مرة. تُتخطى النسخ المحفوظة وتبقى حالة القراءة كما هي.',
  );
  String mailOfflineProgress(String done, String total) => _text(
    'Offline $done/$total',
    'Offline $done/$total',
    'دون اتصال $done/$total',
  );
  String get mailOfflineFindingOlder => _text(
    'Finding older mail',
    'Ältere E-Mails suchen',
    'البحث عن البريد الأقدم',
  );
  String get mailOfflineCaching => _text(
    'Saving mail offline',
    'E-Mails offline speichern',
    'حفظ البريد دون اتصال',
  );
  String mailOfflineSaved(int count) => _text(
    'Saved offline: $count',
    'Offline gespeichert: $count',
    'حُفظ دون اتصال: $count',
  );
  String mailOfflineRetry(String time) => _text(
    'Offline retry at $time',
    'Offline erneut um $time',
    'إعادة التنزيل في $time',
  );
  String get mailOfflinePaused => _text(
    'Offline download paused',
    'Offline-Download pausiert',
    'تنزيل البريد متوقف مؤقتًا',
  );
  String get mailDownloadBackground => _text(
    'You can close this dialog while messages download. An interrupted download resumes the next time this account connects.',
    'Sie können diesen Dialog während des Downloads schließen. Nach einer Unterbrechung wird der Download bei der nächsten Verbindung mit diesem Konto fortgesetzt.',
    'يمكنك إغلاق هذا الحوار أثناء تنزيل الرسائل. يُستأنف التنزيل المتوقف عند اتصال هذا الحساب مجددًا.',
  );
  String get mailDownloadOtherFolder => _text(
    'Download in another folder',
    'Download in einem anderen Ordner',
    'تنزيل في مجلد آخر',
  );
  String get mailDownloadResume =>
      _text('Resume download', 'Download fortsetzen', 'استئناف التنزيل');
  String get mailDownloadFinished => _text(
    'These messages are ready to read offline.',
    'Diese E-Mails sind offline lesbar.',
    'هذه الرسائل جاهزة للقراءة دون اتصال.',
  );
  String get mailDownloadPaused => _text(
    'Download limit reached for this run. Download again to save more.',
    'Downloadlimit für diesen Durchlauf erreicht. Laden Sie weitere E-Mails herunter.',
    'بلغ التنزيل حد هذه المرة. نزّل مجدداً لحفظ المزيد.',
  );
  String get mailDownloadCancelled => _text(
    'Download stopped. Saved messages are available offline.',
    'Download angehalten. Gespeicherte E-Mails sind offline verfügbar.',
    'توقف التنزيل. الرسائل المحفوظة متاحة دون اتصال.',
  );
  String get mailDownloadFailed => _text(
    'The download could not finish. Completed downloads remain saved. Check the connection and try again.',
    'Der Download konnte nicht abgeschlossen werden. Abgeschlossene Downloads bleiben gespeichert. Prüfen Sie die Verbindung und versuchen Sie es erneut.',
    'تعذر إكمال التنزيل. تبقى التنزيلات المكتملة محفوظة. تحقق من الاتصال وحاول مجددًا.',
  );
  String get mailDownloadAuthentication => _text(
    'Reconnect to this account before downloading again. Completed downloads remain saved.',
    'Verbinden Sie sich erneut mit diesem Konto, bevor Sie wieder herunterladen. Abgeschlossene Downloads bleiben gespeichert.',
    'أعد الاتصال بهذا الحساب قبل التنزيل مجددًا. تبقى التنزيلات المكتملة محفوظة.',
  );
  String get mailDownloadConflict => _text(
    'The account or message changed. Reopen Offline mail to try again.',
    'Das Konto oder die Nachricht wurde geändert. Öffnen Sie Offline-E-Mails erneut.',
    'تغيّر الحساب أو الرسالة. أعد فتح البريد المتاح دون اتصال للمحاولة مجدداً.',
  );
  String get mailDownloadQuota => _text(
    'A message or local storage limit stopped this download. Completed downloads remain saved. Free local cache space or download another message.',
    'Ein Nachrichten- oder Speicherlimit hat den Download angehalten. Abgeschlossene Downloads bleiben gespeichert. Geben Sie lokalen Cache-Speicher frei oder laden Sie eine andere Nachricht herunter.',
    'أوقف حد الرسالة أو التخزين المحلي هذا التنزيل. تبقى التنزيلات المكتملة محفوظة. حرر مساحة في الذاكرة المحلية أو نزّل رسالة أخرى.',
  );
  String get mailDownloadUnsupported => _text(
    'This account cannot download the requested message. Completed downloads remain saved.',
    'Dieses Konto kann die angeforderte Nachricht nicht herunterladen. Abgeschlossene Downloads bleiben gespeichert.',
    'لا يستطيع هذا الحساب تنزيل الرسالة المطلوبة. تبقى التنزيلات المكتملة محفوظة.',
  );

  String mailDownloadProgress(
    int downloaded,
    int cached,
    int remaining,
  ) => _text(
    'Downloaded $downloaded · Already saved $cached · Remaining $remaining',
    'Heruntergeladen $downloaded · Bereits gespeichert $cached · Verbleibend $remaining',
    'نُزّل $downloaded · محفوظ مسبقًا $cached · متبقٍ $remaining',
  );

  String get mailSyncForeground => _text(
    'Keep this window open while saving the message list. You can continue from the last saved step.',
    'Lassen Sie dieses Fenster beim Speichern der Nachrichtenliste geöffnet. Sie können beim letzten gespeicherten Schritt fortfahren.',
    'أبقِ هذه النافذة مفتوحة أثناء حفظ قائمة الرسائل. يمكنك المتابعة من آخر خطوة محفوظة.',
  );

  String get mailSyncOffline => _text(
    'Showing mail saved on this device',
    'Auf diesem Gerät gespeicherte E-Mails',
    'عرض البريد المحفوظ على هذا الجهاز',
  );

  String get mailSyncEmpty => _text(
    'No saved folders',
    'Keine gespeicherten Ordner',
    'لا توجد مجلدات محفوظة',
  );
  String get mailSyncNotStarted => _text(
    'No message list saved for this folder',
    'Für diesen Ordner ist keine Nachrichtenliste gespeichert',
    'لم تُحفظ قائمة رسائل لهذا المجلد',
  );
  String get mailSyncPartial => _text(
    'More list entries available',
    'Weitere Listeneinträge verfügbar',
    'تتوفر المزيد من عناصر القائمة',
  );
  String get mailSyncComplete => _text(
    'List saved at last check',
    'Liste bei der letzten Prüfung gespeichert',
    'حُفظت القائمة في آخر تحقق',
  );
  String get mailSyncPaused => _text(
    'List partly saved. Continue to save more entries.',
    'Liste teilweise gespeichert. Speichern Sie bei Bedarf weitere Einträge.',
    'حُفظ جزء من القائمة. تابع لحفظ المزيد من العناصر.',
  );
  String get mailSyncCancelled => _text(
    'List update stopped. Saved entries are kept.',
    'Listenaktualisierung angehalten. Gespeicherte Einträge bleiben erhalten.',
    'توقف تحديث القائمة. تبقى العناصر المحفوظة.',
  );
  String get mailSyncFinished => _text(
    'Message list updated.',
    'Nachrichtenliste aktualisiert.',
    'حُدّثت قائمة الرسائل.',
  );
  String get mailSyncFailed => _text(
    'Could not update the list. Check the connection and try again.',
    'Die Liste konnte nicht aktualisiert werden. Prüfen Sie die Verbindung und versuchen Sie es erneut.',
    'تعذر تحديث القائمة. تحقق من الاتصال وحاول مجدداً.',
  );
  String get mailSyncAuthentication => _text(
    'Reconnect this account to keep updating the saved list.',
    'Verbinden Sie dieses Konto erneut, um die gespeicherte Liste zu aktualisieren.',
    'أعد اتصال الحساب لمواصلة تحديث القائمة المحفوظة.',
  );
  String get mailSyncConflict => _text(
    'The account or folder changed. Reopen Offline mail to try again.',
    'Das Konto oder der Ordner wurde geändert. Öffnen Sie Offline-E-Mails erneut.',
    'تغيّر الحساب أو المجلد. أعد فتح البريد المتاح دون اتصال للمحاولة مجدداً.',
  );
  String get mailSyncQuota => _text(
    'A storage or server limit stopped the update. Saved entries are kept.',
    'Ein Speicher- oder Serverlimit hat die Aktualisierung angehalten. Gespeicherte Einträge bleiben erhalten.',
    'أوقف حد التخزين أو الخادم التحديث. تبقى العناصر المحفوظة.',
  );
  String get mailSyncUnsupported => _text(
    'This account cannot save message lists for folders.',
    'Dieses Konto kann keine Nachrichtenlisten für Ordner speichern.',
    'لا يستطيع هذا الحساب حفظ قوائم رسائل المجلدات.',
  );
  String get mailSyncReadFailed => _text(
    'Could not open saved mail. Reopen this window to try again.',
    'Gespeicherte E-Mails konnten nicht geöffnet werden. Öffnen Sie dieses Fenster erneut.',
    'تعذر فتح البريد المحفوظ. أعد فتح هذه النافذة للمحاولة مجدداً.',
  );
  String get mailSyncCloseFailed => _text(
    'Could not finish closing this view. Try Close again before leaving this account.',
    'Diese Ansicht konnte nicht vollständig geschlossen werden. Versuchen Sie erneut zu schließen, bevor Sie dieses Konto verlassen.',
    'تعذر إكمال إغلاق هذا العرض. حاول الإغلاق مجددًا قبل مغادرة هذا الحساب.',
  );
  String get mailSyncChooseMessage => _text(
    'Choose a saved message to read it offline.',
    'Wählen Sie eine gespeicherte Nachricht zum Offline-Lesen.',
    'اختر رسالة محفوظة لقراءتها دون اتصال.',
  );
  String get mailSyncMissingBody => _text(
    'The message contents and attachments are not saved on this device.',
    'Inhalt und Anhänge dieser E-Mail sind auf diesem Gerät nicht gespeichert.',
    'محتوى الرسالة ومرفقاتها غير محفوظة على هذا الجهاز.',
  );

  String mailSyncSaved(DateTime updatedAt, int count) {
    final stamp = updatedAt.toUtc().toIso8601String().substring(0, 19);
    final display = '${stamp.replaceFirst('T', ' ')} UTC';
    return _text(
      'List entries saved $count · Last saved $display',
      'Listeneinträge gespeichert $count · Zuletzt gespeichert $display',
      'عناصر القائمة المحفوظة $count · آخر حفظ $display',
    );
  }

  String mailSyncOfflineCoverage(int readable, int headers) => _text(
    '$readable/$headers readable offline',
    '$readable/$headers offline lesbar',
    '$readable/$headers متاحة للقراءة دون اتصال',
  );

  String mailSyncProgress(int pages, int processed) => _text(
    'List entries processed $processed · Batches saved $pages',
    'Listeneinträge verarbeitet $processed · Abschnitte gespeichert $pages',
    'عناصر القائمة المعالجة $processed · الدفعات المحفوظة $pages',
  );

  String mailSyncPage(int first, int last, int count) => _text(
    '$first–$last of $count',
    '$first–$last von $count',
    '$first–$last من $count',
  );
}
