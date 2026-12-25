import 'package:crisp_diacritics/crisp_diacritics.dart';
import 'package:flutter/material.dart';

import 'studio_script_keyboard.dart';
import 'studio_strings.dart';

/// Names of what the script keyboard offers.
final class StudioScriptStrings {
  const StudioScriptStrings(this.language);
  final StudioLanguage language;

  String _t(String en, String de, String ar) => switch (language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  String layout(String id) => switch (id) {
    StudioScriptKeyboard.arabicInLatinLetters => _t(
      'Arabic in Latin letters',
      'Arabisch in lateinischen Buchstaben',
      'العربية بحروف لاتينية',
    ),
    'arabic' => _t('Arabic', 'Arabisch', 'العربية'),
    'persian' => _t('Persian', 'Persisch', 'الفارسية'),
    'urdu' => _t('Urdu', 'Urdu', 'الأردية'),
    'ottoman' => _t(
      'Ottoman Turkish',
      'Osmanisches Türkisch',
      'التركية العثمانية',
    ),
    'hebrew' => _t('Hebrew', 'Hebräisch', 'العبرية'),
    'hebrew-phonetic' => _t(
      'Hebrew, by sound',
      'Hebräisch, nach Klang',
      'العبرية حسب الصوت',
    ),
    'hebrew-biblical' => _t(
      'Biblical Hebrew (Tiro)',
      'Biblisches Hebräisch (Tiro)',
      'العبرية التوراتية (Tiro)',
    ),
    'hebrew-biblical-sil' => _t(
      'Biblical Hebrew, by sound (SIL)',
      'Biblisches Hebräisch, nach Klang (SIL)',
      'العبرية التوراتية حسب الصوت (SIL)',
    ),
    'greek-polytonic' => _t(
      'Ancient Greek',
      'Altgriechisch',
      'اليونانية القديمة',
    ),
    'greek-beta' => _t(
      'Ancient Greek, Beta Code',
      'Altgriechisch, Beta Code',
      'اليونانية القديمة، Beta Code',
    ),
    'syriac' => _t('Syriac', 'Syrisch', 'السريانية'),
    'syriac-phonetic' => _t(
      'Syriac, by sound',
      'Syrisch, nach Klang',
      'السريانية حسب الصوت',
    ),
    'coptic' => _t('Coptic', 'Koptisch', 'القبطية'),
    _ => KeyboardLayout.byId(id)?.name ?? id,
  };

  String get keyboard => _t('Keyboard', 'Tastatur', 'لوحة المفاتيح');
  String get chooseLayout =>
      _t('Choose a keyboard', 'Tastatur wählen', 'اختيار لوحة المفاتيح');
  String get myKeyboard =>
      _t('Use on my keyboard', 'Auf meiner Tastatur', 'على لوحة مفاتيحي');
  String get close =>
      _t('Close keyboard', 'Tastatur schließen', 'إغلاق لوحة المفاتيح');
  String get letters => _t('Keys', 'Tasten', 'المفاتيح');
  String get space => _t('Space', 'Leertaste', 'مسافة');
  String get backspace => _t('Delete', 'Löschen', 'حذف');
  String get typeLatin => _t(
    'Type Arabic as it sounds, such as mar7aba or marhaba. A space writes it in '
        'Arabic, Escape takes that back.',
    'Schreiben Sie Arabisch, wie es klingt, etwa mar7aba oder marhaba. Die '
        'Leertaste setzt es in Arabisch, Escape nimmt das zurück.',
    'اكتب العربية كما تُنطق، مثل mar7aba أو marhaba. تحوّلها المسافة إلى '
        'العربية، ويلغي مفتاح Escape ذلك.',
  );
  String get turnOnLatin => _t(
    'Turn on “Use on my keyboard” to type Arabic in Latin letters.',
    'Schalten Sie „Auf meiner Tastatur“ ein, um Arabisch in lateinischen '
        'Buchstaben zu schreiben.',
    'فعّل «على لوحة مفاتيحي» لكتابة العربية بحروف لاتينية.',
  );

  String palette(PaletteTitle title) => switch (title) {
    PaletteTitle.letters => _t('Letters', 'Buchstaben', 'حروف'),
    PaletteTitle.vowels => _t('Vowels', 'Vokale', 'الحركات'),
    PaletteTitle.accents => _t('Accents', 'Akzente', 'النبرات'),
    PaletteTitle.breathings => _t('Breathings', 'Hauchzeichen', 'علامات النفس'),
    PaletteTitle.otherMarks => _t(
      'Other marks',
      'Andere Zeichen',
      'علامات أخرى',
    ),
    PaletteTitle.punctuation => _t('Punctuation', 'Satzzeichen', 'الترقيم'),
    PaletteTitle.numerals => _t('Numerals', 'Zahlzeichen', 'الأرقام'),
    PaletteTitle.recitation => _t('Recitation', 'Rezitation', 'التلاوة'),
    PaletteTitle.joiners => _t('Joining', 'Verbindung', 'الوصل'),
    PaletteTitle.ligatures => _t('Ligatures', 'Ligaturen', 'التراكيب'),
    PaletteTitle.transliteration => _t(
      'Transliteration',
      'Umschrift',
      'النقحرة',
    ),
  };
}

/// The keyboard below the document: the keys of a layout with what they write,
/// marks and signs to choose, and the switch that puts the layout on the
/// computer's own keys.
///
/// Nothing here takes the focus from where the text goes.
class StudioScriptKeyboardPane extends StatefulWidget {
  const StudioScriptKeyboardPane({
    super.key,
    required this.keyboard,
    required this.language,
    required this.accent,
    required this.onClose,
  });

