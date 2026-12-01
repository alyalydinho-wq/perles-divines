enum DevotionalKind { dua, ziyarat, quran, namaz, aamal }

/// Douas réécrites encore liées par les pages d’Aamal mensuel.
const _updatedAamalDuaIds = {
  'aa86b04c-fb45-5c4a-9943-170dddb31104',
  '9bbdc6dc-c3fc-50d3-b79a-45b63216bc69',
  '213aa396-99b9-535f-bf8f-a862abbc66e3',
  // Jawshan-e-Kabir, lié depuis les nuits de Qadr (Aamal de Ramadhan).
  'a6a50d78-0076-5d00-95f2-c3a732c97077',
  // Kumayl, lié depuis l’Aamal du 15 Shabaan.
  'fda4b6e3-5c57-5c03-a292-1981a9768248',
};

String kindLabel(DevotionalKind kind) => switch (kind) {
  DevotionalKind.dua => 'Duʿā',
  DevotionalKind.ziyarat => 'Ziyārāt',
  DevotionalKind.quran => 'Qurʾan',
  DevotionalKind.namaz => 'Namaz',
  DevotionalKind.aamal => 'Aamal',
};

/// Douas, ziyarats et aamals dont la calligraphie de la page d’origine ne
/// commence pas par la basmala. Les autres pages l’ont déjà en image.
const _pagesWithoutBasmala = {
  // Takeebat-e-Namaz
  '86804503-daa9-541d-bb27-79be2dddc182',
  // Doua du mois de Rajab
  '7dc1b848-72f1-5d99-a96c-d09843597b5e',
  // Doua de l’Imam Housseyn (as) le jour de 'Ashoura
  'd412cf30-bea7-55d3-b7b7-d7f3f175533e',
  // Zyaarate de tous les jours
  'b272d8c5-a3d9-541b-b260-44618c9d3dd5',
  // Aamal pour la réussite (par Ayatollah Nakhudaki)
  '13cae6f8-4aef-5c81-938c-780c8065f894',
};

final _letter = RegExp(r'\p{L}', unicode: true);
final _upperLetter = RegExp(r'\p{Lu}', unicode: true);
final _lowerLetter = RegExp(r'\p{Ll}', unicode: true);
final _word = RegExp(r'\p{L}+', unicode: true);
final _sentenceStart = RegExp(r'(^|[.!?]\s+|\n\s*)(\p{Ll})', unicode: true);
final _space = RegExp(r' +');
final _gluedComma = RegExp(r',(?=\p{L})', unicode: true);
// Fin de phrase suivie d’un espace, sauf après une abréviation (« a.s. »).
final _sentenceEnd = RegExp(
  r'(?<!(?:^|[\s(.])\p{L})([.!?]+)\s+(?=\S)',
  unicode: true,
);
final _basmala = RegExp(
  r'^(bismill\S*\s+rah\S*\s+rah\S*)\s+(?=\S)',
  caseSensitive: false,
  unicode: true,
);
final _colon = RegExp(r':\s+(?=\S)');
// Formules qui ouvrent chaque salutation ou demande d’une longue suite,
// avec le « wa » qui les précède.
final _openers = [
  RegExp(
    r'(?<!\bwa)\s+(?=(?:wa\s+)?(?:assal[aàâ]+mo|as-salaamu|alssalamu)\b)',
    caseSensitive: false,
    unicode: true,
  ),
  RegExp(
    r'(?<!\bwa)\s+(?=(?:wa\s+)?(?:allaahumma|allahumma|allahoumma)\b)',
    caseSensitive: false,
  ),
  RegExp(r'\s+(?=wa as-alukal\b)', caseSensitive: false),
  RegExp(r'\s+(?=mawlaaya yaa mawlaaya\b)', caseSensitive: false),
];

/// Au-delà, une ligne est un bloc compact que l’on coupe aussi aux deux-points
/// et avant les formules qui reviennent.
const _longLine = 200;

bool _shoutedWord(String word) =>
    _upperLetter.allMatches(word).length >= 2 && !_lowerLetter.hasMatch(word);

