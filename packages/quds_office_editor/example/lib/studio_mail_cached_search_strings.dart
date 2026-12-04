import 'studio_strings.dart';

extension StudioMailCachedSearchStrings on StudioStrings {
  String _text(String en, String de, String ar) => switch (language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  String get mailCachedSearch => _text(
    'Search saved mail',
    'Gespeicherte E-Mails suchen',
    'البحث في البريد المحفوظ',
  );
  String get mailIndexedSearch => _text(
    'Search indexed mail',
    'Indizierte E-Mails suchen',
    'البحث في البريد المفهرس',
  );
  String get mailIndexedAllFolders => _text(
    'All saved folders',
    'Alle gespeicherten Ordner',
    'كل المجلدات المحفوظة',
  );
  String get mailIndexedCurrentFolder =>
      _text('Current folder', 'Aktueller Ordner', 'المجلد الحالي');
  String get mailIndexedChooseResult => _text(
    'Select a result to read it.',
    'Wählen Sie einen Treffer zum Lesen aus.',
    'اختر نتيجة لقراءتها.',
  );
  String get mailIndexedSearchChanged => _text(
    'Saved mail changed. Search again to refresh the results.',
    'Gespeicherte E-Mails wurden geändert. Suchen Sie erneut, um die Treffer zu aktualisieren.',
    'تغيّر البريد المحفوظ. ابحث مجددًا لتحديث النتائج.',
  );
  String get mailIndexedSearchHelp => _text(
    'Matches all entered words in indexed headers and saved plain-text message bodies.',
    'Sucht alle eingegebenen Wörter in indizierten Kopfzeilen und gespeicherten Klartext-Nachrichten.',
    'يطابق كل الكلمات المدخلة في رؤوس الرسائل المفهرسة ومتون الرسائل النصية المحفوظة.',
  );
  String mailIndexedCoverage(
    int matches,
    int indexed,
    int saved,
    int bodies,
  ) => _text(
    '$matches matches · $indexed/$saved saved messages indexed · $bodies saved bodies',
    '$matches Treffer · $indexed/$saved gespeicherte E-Mails indiziert · $bodies gespeicherte Nachrichtentexte',
    '$matches نتيجة · $indexed/$saved رسالة محفوظة مفهرسة · $bodies متن رسالة محفوظ',
  );

  String get mailCachedSearchScope => _text(
    'Accounts to search',
    'Zu durchsuchende Konten',
    'الحسابات المراد البحث فيها',
  );
  String get mailCachedSearchAll => _text(
    'All listed accounts',
    'Alle aufgeführten Konten',
    'كل الحسابات المدرجة',
  );
  String get mailCachedSearchQuery =>
      _text('Search query', 'Suchabfrage', 'عبارة البحث');
  String get mailCachedSearchStart => _text('Search', 'Suchen', 'بحث');
  String get mailCachedSearchMore =>
      _text('Search more', 'Weitersuchen', 'متابعة البحث');
  String get mailCachedSearchRefresh =>
      _text('Refresh results', 'Ergebnisse aktualisieren', 'تحديث النتائج');
  String get mailCachedSearchAutoRefresh => _text(
    'Refresh every 30 seconds',
    'Alle 30 Sekunden aktualisieren',
    'تحديث كل 30 ثانية',
  );
  String get mailCachedSearchRefreshAbout => _text(
    'Updates saved headers while this search is open and the app is active. No mail is downloaded.',
    'Aktualisiert gespeicherte Nachrichtenköpfe, solange diese Suche geöffnet und die App aktiv ist. Es werden keine E-Mails heruntergeladen.',
    'يحدّث الرؤوس المحفوظة أثناء فتح هذا البحث ونشاط التطبيق. لا يتم تنزيل أي بريد.',
  );
  String get mailCachedSearchRefreshShortAbout => _text(
    'Saved mail · app active',
    'Gespeicherte E-Mails · App aktiv',
    'البريد المحفوظ · التطبيق نشط',
  );
  String get mailCachedSearchRefreshIncompleteShort => _text(
    'Finish searching to enable updates.',
    'Suche abschließen, um Updates zu aktivieren.',
    'أكمل البحث لتفعيل التحديثات.',
  );
  String get mailCachedSearchRefreshIncomplete => _text(
    'Complete the search before enabling automatic updates. Refresh results checks the selected saved mail again.',
    'Schließen Sie die Suche ab, bevor Sie automatische Aktualisierungen aktivieren. „Ergebnisse aktualisieren“ prüft die ausgewählten gespeicherten E-Mails erneut.',
    'أكمل البحث قبل تفعيل التحديث التلقائي. يفحص «تحديث النتائج» البريد المحفوظ المحدد مجددًا.',
  );
  String get mailCachedSearchRefreshSuspended => _text(
    'Updates are paused while the app is inactive.',
    'Aktualisierungen sind pausiert, während die App inaktiv ist.',
    'التحديثات متوقفة مؤقتًا أثناء عدم نشاط التطبيق.',
  );
  String get mailCachedSearchRefreshed => _text(
    'Results refreshed from saved mail.',
    'Ergebnisse aus gespeicherten E-Mails aktualisiert.',
    'تم تحديث النتائج من البريد المحفوظ.',
  );
  String get mailCachedSearchRefreshPartial => _text(
    'Some accounts could not be checked. Automatic updates are off; review coverage and refresh to retry.',
    'Einige Konten konnten nicht geprüft werden. Automatische Aktualisierungen sind ausgeschaltet; prüfen Sie den Suchumfang und versuchen Sie die Aktualisierung erneut.',
    'تعذر فحص بعض الحسابات. التحديث التلقائي متوقف؛ راجع نطاق البحث وحدّث للمحاولة مجددًا.',
  );
  String get mailCachedSearchRefreshLimited => _text(
    'The refresh reached its local search limit. Automatic updates are off. Search more or narrow the query to finish.',
    'Die Aktualisierung hat ihre lokale Suchgrenze erreicht. Automatische Aktualisierungen sind ausgeschaltet. Setzen Sie die Suche fort oder grenzen Sie die Abfrage ein.',
    'بلغ التحديث حد البحث المحلي. التحديث التلقائي متوقف. تابع البحث أو حدّد العبارة بدقة أكبر لإكماله.',
  );
  String get mailCachedSearchSelectionRemoved => _text(
    'The opened message is no longer in these results. Choose another message to continue reading.',
    'Die geöffnete Nachricht ist nicht mehr in diesen Ergebnissen enthalten. Wählen Sie eine andere Nachricht zum Weiterlesen.',
    'لم تعد الرسالة المفتوحة ضمن هذه النتائج. اختر رسالة أخرى لمتابعة القراءة.',
  );
  String get mailCachedSearchStop =>
      _text('Cancel search', 'Suche abbrechen', 'إلغاء البحث');
  String get mailCachedSearchHelp => _text(
    'Search help and coverage',
    'Suchhilfe und Umfang',
    'مساعدة البحث ونطاقه',
  );
  String get mailCachedSearchAbout => _text(
    'Search message headers saved on this device across accounts and folders. Use body: to search retained plain-text bodies. Use filename: for attachment names and attachment: for names and supported text. Only downloaded messages are covered.',
    'Durchsuchen Sie auf diesem Gerät gespeicherte Nachrichtenköpfe über Konten und Ordner hinweg. Mit body: durchsuchen Sie gespeicherte Nur-Text-Inhalte. Mit filename: suchen Sie nach Dateinamen und mit attachment: nach Namen und unterstützten Textinhalten. Die Suche erfasst heruntergeladene Nachrichten.',
    'ابحث في رؤوس الرسائل المحفوظة على هذا الجهاز عبر الحسابات والمجلدات. استخدم body: للبحث في نصوص الرسائل النصية المحفوظة. استخدم filename: لأسماء المرفقات وattachment: للأسماء والنصوص المدعومة. يشمل البحث الرسائل التي تم تنزيلها فقط.',
  );
  String get mailCachedSearchGrammar => _text(
    'Use spaces or AND to require both terms, OR for alternatives, and NOT or - to exclude a term. Parentheses group conditions. Search from:, to:, cc:, recipient:, participant:, subject:, body:, filename:, attachment:, tag:, is:read, is:unread, is:flagged, is:unflagged, or before:, after:, on: with YYYY-MM-DD dates. recipient: searches To/Cc; participant: searches From/To/Cc. Both match names and addresses and exclude Bcc. body: searches saved message text; filename: searches attachment names; attachment: also searches supported text inside attachments. Quote phrases. Missing dates and flags remain unknown when negated. Limits: 1,024 characters, 32 terms, 32 operators and 8 nested groups.',
    'Leerzeichen oder AND verlangen beide Begriffe, OR erlaubt Alternativen, NOT oder - schließt einen Begriff aus. Klammern gruppieren Bedingungen. Felder: from:, to:, cc:, recipient:, participant:, subject:, body:, filename:, attachment:, tag:, is:read, is:unread, is:flagged, is:unflagged sowie before:, after:, on: mit Datum im Format YYYY-MM-DD. recipient: durchsucht An/Cc; participant: durchsucht Absender/An/Cc. Beide berücksichtigen Namen und Adressen; Bcc bleibt ausgeschlossen. body: durchsucht gespeicherten Nachrichtentext; filename: sucht in Dateinamen; attachment: berücksichtigt auch unterstützte Textinhalte. Wortgruppen in Anführungszeichen setzen. Fehlende Datums- und Statuswerte bleiben auch bei Verneinung unbekannt. Grenzen: 1.024 Zeichen, 32 Begriffe, 32 Operatoren und 8 Klammerebenen.',
    'تتطلب المسافات أو \u2066AND\u2069 تحقق المصطلحين؛ استخدم \u2066OR\u2069 للبدائل و\u2066NOT\u2069 أو \u2066-\u2069 للاستبعاد. تجمع الأقواس الشروط. الحقول: \u2066from:\u2069 و\u2066to:\u2069 و\u2066cc:\u2069 و\u2066recipient:\u2069 و\u2066participant:\u2069 و\u2066subject:\u2069 و\u2066body:\u2069 و\u2066tag:\u2069 و\u2066is:read\u2069 و\u2066is:unread\u2069 و\u2066is:flagged\u2069 و\u2066is:unflagged\u2069، أو \u2066before:\u2069 و\u2066after:\u2069 و\u2066on:\u2069 مع تاريخ بصيغة \u2066YYYY-MM-DD\u2069. يبحث \u2066recipient:\u2069 في المستلم وCc، ويبحث \u2066participant:\u2069 في المرسل والمستلم وCc. يشمل كلاهما الأسماء والعناوين ويستثني Bcc. يبحث \u2066body:\u2069 في نصوص الرسائل النصية المحفوظة فقط. ضع العبارات بين علامتي اقتباس. تظل التواريخ والحالات المفقودة مجهولة عند النفي. الحدود: 1024 حرفًا و32 مصطلحًا و32 عاملًا و8 مستويات من الأقواس.',
  );
  String get mailCachedSearchReady => _text(
    'Choose the accounts and start a search. An empty query lists saved headers.',
    'Wählen Sie die Konten und starten Sie die Suche. Eine leere Abfrage zeigt gespeicherte Nachrichtenköpfe.',
    'اختر الحسابات وابدأ البحث. تعرض العبارة الفارغة رؤوس الرسائل المحفوظة.',
  );
  String get mailCachedSearchNoAccounts => _text(
    'No saved accounts are available in this scope.',
    'In diesem Bereich sind keine gespeicherten Konten verfügbar.',
    'لا توجد حسابات محفوظة في هذا النطاق.',
  );
  String get mailCachedSearchInvalid => _text(
    'Check the search fields, dates, quotes and Boolean operators. Open search help for examples and limits.',
    'Prüfen Sie Suchfelder, Datumsangaben, Anführungszeichen und logische Operatoren. Die Suchhilfe enthält Beispiele und Grenzen.',
    'تحقق من حقول البحث والتواريخ والاقتباسات والعوامل المنطقية. تتضمن مساعدة البحث أمثلة وحدودًا.',
  );
  String get mailCachedSearchFailed => _text(
    'Saved mail could not be read. Start a new search to try again.',
    'Gespeicherte E-Mails konnten nicht gelesen werden. Starten Sie die Suche erneut.',
    'تعذرت قراءة البريد المحفوظ. ابدأ بحثًا جديدًا للمحاولة مجددًا.',
  );
  String get mailCachedSearchAccountsFailed => _text(
    'Saved accounts could not be read. Close and reopen search to try again.',
    'Gespeicherte Konten konnten nicht gelesen werden. Schließen und öffnen Sie die Suche erneut.',
    'تعذرت قراءة الحسابات المحفوظة. أغلق البحث وافتحه للمحاولة مجددًا.',
  );
  String get mailCachedSearchCloseFailed => _text(
    'Local storage could not be closed. Try Close again before opening another mailbox.',
    'Der lokale Speicher konnte nicht geschlossen werden. Versuchen Sie erneut „Schließen“, bevor Sie ein anderes Postfach öffnen.',
    'تعذر إغلاق التخزين المحلي. حاول الإغلاق مجددًا قبل فتح صندوق بريد آخر.',
  );
  String get mailCachedSearchExpired => _text(
    'The account context changed. Close and reopen saved mail search.',
    'Der Kontokontext hat sich geändert. Schließen und öffnen Sie die Suche erneut.',
    'تغير سياق الحساب. أغلق البحث في البريد المحفوظ وافتحه مجددًا.',
  );
  String get mailCachedSearchEmptyMore => _text(
    'No matches in the saved headers checked so far. Search more to continue.',
    'Bisher keine Treffer in den geprüften gespeicherten Nachrichtenköpfen. Setzen Sie die Suche fort.',
    'لا توجد نتائج في الرؤوس المحفوظة التي فُحصت حتى الآن. تابع البحث للمزيد.',
  );
  String get mailCachedSearchEmpty => _text(
    'No matches in the accounts that could be checked. Review coverage below.',
    'Keine Treffer in den Konten, die geprüft werden konnten. Beachten Sie den Suchumfang unten.',
    'لا توجد نتائج في الحسابات التي أمكن فحصها. راجع نطاق البحث أدناه.',
  );
  String get mailCachedSearchLimit => _text(
    'Showing 1,000 matches. The selected scope has not been fully checked; refine your query to continue.',
    '1.000 Treffer angezeigt. Der gewählte Bereich wurde noch nicht vollständig geprüft; grenzen Sie die Suche ein.',
    'تُعرض 1000 نتيجة. لم يُفحص النطاق المحدد بالكامل؛ حدّد عبارة البحث بدقة أكبر للمتابعة.',
  );
  String get mailCachedSearchCoverage =>
      _text('Search coverage', 'Suchumfang', 'نطاق البحث');
  String get mailCachedSearchAccountFailed => _text(
    'This account could not be checked completely.',
    'Dieses Konto konnte nicht vollständig geprüft werden.',
    'تعذر فحص هذا الحساب بالكامل.',
  );
  String get mailCachedSearchLocalFinished => _text(
    'Saved headers checked. Mail not saved on this device may be missing.',
    'Gespeicherte Nachrichtenköpfe geprüft. Nicht auf diesem Gerät gespeicherte E-Mails können fehlen.',
    'فُحصت الرؤوس المحفوظة. قد لا يظهر البريد غير المحفوظ على هذا الجهاز.',
  );
  String get mailCachedSearchPartialFolders => _text(
    'Some saved folders had more mail available when last updated.',
    'Einige gespeicherte Ordner enthielten beim letzten Aktualisieren weitere E-Mails.',
    'كانت بعض المجلدات المحفوظة تحتوي على بريد إضافي عند آخر تحديث.',
  );
  String get mailCachedSearchUnknownCoverage => _text(
    'Folder update checkpoints are unavailable; server coverage is unknown.',
    'Aktualisierungsstände der Ordner fehlen; der Serverumfang ist unbekannt.',
    'لا تتوفر نقاط تحديث المجلدات؛ نطاق البريد على الخادم غير معروف.',
  );
  String get mailCachedSearchSavedBody => _text(
    'Message saved offline',
    'Nachricht offline gespeichert',
    'الرسالة محفوظة دون اتصال',
  );
  String get mailCachedSearchHeaderOnly =>
      _text('Header only', 'Nur Nachrichtenkopf', 'رأس الرسالة فقط');
  String get mailCachedSearchMissingBody => _text(
    'This message body is not saved on this device. Connect to the account to download it.',
    'Der Nachrichtentext ist nicht auf diesem Gerät gespeichert. Verbinden Sie das Konto, um ihn herunterzuladen.',
    'نص هذه الرسالة غير محفوظ على هذا الجهاز. اتصل بالحساب لتنزيله.',
  );
  String get mailCachedSearchBack => _text(
    'Back to search results',
    'Zurück zu den Suchergebnissen',
    'العودة إلى نتائج البحث',
  );
  String get mailCachedSearchLoading => _text(
    'Reading saved mail…',
    'Gespeicherte E-Mails werden gelesen…',
    'جارٍ قراءة البريد المحفوظ…',
  );
  String mailCachedSearchMatches(int count) => _text(
    'Matches shown: $count',
    'Angezeigte Treffer: $count',
    'النتائج المعروضة: $count',
  );
  String mailCachedSearchProgress(int checked, int total) => _text(
    'Saved headers checked: $checked / $total',
    'Geprüfte gespeicherte Nachrichtenköpfe: $checked / $total',
    'الرؤوس المحفوظة التي فُحصت: $checked / $total',
  );
  String mailCachedSearchFolders(int browsed, int synced) => _text(
    'Browsed folders: $browsed · Synchronized folders: $synced',
    'Besuchte Ordner: $browsed · Synchronisierte Ordner: $synced',
    'المجلدات المتصفحة: $browsed · المجلدات المتزامنة: $synced',
  );
  String mailCachedSearchSavedBetween(String oldest, String newest) => _text(
    'Folder observations saved between $oldest and $newest.',
    'Ordnerstände zwischen $oldest und $newest gespeichert.',
    'حُفظت حالات المجلدات بين $oldest و$newest.',
  );
  String mailCachedSearchOtherFolders(int count) => _text(
    'Other folders: $count',
    'Weitere Ordner: $count',
    'مجلدات أخرى: $count',
  );
}