  final StudioScriptKeyboard keyboard;
  final StudioLanguage language;
  final Color accent;
  final VoidCallback onClose;

  @override
  State<StudioScriptKeyboardPane> createState() =>
      _StudioScriptKeyboardPaneState();
}

class _StudioScriptKeyboardPaneState extends State<StudioScriptKeyboardPane> {
  bool _shift = false, _altGr = false;
  PaletteTitle? _palette;
  FocusNode? _focusBeforeMenu;

  StudioScriptKeyboard get _keyboard => widget.keyboard;
  StudioScriptStrings get _strings => StudioScriptStrings(widget.language);

  static const _fonts = <String>[
    'Noto Naskh Arabic',
    'Noto Serif Hebrew',
    'Noto Sans Syriac',
    'Noto Sans Coptic',
    'Liberation Serif',
  ];

  void _choose(String id) {
    _keyboard.layoutId = id;
    setState(() {
      _shift = _altGr = false;
      _palette = null;
    });
  }

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: ExcludeFocus(
      child: ListenableBuilder(
        listenable: _keyboard,
        builder: (context, _) {
          final colors = Theme.of(context).colorScheme;
          return Material(
            key: const ValueKey('studio-script-keyboard'),
            color: colors.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _bar(colors),
                  // The document keeps at least half of a low window.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                    ),
                    child: SingleChildScrollView(
                      child: _keyboard.usesLatinLetters
                          ? _latin(colors)
                          : switch (_group) {
                              final group? => _signs(group, colors),
                              null => _keys(colors),
                            },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  List<PaletteGroup> get _groups => _keyboard.usesLatinLetters
      ? const []
      : paletteFor(_keyboard.layout.language);

  PaletteGroup? get _group =>
      _groups.where((group) => group.title == _palette).firstOrNull;

  Widget _bar(ColorScheme colors) => Row(
    children: [
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _layoutMenu(),
              const SizedBox(width: 8),
              FilterChip(
                key: const ValueKey('studio-script-keyboard-hardware'),
                label: Text(_strings.myKeyboard),
                selected: _keyboard.usesHardwareKeys,
                onSelected: (value) => _keyboard.usesHardwareKeys = value,
              ),
              if (_groups.isNotEmpty) ...[
                const SizedBox(width: 12),
                _tab(null, _strings.letters),
                for (final group in _groups)
                  _tab(group.title, _strings.palette(group.title)),
              ],
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: _strings.close,
        onPressed: widget.onClose,
        icon: const Icon(Icons.close, size: 18),
      ),
    ],
  );

  Widget _layoutMenu() => MenuAnchor(
    // The menu takes the focus to be used with the arrow keys.
    onOpen: () => _focusBeforeMenu = FocusManager.instance.primaryFocus,
    onClose: () => _focusBeforeMenu?.requestFocus(),
    menuChildren: [
      for (final id in StudioScriptKeyboard.layoutIds)
        MenuItemButton(
          key: ValueKey('studio-script-layout-$id'),
          trailingIcon: id == _keyboard.layoutId
              ? const Icon(Icons.check, size: 18)
              : null,
          onPressed: () => _choose(id),
          child: Text(_strings.layout(id)),
        ),
    ],
    builder: (context, menu, _) => Tooltip(
      message: _strings.chooseLayout,
      child: TextButton.icon(
        key: const ValueKey('studio-script-keyboard-layout'),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: const Icon(Icons.keyboard_outlined, size: 18),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_strings.layout(_keyboard.layoutId)),
            const Icon(Icons.arrow_drop_up, size: 18),
          ],
        ),
      ),
    ),
  );

  Widget _tab(PaletteTitle? title, String label) => TextButton(
    key: ValueKey('studio-script-palette-${title?.name ?? 'keys'}'),
    onPressed: () => setState(() => _palette = title),
    style: TextButton.styleFrom(
      foregroundColor: title == _palette ? widget.accent : null,
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontWeight: title == _palette ? FontWeight.w700 : null,
      ),
    ),
    child: Text(label),
  );