/// Phonétique d’un doua, d’une ziyarat ou d’un aamal prête à lire.
///
/// Celle que la source écrit tout en majuscules passe en minuscules, avec une
/// majuscule en début de ligne et de phrase ; les mots déjà en casse mixte
/// (consignes en français, « (as) ») restent tels quels, et une consigne en
/// français y prend sa propre ligne. Chaque phrase va à la ligne. Un long bloc
/// d’un seul tenant est aussi coupé après la basmala, aux deux-points et
/// avant chaque « assalaamo a'layka… », « allahumma… » qui revient.
String readableTransliteration(String value) {
  final letters = _letter.allMatches(value).length;
  if (letters == 0) return value;
  final shouted = _upperLetter.allMatches(value).length * 2 >= letters;
  var lines = value.split('\n');
  if (shouted) {
    lines = [for (final line in lines) ..._splitLanguages(line).split('\n')]
        .map(_lowerShouted)
        .toList();
  }
  lines = [
    for (final line in lines)
      ...line
          .replaceAll(_gluedComma, ', ')
          .replaceAllMapped(_sentenceEnd, (match) => '${match[1]}\n')
          .replaceAllMapped(_basmala, (match) => '${match[1]}\n')
          .split('\n'),
  ];
  lines = [
    for (final line in lines)
      if (line.length <= _longLine) line else ..._splitLong(line),
  ];
  final text = lines.join('\n');
  if (!shouted) return text;
  return text.replaceAllMapped(
    _sentenceStart,
    (match) => '${match[1]}${match[2]!.toUpperCase()}',
  );
}

/// Passe à la ligne entre une consigne en français et la phonétique en
/// majuscules qui la suit ou la précède.
String _splitLanguages(String line) {
  final out = StringBuffer();
  bool? lastShouted;
  for (final token in line.split(_space)) {
    final shouted = _shoutedWord(token)
        ? true
        : _lowerLetter.hasMatch(token)
        ? false
        : null;
    if (out.isNotEmpty) {
      out.write(
        shouted != null && lastShouted != null && shouted != lastShouted
            ? '\n'
            : ' ',
      );
    }
    out.write(token);
    if (shouted != null) lastShouted = shouted;
  }
  return out.toString();
}

String _lowerShouted(String line) => line.replaceAllMapped(_word, (match) {
  final word = match[0]!;
  return _lowerLetter.hasMatch(word) ? word : word.toLowerCase();
});

List<String> _splitLong(String line) {
  var text = line.replaceAll(_colon, ':\n');
  for (final opener in _openers) {
    text = text.replaceAll(opener, '\n');
  }
  return text.split('\n');
}

class DevotionalText {
  const DevotionalText({
    required this.id,
    required this.kind,
    required this.title,
    required this.arabic,
    required this.translation,
    required this.transliteration,
    this.gujarati = '',
    required this.references,
    required this.audioIds,
    this.introduction = '',
    this.sourceUrl = '',
    this.pagePath = '',
  });

  final String id;
  final DevotionalKind kind;
  final String title;
  final String arabic;
  final String translation;
  final String transliteration;
  final String gujarati;
  final String introduction;
  final List<String> references;
  final List<String> audioIds;
  final String sourceUrl;
  final String pagePath;

  bool get hasTranslation => translation.trim().isNotEmpty;
  bool get hasTransliteration => transliteration.trim().isNotEmpty;
  bool get hasGujarati => gujarati.trim().isNotEmpty;
  bool get hasArabic => arabic.trim().isNotEmpty;
  bool get hasOriginalPage => pagePath.isNotEmpty;

  /// La page d’origine de ce texte doit recevoir la basmala avant son arabe.
  bool get originalPageLacksBasmala => _pagesWithoutBasmala.contains(id);

  /// Seule la page d’origine existe : rien à montrer en traduction,
  /// phonétique ou gujarati.
  bool get onlyOriginalPage =>
      hasOriginalPage && !hasTranslation && !hasTransliteration && !hasGujarati;

  /// Lecture native déjà mise à jour : le lien ne doit plus ouvrir l’ancienne page.
  ///
  /// Les ziyarat de Zyaarate, puis Alqamah, Iftetah et le Doua d’Arafah,
  /// suivent la même règle que les sourates : depuis Aamal mensuel, le bouton
  /// ouvre ce texte, pas l’ancienne page HTML.
  bool get opensUpdatedReading =>
      hasArabic &&
      !hasOriginalPage &&
      (kind == DevotionalKind.quran ||
          kind == DevotionalKind.ziyarat ||
          (kind == DevotionalKind.dua && _updatedAamalDuaIds.contains(id)));

  String get preview {
    for (final value in [translation, introduction, transliteration, arabic]) {
      final text = value.trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  factory DevotionalText.fromJson(Map<String, dynamic> json) => DevotionalText(
    id: json['id'] as String,
    kind: DevotionalKind.values.byName(json['kind'] as String),
    title: json['title'] as String,
    arabic: json['arabic'] as String? ?? '',
    translation: json['translation'] as String? ?? '',
    transliteration: json['transliteration'] as String? ?? '',
    gujarati: json['gujarati'] as String? ?? '',
    introduction: json['introduction'] as String? ?? '',
    references: List<String>.from(json['references'] as List? ?? const []),
    audioIds: List<String>.from(json['audioIds'] as List? ?? const []),
    sourceUrl: json['sourceUrl'] as String? ?? '',
    pagePath: json['pagePath'] as String? ?? '',
  );
}