  /// Marks and signs without a form of their own are shown by name or on a
  /// circle that stands for the letter.
  static String shown(String written) {
    if (written.runes.length != 1) return written;
    final rune = written.runes.first;
    return switch (rune) {
      0x20 => '',
      0xA0 => 'NBSP',
      0x34F => 'CGJ',
      0x200B => 'ZWSP',
      0x200C => 'ZWNJ',
      0x200D => 'ZWJ',
      0x200E => 'LRM',
      0x200F => 'RLM',
      0x61C => 'ALM',
      0x202F => 'NNBSP',
      0x2060 => 'WJ',
      >= 0x202A && <= 0x202E || >= 0x2066 && <= 0x2069 => const {
        0x202A: 'LRE',
        0x202B: 'RLE',
        0x202C: 'PDF',
        0x202D: 'LRO',
        0x202E: 'RLO',
        0x2066: 'LRI',
        0x2067: 'RLI',
        0x2068: 'FSI',
        0x2069: 'PDI',
      }[rune]!,
      _ => isMark(rune) ? '\u25CC$written' : written,
    };
  }

  Widget _glyph(String written, {double size = 20}) {
    final text = shown(written);
    final name = text.length > 2 && RegExp(r'^[A-Z]+$').hasMatch(text);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        textDirection: _keyboard.layout.isRightToLeft
            ? TextDirection.rtl
            : TextDirection.ltr,
        style: name
            ? const TextStyle(fontSize: 10)
            : TextStyle(
                fontFamily: 'Liberation Serif',
                fontFamilyFallback: _fonts,
                fontSize: size,
                height: 1.3,
              ),
      ),
    );
  }

  Widget _key({
    Key? key,
    required Widget child,
    required VoidCallback? onTap,
    required ColorScheme colors,
    int flex = 2,
    bool pressed = false,
    String? legend,
    String? label,
  }) => Expanded(
    flex: flex,
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          key: key,
          color: pressed ? colors.primaryContainer : colors.surface,
          borderRadius: BorderRadius.circular(5),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(5),
            onTap: onTap,
            child: SizedBox(
              height: 36,
              child: Stack(
                children: [
                  if (legend != null)
                    PositionedDirectional(
                      start: 4,
                      top: 1,
                      child: ExcludeSemantics(
                        child: Text(
                          legend,
                          style: TextStyle(
                            fontSize: 9,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Center(child: child),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// What the usual US keyboard shows on the key.
  static String _legendOf(String code) => switch (code) {
    'Backquote' => '`',
    'Minus' => '-',
    'Equal' => '=',
    'BracketLeft' => '[',
    'BracketRight' => ']',
    'Backslash' => r'\',
    'Semicolon' => ';',
    'Quote' => "'",
    'Comma' => ',',
    'Period' => '.',
    'Slash' => '/',
    'IntlBackslash' => '<',
    _ => code.substring(code.length - 1),
  };

  void _press(String code) {
    _keyboard.press(code, shift: _shift, altGr: _altGr);
    if (_shift || _altGr) setState(() => _shift = _altGr = false);
  }

  Widget _keys(ColorScheme colors) {
    final layout = _keyboard.layout;
    Widget key(String code) {
      final written = layout.character(code, shift: _shift, altGr: _altGr);
      return _key(
        key: ValueKey('studio-script-key-$code'),
        colors: colors,
        legend: _legendOf(code),
        // A mark that waits for its letter
        pressed:
            _keyboard.waiting.isNotEmpty &&
            layout.isDeadKey(code, shift: _shift, altGr: _altGr) &&
            _keyboard.waiting.contains(written!),
        onTap: written == null || written.isEmpty ? null : () => _press(code),
        child: _glyph(written ?? ''),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (final (index, row) in keyboardRows.indexed)
                Row(
                  children: [
                    if (index == 1 || index == 2) Spacer(flex: index),
                    if (index == 3)
                      _key(
                        key: const ValueKey('studio-script-key-shift'),
                        colors: colors,
                        flex: 3,
                        pressed: _shift,
                        label: 'Shift',
                        onTap: () => setState(() => _shift = !_shift),
                        child: const Icon(Icons.arrow_upward, size: 17),
                      ),
                    if (index == 4) ...[
                      if (layout.hasAltGr)
                        _key(
                          key: const ValueKey('studio-script-key-altgr'),
                          colors: colors,
                          flex: 3,
                          pressed: _altGr,
                          onTap: () => setState(() => _altGr = !_altGr),
                          child: const Text(
                            'AltGr',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      _key(
                        key: const ValueKey('studio-script-key-Space'),
                        colors: colors,
                        flex: 16,
                        onTap: () => _press('Space'),
                        child:
                            (layout.character(
                                      'Space',
                                      shift: _shift,
                                      altGr: _altGr,
                                    ) ??
                                    '')
                                .trim()
                                .isEmpty
                            ? Text(
                                _strings.space,
                                style: const TextStyle(fontSize: 12),
                              )
                            : _glyph(
                                layout.character(
                                  'Space',
                                  shift: _shift,
                                  altGr: _altGr,
                                )!,
                              ),
                      ),
                    ] else
                      for (final code in row) key(code),
                    if (index == 0)
                      _key(
                        key: const ValueKey('studio-script-key-backspace'),
                        colors: colors,
                        flex: 3,
                        label: _strings.backspace,
                        onTap: _keyboard.backspace,
                        child: const Icon(Icons.backspace_outlined, size: 17),
                      ),
                    if (index == 2) const Spacer(flex: 3),
                    if (index == 3) const Spacer(),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _signs(PaletteGroup group, ColorScheme colors) => Wrap(
    spacing: 4,
    runSpacing: 4,
    children: [
      for (final character in group.characters)
        Tooltip(
          message: character.name,
          child: Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(5),
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(5),
              onTap: () => _keyboard.insert(character.text),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(child: _glyph(character.text, size: 24)),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _latin(ColorScheme colors) {
    final word = _keyboard.word;
    if (word == null) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          _keyboard.usesHardwareKeys
              ? _strings.typeLatin
              : _strings.turnOnLatin,
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      );
    }
    final now = word.written ?? word.latin;
    return Wrap(
      key: const ValueKey('studio-script-spellings'),
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final spelling in [...word.spellings, word.latin])
          ChoiceChip(
            label: Text(
              spelling,
              style: const TextStyle(
                fontFamilyFallback: ['Noto Naskh Arabic'],
                fontSize: 16,
              ),
            ),
            showCheckmark: false,
            selected: spelling == now,
            onSelected: (_) => _keyboard.choose(spelling),
          ),
      ],
    );
  }
}
