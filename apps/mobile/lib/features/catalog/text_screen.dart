import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/navigation.dart';
import '../../core/store.dart';
import '../../core/track.dart';
import '../../ui/arabic_bold.dart';
import '../../ui/hold_to_copy.dart';
import '../../ui/motion.dart';
import '../../ui/site.dart';
import '../duas/dua.dart';
import 'jawshan.dart';
import '../downloads/download_controller.dart';
import '../player/audio_controller.dart';
import '../reader/original_page.dart';
import '../reader/original_page_screen.dart';

enum TextPane { arabic, translation, transliteration, gujarati }

TextPane _openingPane(DevotionalText item) {
  if (item.hasArabic || item.hasOriginalPage) return TextPane.arabic;
  if (item.hasTranslation) return TextPane.translation;
  return TextPane.transliteration;
}

const _fontKey = 'readingFonts';
const _arabicMin = 20.0;
const _arabicMax = 48.0;
const _proseMin = 14.0;
const _proseMax = 32.0;

/// Un seul cran pour les quatre lectures. L’arabe reste plus grand.
const _textSizeLevels = <_TextSizeLevel>[
  _TextSizeLevel('Petit', 24, 16),
  _TextSizeLevel('Normal', 28, 18),
  _TextSizeLevel('Grand', 34, 22),
  _TextSizeLevel('Très grand', 40, 26),
  _TextSizeLevel('Énorme', 46, 30),
];

/// Échelle du texte des pages d’origine pour une taille de traduction
/// donnée : la taille « Normal » (18) garde la taille du site.
double pageTextScale(double proseSize) => proseSize / 18;

class _TextSizeLevel {
  const _TextSizeLevel(this.name, this.arabic, this.prose);
  final String name;
  final double arabic;
  final double prose;
}

/// L’encre de la police IndoPak occupe environ 2,04 em. En dessous, les
/// voyelles de deux lignes se touchent ; au-dessus, ce n’est que du vide.
const _arabicLineHeight = 2.06;

const _ayahGold = Color(0xFFC6A15A);

/// Essai : le Coran, les douas et les ziyarats s’écrivent en Alvi
/// (Al_Mushaf). Les signes propres à la police IndoPak (rukû‘, certains
/// arrêts), qu’Alvi n’a pas, restent pris dans l’IndoPak. La namaz et les
/// aamal restent en IndoPak.
bool usesAlvi(DevotionalText item) => const {
  DevotionalKind.quran,
  DevotionalKind.dua,
  DevotionalKind.ziyarat,
}.contains(item.kind);

/// Police de l’arabe du texte [item].
String arabicFontFamily(DevotionalText item) =>
    usesAlvi(item) ? 'Alvi' : 'Indopak';

/// Les chiffres arabes-indiens (U+0660) d’IndoPak ont une chasse nulle :
/// ils doivent se poser dans l’ornement ﴿ ﴾, ce que le rendu Flutter ne fait
/// pas. On retire donc le marqueur du texte et on redessine le numéro.
final _ayahMarker = RegExp(r'\s*﴿\s*([0-9٠-٩۰-۹]+)\s*﴾\s*$');

class TextScreen extends StatefulWidget {
  const TextScreen({
    super.key,
    required this.item,
    this.originalPage,
    this.initialAnchor,
    required this.favorite,
    required this.onFavorite,
    this.audio,
    this.downloads,
    this.tracks = const [],
    this.store,
    this.jawshanTitles,
  });

  final DevotionalText item;

  /// Page d’origine du texte, montrée dans l’onglet Arabe.
  final OriginalPage? originalPage;

  /// Repère de cette page où s’ouvrir (lien venu d’une autre page).
  final String? initialAnchor;
  final bool favorite;
  final Future<void> Function() onFavorite;
  final PerlesAudioHandler? audio;
  final DownloadController? downloads;
  final List<Track> tracks;
  final AppStore? store;

  /// Titres déjà chargés. Sinon, Jawshan les lit dans l’asset au démarrage.
  final List<JawshanTitle>? jawshanTitles;

  @override
  State<TextScreen> createState() => _TextScreenState();
}

class _TextScreenState extends State<TextScreen> {
  /// Un défilement par lecture, qui la suit toujours : passer d’une lecture à
  /// l’autre ne change rien à leurs listes.
  final _scrolls = [for (final _ in TextPane.values) ScrollController()];

  /// Le défilement de la lecture ouverte.
  ScrollController get _scroll => _scrolls[pane.index];

  /// Lectures déjà construites, rendues telles quelles tant que ce qu’elles
  /// affichent ne change pas.
  ///
  /// Un glissement reconstruit l’écran quand le doigt part, quand il lâche et
  /// quand la lecture se pose. Reconstruire chaque fois les lectures prêtes
  /// refaisait tout ce qu’elles ont à l’écran et autour : sur une longue
  /// sourate, des centaines de mots arabes, un widget chacun, et autant de
  /// versets traduits. Le glissement en devenait lent, et d’autant plus que
  /// le texte remplissait l’écran.
  final Map<TextPane, ({Object look, Widget pane})> _builtPanes = {};
  bool _surahInfoOpen = false;
  double arabicSize = 28;
  double translationSize = 18;
  double transliterationSize = 18;
  double gujaratiSize = 18;
  bool _customSizes = false;
  int _levelIndex = 1;

  /// Le réglage de taille n’occupe l’écran que lorsqu’on l’ouvre avec « Aa ».
  bool _sizeOpen = false;
  late bool favorite = widget.favorite;
  late TextPane pane;
  int? _jawshanPart;
  List<JawshanTitle> _jawshanTitles = const [];

  /// Repères des cent parties du Jawshan, un jeu par lecture.
  List<List<GlobalKey>> _jawshanKeys = const [];

  @override
  void initState() {
    super.initState();
    pane = _openingPane(widget.item);
    unawaited(_loadSizes());
    if (isJawshanKabirId(widget.item.id)) {
      _jawshanKeys = [
        for (final _ in TextPane.values)
          List<GlobalKey>.generate(100, (_) => GlobalKey()),
      ];
      final provided = widget.jawshanTitles;
      if (provided != null) {
        _jawshanTitles = provided;
      } else {
        unawaited(_loadJawshanTitles());
      }
    }
  }

  @override
  void didUpdateWidget(TextScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favorite != widget.favorite) favorite = widget.favorite;
    if (!widget.item.hasGujarati && pane == TextPane.gujarati) {
      pane = _openingPane(widget.item);
    }
  }

  @override
  void dispose() {
    for (final scroll in _scrolls) {
      scroll.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSizes() async {
    final store = widget.store;
    if (store == null) return;
    final saved = await store.readState(_fontKey);
    if (!mounted || _customSizes || saved is! Map) return;
    setState(() {
      arabicSize = _savedSize(
        saved['arabic'],
        _arabicMin,
        _arabicMax,
        arabicSize,
      );
      translationSize = _savedSize(
        saved['translation'],
        _proseMin,
        _proseMax,
        translationSize,
      );
      transliterationSize = _savedSize(
        saved['transliteration'],
        _proseMin,
        _proseMax,
        transliterationSize,
      );
      gujaratiSize = _savedSize(
        saved['gujarati'],
        _proseMin,
        _proseMax,
        gujaratiSize,
      );
      _levelIndex = _nearestLevelIndex();
    });
  }

  double _savedSize(Object? value, double min, double max, double fallback) {
    final number = value is num ? value.toDouble() : fallback;
    return number.clamp(min, max).toDouble();
  }

  int _nearestLevelIndex() {
    var best = 0;
    var bestScore = double.infinity;
    for (var index = 0; index < _textSizeLevels.length; index++) {
      final level = _textSizeLevels[index];
      final score =
          (arabicSize - level.arabic).abs() +
          (translationSize - level.prose).abs() +
          (transliterationSize - level.prose).abs() +
          (gujaratiSize - level.prose).abs();
      if (score < bestScore) {
        bestScore = score;
        best = index;
      }
    }
    return best;
  }

  void _stepLevel(int delta) {
    final next = _levelIndex + delta;
    if (next < 0 || next >= _textSizeLevels.length) return;
    final fraction = _readingFraction();
    final level = _textSizeLevels[next];
    setState(() {
      _customSizes = true;
      _levelIndex = next;
      arabicSize = level.arabic;
      translationSize = level.prose;
      transliterationSize = level.prose;
      gujaratiSize = level.prose;
    });
    final store = widget.store;
    if (store != null) {
      unawaited(
        store.writeState(_fontKey, {
          'arabic': arabicSize,
          'translation': translationSize,
          'transliteration': transliterationSize,
          'gujarati': gujaratiSize,
        }),
      );
    }
    _restoreReadingFraction(fraction);
  }

  double? _readingFraction() {
    if (!_scroll.hasClients) return null;
    final position = _scroll.position;
    final max = position.maxScrollExtent;
    if (!max.isFinite || max <= 0) return 0;
    return (position.pixels / max).clamp(0.0, 1.0);
  }

  void _restoreReadingFraction(double? fraction) {
    if (fraction == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final max = position.maxScrollExtent;
      if (!max.isFinite || max <= 0) return;
      final target = (fraction * max).clamp(0.0, max);
      if ((position.pixels - target).abs() < 1) return;
      position.jumpTo(target);
    });
  }

  int get _paneCount => widget.item.hasGujarati ? 4 : 3;

  /// Ouvre une lecture, depuis les onglets ou un glissement du doigt.
  void _selectPane(int index) {
    setState(() => pane = TextPane.values[index]);
    final part = _jawshanPart;
    if (isJawshanKabirId(widget.item.id) && part != null) {
      _revealJawshanPart(part);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final look = _paneLook();
    return Scaffold(
      backgroundColor: context.site.canvas,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(item),
          Expanded(
            child: PaneSwipe(
              index: pane.index,
              count: item.onlyOriginalPage ? 1 : _paneCount,
              onSwipe: _selectPane,
              builder: (context, index, role) =>
                  _keptPane(item, TextPane.values[index], look),
            ),
          ),
          if (_sizeOpen) _textSizeBar(),
          // Une page d’origine sans traduction ni phonétique séparées n’a
          // qu’une version : des onglets n’y mèneraient qu’à des pages vides.
          if (!item.onlyOriginalPage)
            SiteTextTabs(
              selected: pane.index,
              labels: [
                'Arabe',
                'Traduction',
                'Phonétique',
                if (item.hasGujarati) 'Gujarati',
              ],
              onSelected: _selectPane,
            ),
        ],
      ),
    );
  }

  Widget _header(DevotionalText item) {
    Widget build(bool playing) => SiteReaderHeader(
      title: item.title,
      favorite: favorite,
      playing: playing,
      textSizeOpen: _sizeOpen,
      progress: _scroll,
      onBack: () => Navigator.of(context).maybePop(),
      onHome: () => goToSommaire(context),
      onScrollToTop: _scrollToTop,
      onTextSize: () => setState(() => _sizeOpen = !_sizeOpen),
      onPlay: widget.tracks.isEmpty ? null : () => _play(playing),
      onDownload: widget.downloads == null || widget.tracks.isEmpty
          ? null
          : _download,
      onFavorite: () async {
        await widget.onFavorite();
        if (mounted) setState(() => favorite = !favorite);
      },
      onShare: _share,
    );
    final audio = widget.audio;
    if (audio == null || widget.tracks.isEmpty) return build(false);
    return StreamBuilder(
      stream: audio.playbackState,
      builder: (context, playback) =>
          build(playback.data?.playing == true && _ownsCurrentTrack(audio)),
    );
  }

  bool _ownsCurrentTrack(PerlesAudioHandler audio) {
    final current = audio.current;
    if (current == null) return false;
    return widget.tracks.any((track) => track.id == current.id);
  }

  Widget _textSizeBar() {
    final atMin = _levelIndex <= 0;
    final atMax = _levelIndex >= _textSizeLevels.length - 1;
    final label = atMin
        ? 'Taille minimale'
        : atMax
        ? 'Taille maximale'
        : _textSizeLevels[_levelIndex].name;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Taille du texte',
      child: Material(
        key: const Key('text-size-bar'),
        color: context.site.panel,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.site.panelBorder)),
          ),
          child: SizedBox(
            height: siteReaderBarHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 4,
                    child: _sizeStep(
                      key: const Key('smaller-text'),
                      lines: const ['A−', 'Plus petit'],
                      tooltip: 'Plus petit',
                      semantics: atMin
                          ? 'Plus petit, taille minimale'
                          : 'Plus petit',
                      enabled: !atMin,
                      onPressed: () => _stepLevel(-1),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: siteText(
                              color: context.site.ink,
                              fontSize: 13,
                              lineHeight: 16,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: _sizeStep(
                      key: const Key('larger-text'),
                      lines: const ['A+', 'Plus grand'],
                      tooltip: 'Plus grand',
                      semantics: atMax
                          ? 'Plus grand, taille maximale'
                          : 'Plus grand',
                      enabled: !atMax,
                      onPressed: () => _stepLevel(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sizeStep({
    required Key key,
    required List<String> lines,
    required String tooltip,
    required String semantics,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    final style = siteText(
      color: enabled ? Colors.white : context.site.muted,
      fontSize: 14,
      lineHeight: 16,
      weight: FontWeight.w700,
    );
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: semantics,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Material(
              color: enabled ? context.site.fill : context.site.disabledFill,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: key,
                onTap: enabled ? onPressed : null,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final line in lines) Text(line, style: style),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _scrollToTop() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _play(bool playing) async {
    final audio = widget.audio;
    if (audio == null || widget.tracks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aucun audio n’est encore associé à ce texte.'),
        ),
      );
      return;
    }
    if (playing) {
      await audio.pause();
      return;
    }
    // Reprend là où l’écoute de ce texte s’était arrêtée.
    if (_ownsCurrentTrack(audio)) {
      await audio.play();
      return;
    }
    await audio.playTracks(widget.tracks);
  }

  Future<void> _download() async {
    final downloads = widget.downloads;
    if (downloads == null || widget.tracks.isEmpty) return;
    await downloads.enqueue(widget.tracks, individual: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Téléchargement lancé pour l’écoute hors ligne.'),
      ),
    );
  }

  /// Tout ce dont dépend l’affichage des lectures, hormis le texte : si rien
  /// n’a changé, [_keptPane] rend les lectures déjà construites.
  Object _paneLook() => (
    widget.item,
    widget.originalPage,
    widget.initialAnchor,
    arabicSize,
    translationSize,
    transliterationSize,
    gujaratiSize,
    _surahInfoOpen,
    _jawshanTitles,
    context.site,
    MediaQuery.textScalerOf(context),
    // Le bas du Jawshan laisse la dernière partie monter en haut de l’écran.
    isJawshanKabirId(widget.item.id) ? MediaQuery.sizeOf(context).height : 0,
  );

  /// La lecture [value], reprise telle quelle si [look] n’a pas changé depuis
  /// qu’elle a été construite. Elle ne dépend pas de sa place dans le
  /// glissement (ouverte, voisine visible ou prête en coulisse) : en changer
  /// ne la reconstruit pas.
  Widget _keptPane(DevotionalText item, TextPane value, Object look) {
    final kept = _builtPanes[value];
    if (kept != null && kept.look == look) return kept.pane;
    final built = _pane(item, value);
    _builtPanes[value] = (look: look, pane: built);
    return built;
  }

  OriginalPage? _shownSource;
  ({OriginalPage page, int? introAt})? _shownPage;

  /// La page d’origine telle que l’onglet Arabe la montre : son introduction
  /// retirée pour être repliée sous un bouton à la place [introAt], et la
  /// basmala devant la calligraphie quand la page ne l’a pas. Calculée une
  /// fois par page, pour que la lecture ne voie pas une nouvelle page à
  /// chaque fois.
  ({OriginalPage page, int? introAt}) _arabicPage(
    DevotionalText item,
    OriginalPage page,
  ) {
    if (!identical(_shownSource, page)) {
      _shownSource = page;
      var shown = page;
      int? at;
      final folded = _foldsPageIntro(item)
          ? withoutIntroduction(page, item.introduction)
          : null;
      if (folded != null) {
        shown = folded.page;
        at = folded.at;
      }
      if (item.originalPageLacksBasmala) {
        final image = shown.blocks.indexWhere((block) => block is ImageBlock);
        if (at != null && at >= (image < 0 ? 0 : image)) at++;
        shown = withLeadingBasmala(shown);
      }
      _shownPage = (page: shown, introAt: at);
    }
    return _shownPage!;
  }

  /// Vrai si l’introduction de la page d’origine se replie. Une page qui est
  /// à elle seule le texte (sans traduction à part) la garde : elle y annonce
  /// la liste de ce qui suit.
  bool _foldsPageIntro(DevotionalText item) =>
      introLabel(item.kind) != null &&
      item.hasTranslation &&
      !introIsInstructions(item.introduction);

  /// Lecture [value], avec son propre défilement et, pour le Jawshan, ses
  /// propres repères.
  Widget _pane(DevotionalText item, TextPane value) {
    if (isJawshanKabirId(item.id)) {
      return _jawshanReading(item, value);
    }
    switch (value) {
      case TextPane.arabic:
        if (item.hasOriginalPage) {
          final page = widget.originalPage;
          if (page == null) {
            return _empty('La page d’origine de ce texte est introuvable.');
          }
          final shown = _arabicPage(item, page);
          final introAt = shown.introAt;
          return OriginalPageView(
            page: shown.page,
            insert: introAt == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    child: _introBox(
                      _hadith(item.introduction),
                      translationSize,
                    ),
                  ),
            insertAt: introAt ?? 0,
            controller: _scrolls[value.index],
            scale: pageTextScale(translationSize),
            initialAnchor: widget.initialAnchor,
            arabicStyle: _arabicStyle(),
            onLink: (destination) => openPageLink(context, destination),
          );
        }
        if (item.hasArabic) {
          return _reading(
            _hadith(item.introduction),
            item.arabic,
            const [],
            value: value,
            rtl: true,
            surahInfo: item.kind == DevotionalKind.quran
                ? _surahInfo(item.translation)
                : null,
          );
        }
        return _empty(
          'L’arabe calligraphié n’est pas en texte Unicode dans la page source. La page originale n’est pas disponible ici.',
        );
      case TextPane.translation:
        return _reading(
          _hadith(item.introduction),
          item.translation,
          item.references,
          value: value,
          translationVerses: item.kind == DevotionalKind.quran,
          surahInfo: item.kind == DevotionalKind.quran
              ? _surahInfo(item.translation)
              : null,
        );
      case TextPane.transliteration:
        if (!item.hasTransliteration) {
          return _empty(
            'Aucune translittération n’est présente dans la page source.',
          );
        }
        return _reading(
          _hadith(item.introduction),
          item.kind == DevotionalKind.quran
              ? item.transliteration
              : readableTransliteration(item.transliteration),
          const [],
          value: value,
          verses: true,
        );
      case TextPane.gujarati:
        if (!item.hasGujarati) {
          return _empty('Gujarati non disponible');
        }
        return _reading(
          '',
          item.gujarati,
          const [],
          value: value,
          gujarati: true,
        );
    }
  }

  bool _arabicScript(String value) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(value);

  String _hadith(String introduction) {
    final text = introduction.trim();
    final cut = text.indexOf('Réciter 100 fois');
    if (cut <= 0) return text;
    return text.substring(0, cut).trim();
  }

  List<String> _paragraphs(String value) {
    final paragraphs = <String>[];
    final sentence = RegExp(r'(?<=[.!?])\s+|(?<=,)\s+(?=Que la paix)');
    for (final block in value.split(RegExp(r'\n+'))) {
      final trimmed = block.trim();
      if (trimmed.isEmpty) continue;
      for (final piece in trimmed.split(sentence)) {
        final line = piece.trim();
        if (line.isNotEmpty) paragraphs.add(line);
      }
    }
    return paragraphs;
  }

  TextStyle _gujaratiStyle(double size) => TextStyle(
    fontFamily: 'NotoSansGujarati',
    fontFamilyFallback: const [
      'Noto Sans Gujarati',
      'Noto Sans',
      ...siteSansFallbacks,
    ],
    color: context.site.ink,
    fontSize: size,
    height: 1.85,
    fontWeight: FontWeight.w400,
  );

  TextStyle _arabicBaseStyle() => TextStyle(
    fontFamily: arabicFontFamily(widget.item),
    fontFamilyFallback: [
      if (usesAlvi(widget.item)) 'Indopak',
      'Noto Naskh Arabic',
      'Noto Sans Arabic',
      'Traditional Arabic',
      'Arial',
      ...siteSansFallbacks,
    ],
    color: context.site.ink,
    height: _arabicLineHeight,
    fontWeight: FontWeight.w400,
    // Sans cela, le texte hérite de l’espacement des lettres du thème
    // (0,25) : chaque mot s’affichait plus large que mesuré, et une ligne
    // remplie jusqu’au bord débordait. L’arabe, écriture liée, n’en veut pas.
    letterSpacing: 0,
  ).copyWith(fontSize: arabicSize);

  /// Style arabe unique (Coran, douas, ziyarats…), rendu plus gras par [arabicBoldStyle].
  TextStyle _arabicStyle() {
    final base = _arabicBaseStyle();
    return arabicBoldStyle(base, MediaQuery.textScalerOf(context));
  }

  Widget _empty(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: siteText(color: context.site.ink, fontSize: 16, lineHeight: 22),
      ),
    ),
  );

  void _toggleSurahInfo() {
    // Les infos s’ouvrent sur place, sous le bouton : rien ne défile, le
    // bouton reste là où le doigt l’a touché.
    setState(() => _surahInfoOpen = !_surahInfoOpen);
  }

  /// L’introduction d’un texte. Celle d’un doua, d’une zyaarat ou d’un aamal
  /// se replie, comme les infos d’une sourate, sous « Infos sur le doua »…
  /// Une introduction faite seulement de consignes (« Dire 3 fois: ») reste
  /// ouverte : repliée, la lecture perdrait ce qu’il faut faire.
  Widget _introBox(String intro, double size) {
    final label = introLabel(widget.item.kind);
    if (label == null || introIsInstructions(intro)) {
      return _InfoCard(text: intro, size: size);
    }
    return _SurahInfo(
      open: _surahInfoOpen,
      onToggle: _toggleSurahInfo,
      text: intro,
      size: size,
      label: label,
      buttonKey: const Key('text-info'),
    );
  }

  Widget _reading(
    String? introduction,
    String body,
    List<String> references, {
    required TextPane value,
    bool rtl = false,
    bool verses = false,
    bool translationVerses = false,
    bool gujarati = false,
    String? surahInfo,
  }) {
    final text = body.trim();
    final intro = introduction?.trim() ?? '';
    final greenCaption =
        widget.item.title == 'Doua-e-Wahda' &&
            intro.isNotEmpty &&
            !intro.contains('\n')
        ? intro
        : '';
    final cardIntro = greenCaption.isEmpty ? intro : '';
    if (text.isEmpty && cardIntro.isEmpty && references.isEmpty) {
      return _empty(
        'Ce passage n’est pas en texte dans la page source. Ouvrez l’onglet Arabic pour la version originale.',
      );
    }
    final proseSize = gujarati
        ? gujaratiSize
        : verses
        ? transliterationSize
        : translationSize;
    final infoCut = surahInfo == null ? null : _surahInfoStart(text);
    final verseBody = infoCut == null
        ? text
        : text.substring(0, infoCut).trim();
    final translated = translationVerses ? _numberedTranslation(text) : null;
    // Un verset du Coran se copie comme « ce verset » ; ailleurs, un
    // paragraphe.
    final unitLabel = widget.item.kind == DevotionalKind.quran
        ? 'ce verset'
        : 'ce paragraphe';
    return ColoredBox(
      color: context.site.canvas,
      child: HoldToCopy(
        allText: text,
        child: LayoutBuilder(
          builder: (context, box) => ListView(
            controller: _scrolls[value.index],
            primary: false,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              SizedBox(
                width: double.infinity,
                child: Text(
                  widget.item.title.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: siteText(
                    color: context.site.accent,
                    fontSize: 16,
                    lineHeight: 22,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
              if (greenCaption.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  greenCaption,
                  textAlign: TextAlign.center,
                  style: siteText(
                    color: context.site.accent,
                    fontSize: 16,
                    lineHeight: 22,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (surahInfo != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _SurahInfo(
                    open: _surahInfoOpen,
                    onToggle: _toggleSurahInfo,
                    text: surahInfo,
                    size: proseSize,
                  ),
                ),
              if (cardIntro.isNotEmpty && text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _introBox(cardIntro, proseSize),
                )
              else if (cardIntro.isNotEmpty) ...[
                Text(
                  cardIntro,
                  style: siteText(
                    color: context.site.ink,
                    fontSize: proseSize,
                    lineHeight: proseSize * 1.35,
                  ).copyWith(fontStyle: FontStyle.italic),
                ),
                const SizedBox(height: 12),
              ],
              if (text.isNotEmpty &&
                  rtl &&
                  widget.item.kind == DevotionalKind.quran)
                ..._quranArabicChildren(
                  text,
                  _arabicStyle(),
                  MediaQuery.textScalerOf(context),
                  _arabicWidth(box),
                )
              else if (text.isNotEmpty &&
                  rtl &&
                  (widget.item.kind == DevotionalKind.dua ||
                      widget.item.kind == DevotionalKind.ziyarat ||
                      widget.item.kind == DevotionalKind.aamal) &&
                  _arabicScript(text))
                ..._justifiedArabicChildren(
                  text,
                  _arabicStyle(),
                  siteText(
                    color: context.site.ink,
                    fontSize: proseSize,
                    lineHeight: proseSize * 1.4,
                    weight: FontWeight.w700,
                  ),
                  MediaQuery.textScalerOf(context),
                  _arabicWidth(box),
                )
              else if (text.isNotEmpty && rtl) ...[
                for (final block in text.split(RegExp(r'\n{2,}')))
                  if (block.trim().isNotEmpty)
                    copyUnit(
                      text: block,
                      label: 'ce paragraphe',
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          block.trim(),
                          textDirection: _arabicScript(block)
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          textAlign: TextAlign.center,
                          style: _arabicScript(block)
                              ? _ruled(_arabicStyle(), context.site.ink)
                              : siteText(
                                  color: context.site.ink,
                                  fontSize: proseSize,
                                  lineHeight: proseSize * 1.4,
                                  weight: FontWeight.w700,
                                ),
                        ),
                      ),
                    ),
              ] else if (text.isNotEmpty && gujarati) ...[
                for (final paragraph in text.split(RegExp(r'\n{2,}')))
                  if (paragraph.trim().isNotEmpty)
                    copyUnit(
                      text: paragraph,
                      label: 'ce paragraphe',
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(
                          paragraph.trim(),
                          textAlign: TextAlign.start,
                          style: _gujaratiStyle(proseSize),
                        ),
                      ),
                    ),
              ] else if (translated != null) ...[
                for (final line in translated.lines)
                  copyUnit(
                    text: line.text,
                    label: unitLabel,
                    child: _verseLine(line, proseSize, italic: false),
                  ),
              ] else if (text.isNotEmpty && verses) ...[
                for (final line in _verseLines(
                  widget.item.kind == DevotionalKind.quran
                      ? widget.item.arabic
                      : '',
                  text,
                  numbered: widget.item.kind == DevotionalKind.quran,
                ))
                  copyUnit(
                    text: line.text,
                    label: unitLabel,
                    child: _verseLine(line, proseSize, italic: true),
                  ),
              ] else if (verseBody.isNotEmpty) ...[
                for (final paragraph in _paragraphs(verseBody))
                  copyUnit(
                    text: paragraph,
                    label: 'ce paragraphe',
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        paragraph,
                        textAlign: TextAlign.start,
                        style: siteText(
                          color: context.site.ink,
                          fontSize: proseSize,
                          lineHeight: proseSize * 1.4,
                        ),
                      ),
                    ),
                  ),
              ],
              for (final reference in references) ...[
                const SizedBox(height: 16),
                Text(
                  reference,
                  style: siteText(
                    color: context.site.ink,
                    fontSize: proseSize,
                    lineHeight: proseSize * 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _verseLine(_Line line, double size, {required bool italic}) {
    // La phonétique des douas, ziyarats et aamals est aérée : plus
    // d’interligne et un vrai blanc entre deux phrases.
    final airy = widget.item.kind != DevotionalKind.quran;
    final style = siteText(
      color: context.site.ink,
      fontSize: size,
      lineHeight: size * (airy ? 1.5 : 1.35),
    ).copyWith(fontStyle: italic ? FontStyle.italic : FontStyle.normal);
    final number = line.number;
    return Padding(
      padding: EdgeInsets.only(bottom: airy ? size * 0.8 : 10),
      child: Text.rich(
        TextSpan(
          style: style,
          children: [
            if (number != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: _AyahBadge(
                    number: number,
                    diameter: _badgeSize(size, number),
                    western: true,
                  ),
                ),
              ),
            TextSpan(text: line.text),
          ],
        ),
        // Versets et phonétique se lisent de gauche à droite, comme un texte
        // suivi.
        textAlign: TextAlign.start,
      ),
    );
  }

  Future<void> _share() async {
    final item = widget.item;
    final body = pane == TextPane.gujarati && item.hasGujarati
        ? item.gujarati
        : item.hasTranslation
        ? item.translation
        : item.hasTransliteration
        ? item.transliteration
        : item.title;
    await SharePlus.instance.share(
      ShareParams(text: '${item.title}\n\n$body', title: item.title),
    );
  }

  Future<void> _loadJawshanTitles() async {
    final titles = await loadJawshanTitles();
    if (!mounted) return;
    setState(() => _jawshanTitles = titles);
  }

  String _jawshanFrench(int number) {
    for (final title in _jawshanTitles) {
      if (title.number == number) return title.french;
    }
    return '';
  }

  void _revealJawshanPart(int number) {
    if (_jawshanKeys.isEmpty || number < 1 || number > 100) return;
    setState(() => _jawshanPart = number);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Les repères de la lecture ouverte, une fois le changement fait.
      final target = _jawshanKeys[pane.index][number - 1].currentContext;
      if (target == null || !mounted) return;
      Scrollable.ensureVisible(target, duration: Duration.zero, alignment: 0);
    });
  }

  double _jawshanHeaderSize(TextPane value) => switch (value) {
    TextPane.arabic || TextPane.translation => translationSize,
    TextPane.transliteration => transliterationSize,
    TextPane.gujarati => gujaratiSize,
  };

  Widget _jawshanReading(DevotionalText item, TextPane value) {
    final hadith = jawshanHadith(_hadith(item.introduction));
    final headerSize = _jawshanHeaderSize(value);
    final List<String> blocks;
    var preamble = '';
    var gujaratiOpening = const <String>[];
    var gujaratiClosing = const <String>[];
    List<String>? subtitles;
    switch (value) {
      case TextPane.arabic:
        blocks = jawshanBlocks(item.arabic);
      case TextPane.transliteration:
        blocks = jawshanBlocks(item.transliteration);
      case TextPane.translation:
        final parsed = parseJawshanTranslation(item.translation);
        if (parsed == null) {
          return _fallbackJawshan(item, value);
        }
        preamble = parsed.preamble;
        blocks = parsed.parts;
      case TextPane.gujarati:
        final parsed = parseJawshanGujarati(item.gujarati);
        if (parsed == null) {
          return _fallbackJawshan(item, value);
        }
        gujaratiOpening = parsed.opening;
        gujaratiClosing = parsed.closing;
        subtitles = parsed.titles;
        blocks = parsed.parts;
    }
    if (blocks.length != 100 || _jawshanKeys.isEmpty) {
      return _fallbackJawshan(item, value);
    }
    return ColoredBox(
      color: context.site.canvas,
      child: HoldToCopy(
        allText: [
          preamble,
          ...blocks,
        ].where((part) => part.isNotEmpty).join('\n\n'),
        child: SingleChildScrollView(
          key: const Key('jawshan-reading'),
          controller: _scrolls[value.index],
          primary: false,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          // Le défilement déplace le texte déjà dessiné au lieu de redessiner
          // les cent parties à chaque image.
          child: RepaintBoundary(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Text(
                    item.title.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: siteText(
                      color: context.site.accent,
                      fontSize: 16,
                      lineHeight: 22,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Le PDF gujarati ne traduit pas le hadith : l’onglet reste
                // en gujarati, comme pour les autres textes.
                if (hadith.isNotEmpty && value != TextPane.gujarati)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _introBox(hadith, headerSize),
                  ),
                _jawshanToc(headerSize),
                if (gujaratiOpening.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  ..._gujaratiParagraphs(gujaratiOpening, headerSize),
                ],
                if (preamble.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 4),
                    child: Text(
                      preamble,
                      textAlign: TextAlign.start,
                      style: siteText(
                        color: context.site.ink,
                        fontSize: headerSize,
                        lineHeight: headerSize * 1.4,
                      ),
                    ),
                  ),
                // L’arabe du Jawshan s’ouvre sur la basmala, avant la
                // première partie.
                if (value == TextPane.arabic)
                  Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: _BasmalaLine(
                      text: basmalaText,
                      style: _arabicStyle(),
                      scaler: MediaQuery.textScalerOf(context),
                    ),
                  ),
                for (var i = 0; i < blocks.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 28,
                      thickness: 1,
                      color: context.site.softRule,
                    ),
                  _jawshanHeader(
                    i + 1,
                    headerSize,
                    _jawshanKeys[value.index],
                    gujaratiTitle: subtitles?[i],
                  ),
                  for (final part in _jawshanBody(blocks[i], headerSize, value))
                    copyUnit(
                      text: blocks[i],
                      label: 'cette partie',
                      child: part,
                    ),
                ],
                // Le refrain final du PDF gujarati, après la centième partie.
                if (gujaratiClosing.isNotEmpty) ...[
                  Divider(
                    height: 28,
                    thickness: 1,
                    color: context.site.softRule,
                  ),
                  ..._gujaratiParagraphs(gujaratiClosing, headerSize),
                ],
                // Laisse la dernière partie atteindre le haut de l’écran.
                SizedBox(height: MediaQuery.sizeOf(context).height * 0.55),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _gujaratiParagraphs(List<String> paragraphs, double size) => [
    for (final paragraph in paragraphs)
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(
          paragraph,
          textAlign: TextAlign.start,
          style: _gujaratiStyle(size),
        ),
      ),
  ];

  Widget _fallbackJawshan(DevotionalText item, TextPane value) {
    final hadith = _hadith(item.introduction);
    return switch (value) {
      TextPane.arabic => _reading(
        hadith,
        item.arabic,
        const [],
        value: value,
        rtl: true,
      ),
      TextPane.translation => _reading(
        hadith,
        item.translation,
        item.references,
        value: value,
      ),
      TextPane.transliteration => _reading(
        hadith,
        item.transliteration,
        const [],
        value: value,
        verses: true,
      ),
      TextPane.gujarati => _reading(
        '',
        item.gujarati,
        const [],
        value: value,
        gujarati: true,
      ),
    };
  }

  Widget _jawshanToc(double size) {
    final style = siteText(
      color: context.site.ink,
      fontSize: size,
      lineHeight: size * 1.35,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.site.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.site.panelBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: SingleChildScrollView(
          key: const Key('jawshan-toc'),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var number = 1; number <= 100; number++)
                InkWell(
                  key: Key('jawshan-toc-$number'),
                  onTap: () => _revealJawshanPart(number),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Text('Doua - $number', style: style),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// En gujarati, le but de la partie vient du PDF à la place du titre
  /// français.
  Widget _jawshanHeader(
    int number,
    double size,
    List<GlobalKey> keys, {
    String? gujaratiTitle,
  }) {
    final subtitle = gujaratiTitle ?? _jawshanFrench(number);
    return Padding(
      // Chaque lecture a ses repères : une clé globale ne peut être qu’à un
      // endroit, et la table d’une lecture mène à ses propres parties.
      key: keys[number - 1],
      padding: const EdgeInsets.only(top: 18, bottom: 16),
      child: Column(
        children: [
          Text(
            'Doua - $number',
            textAlign: TextAlign.center,
            style: siteText(
              color: context.site.accent,
              fontSize: size,
              lineHeight: size * 1.3,
              weight: FontWeight.w700,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: gujaratiTitle != null
                  ? _gujaratiStyle(size)
                  : siteText(
                      color: context.site.ink,
                      fontSize: size,
                      lineHeight: size * 1.35,
                    ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _jawshanBody(String block, double size, TextPane value) {
    switch (value) {
      case TextPane.arabic:
        return [
          _JustifiedArabic(
            text: block.trim(),
            style: _arabicStyle(),
            proseStyle: siteText(
              color: context.site.ink,
              fontSize: size,
              lineHeight: size * 1.4,
              weight: FontWeight.w700,
            ),
          ),
        ];
      case TextPane.transliteration:
        return [
          for (final raw in block.split(RegExp(r'\n+')))
            if (raw.trim().isNotEmpty)
              _verseLine(_Line(raw.trim()), size, italic: true),
        ];
      case TextPane.translation:
        return [
          for (final paragraph in _paragraphs(block))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                paragraph,
                textAlign: TextAlign.start,
                style: siteText(
                  color: context.site.ink,
                  fontSize: size,
                  lineHeight: size * 1.4,
                ),
              ),
            ),
        ];
      case TextPane.gujarati:
        return [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              block.trim(),
              textAlign: TextAlign.start,
              style: _gujaratiStyle(size),
            ),
          ),
        ];
    }
  }
}

class _Line {
  const _Line(this.text, [this.number]);
  final String text;
  final int? number;
}

/// Le bouton qui replie l’introduction d’un texte de [kind], ou null quand
/// elle reste ouverte (Coran, namaz).
String? introLabel(DevotionalKind kind) => switch (kind) {
  DevotionalKind.dua => 'Infos sur le doua',
  DevotionalKind.ziyarat => 'Infos sur la zyaarat',
  DevotionalKind.aamal => 'Infos sur l’aamal',
  DevotionalKind.quran || DevotionalKind.namaz => null,
};

/// Vrai quand [intro] n’est fait que de consignes courtes qui annoncent le
/// texte (« Dire 3 fois: », « Puis réciter: »), sans rien à raconter.
bool introIsInstructions(String intro) {
  final blocks = intro
      .split(RegExp(r'\n{2,}'))
      .map((block) => block.trim())
      .where((block) => block.isNotEmpty)
      .toList();
  return blocks.isNotEmpty &&
      blocks.every((block) => block.endsWith(':') && block.length <= 40);
}

String? _surahInfo(String translation) {
  final text = translation.trim();
  final start = _surahInfoStart(text);
  if (start == null) return null;
  const marker = 'Infos sur la sourate';
  if (text.startsWith(marker, start)) {
    final body = text.substring(start + marker.length).trim();
    return body.isEmpty ? null : body;
  }
  final body = text.substring(start).trim();
  return body.isEmpty ? null : body;
}

int? _surahInfoStart(String text) {
  const marker = 'Infos sur la sourate';
  final marked = text.indexOf(marker);
  if (marked >= 0) return marked;
  const title = 'La traduction du titre de la Sourate';
  final alt = text.indexOf(title);
  if (alt <= 0) return null;
  var start = alt;
  final previous = text.substring(0, alt).trimRight().split(RegExp(r'\n{2,}'));
  if (previous.isNotEmpty) {
    final note = previous.last.trim();
    if (note.isNotEmpty && !RegExp(r'(^|\s)\d{1,3}\.\s*').hasMatch(note)) {
      final at = text.lastIndexOf(note, alt);
      if (at >= 0) start = at;
    }
  }
  return start;
}

class _ParsedTranslation {
  const _ParsedTranslation(this.lines, this.tail);
  final List<_Line> lines;
  final String tail;
}

_ParsedTranslation? _numberedTranslation(String body) {
  final text = body.trim();
  if (text.isEmpty) return null;
  final cut = _surahInfoStart(text);
  final head = cut == null ? text : text.substring(0, cut).trim();
  final tail = cut == null ? '' : text.substring(cut).trim();
  final matches = RegExp(r'(^|\s)(\d{1,3})\.\s*').allMatches(head).toList();
  if (matches.isEmpty) return null;
  final numbers = matches.map((match) => int.parse(match.group(2)!)).toList();
  for (var i = 1; i < numbers.length; i++) {
    if (numbers[i] != numbers[i - 1] + 1) return null;
  }
  final lines = <_Line>[];
  final preamble = head.substring(0, matches.first.start).trim();
  if (preamble.isNotEmpty) lines.add(_Line(preamble));
  for (var i = 0; i < matches.length; i++) {
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : head.length;
    final verse = head.substring(start, end).trim();
    if (verse.isEmpty) continue;
    lines.add(_Line(verse, numbers[i]));
  }
  return lines.isEmpty ? null : _ParsedTranslation(lines, tail);
}

/// « Infos sur la sourate », ou l’introduction d’un doua, d’une zyaarat ou
/// d’un aamal : un bouton encadré qui se déplie sur place.
/// Les infos glissent vers le bas en apparaissant et repartent de même ; un
/// appui pendant le mouvement le renverse depuis là où il en est.
class _SurahInfo extends StatefulWidget {
  const _SurahInfo({
    required this.open,
    required this.onToggle,
    required this.text,
    required this.size,
    this.label = 'Infos sur la sourate',
    this.buttonKey = const Key('surah-info'),
  });

  static const duration = Duration(milliseconds: 320);

  final bool open;
  final VoidCallback onToggle;
  final String text;
  final double size;
  final String label;
  final Key buttonKey;

  @override
  State<_SurahInfo> createState() => _SurahInfoState();
}

class _SurahInfoState extends State<_SurahInfo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: _SurahInfo.duration,
    value: widget.open ? 1 : 0,
  )..addListener(() => setState(() {}));
  late final _curve = CurvedAnimation(
    parent: _reveal,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void didUpdateWidget(_SurahInfo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open == widget.open) return;
    if (reduceMotion(context)) {
      _reveal.value = widget.open ? 1 : 0;
    } else if (widget.open) {
      _reveal.forward();
    } else {
      _reveal.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.site;
    final shown = _reveal.value > 0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.neutralBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            expanded: widget.open,
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: widget.buttonKey,
                onTap: widget.onToggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: palette.accent,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.label,
                            style: siteText(
                              color: palette.green,
                              fontSize: 16,
                              lineHeight: 22,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                        RotationTransition(
                          turns: Tween(begin: 0.0, end: 0.5).animate(_curve),
                          child: Icon(
                            Icons.expand_more_rounded,
                            color: palette.accent,
                            size: 26,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (shown)
            ClipRect(
              child: SizeTransition(
                sizeFactor: _curve,
                alignment: Alignment.topCenter,
                child: FadeTransition(
                  opacity: _curve,
                  child: _InfoCard(
                    text: widget.text,
                    size: widget.size,
                    framed: false,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.text, required this.size, this.framed = true});

  final String text;
  final double size;

  /// Sans cadre, le texte se pose dans celui de [_SurahInfo].
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final blocks = text
        .split(RegExp(r'\n{2,}'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty);
    if (!framed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final block in blocks) _block(context, block)],
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.site.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.site.panelBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final block in blocks) _block(context, block)],
        ),
      ),
    );
  }

  Widget _block(BuildContext context, String block) {
    final body = siteText(
      color: context.site.ink,
      fontSize: size,
      lineHeight: size * 1.4,
    );
    final heading = siteText(
      color: context.site.green,
      fontSize: size,
      lineHeight: size * 1.35,
      weight: FontWeight.w700,
    );
    final split = block.indexOf(':');
    final lineBreak = block.indexOf('\n');
    final labelEndsHere =
        split > 0 && split < 90 && (lineBreak < 0 || split < lineBreak);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: labelEndsHere
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(block.substring(0, split + 1), style: heading),
                if (block.substring(split + 1).trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(block.substring(split + 1).trim(), style: body),
                ],
              ],
            )
          : Text(block, style: body),
    );
  }
}

TextStyle _ruled(TextStyle style, Color color) => style.copyWith(
  decoration: TextDecoration.underline,
  decorationColor: color,
  decorationThickness: 1.15,
);

List<_Line> _markedArabic(String value) {
  final lines = <_Line>[];
  for (final raw in value.split(RegExp(r'\n+'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final match = _ayahMarker.firstMatch(line);
    if (match == null) {
      lines.add(_Line(line));
      continue;
    }
    final text = line.substring(0, match.start).trim();
    if (text.isEmpty) continue;
    lines.add(_Line(text, _digitsToInt(match.group(1)!)));
  }
  return lines;
}

List<_Line> _verseLines(String arabic, String body, {required bool numbered}) {
  final numbers = numbered
      ? _markedArabic(arabic).map((line) => line.number).toList()
      : const <int?>[];
  final lines = body
      .split(RegExp(r'\n+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  return [
    for (var i = 0; i < lines.length; i++)
      _Line(lines[i], i < numbers.length ? numbers[i] : null),
  ];
}

double _badgeSize(double textSize, int number) {
  final digits = '$number'.length;
  final factor = digits >= 3
      ? 1.9
      : digits == 2
      ? 1.45
      : 1.2;
  return (textSize * factor).clamp(24.0, 64.0);
}

int? _digitsToInt(String value) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const extended = '۰۱۲۳۴۵۶۷۸۹';
  final western = value.split('').map((char) {
    final arabicIndex = arabic.indexOf(char);
    if (arabicIndex >= 0) return '$arabicIndex';
    final extendedIndex = extended.indexOf(char);
    if (extendedIndex >= 0) return '$extendedIndex';
    return RegExp(r'\d').hasMatch(char) ? char : '';
  }).join();
  return int.tryParse(western);
}

String _indoDigits(int value) {
  const extended = '۰۱۲۳۴۵۶۷۸۹';
  return '$value'.replaceAllMapped(
    RegExp(r'\d'),
    (match) => extended[int.parse(match[0]!)],
  );
}

/// Arabe d’un doua ou d’une ziyarat : mêmes lignes justifiées, de droite à gauche, que le Coran.
class _JustifiedArabic extends StatelessWidget {
  const _JustifiedArabic({
    required this.text,
    required this.style,
    required this.proseStyle,
  });

  final String text;
  final TextStyle style;
  final TextStyle proseStyle;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final blocks = text
        .split(RegExp(r'\n{2,}'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final block in blocks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RegExp(r'[\u0600-\u06FF]').hasMatch(block)
                  ? _QuranFlow(
                      lines: [
                        _Line(block.replaceAll(RegExp(r'\s+'), ' ').trim()),
                      ],
                      style: style,
                      scaler: scaler,
                    )
                  : Text(
                      block,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      style: proseStyle,
                    ),
            ),
        ],
      ),
    );
  }
}

/// Lignes de l’arabe d’un doua, d’une ziyarat ou d’une sourate, par paquets.
///
/// Chaque paquet est un enfant de la liste de lecture : seuls ceux proches de
/// l’écran sont construits, placés et dessinés. Un texte entier en un seul
/// bloc était mesuré et placé mot par mot d’un coup, à l’ouverture ou en
/// arrivant sous l’introduction : plusieurs secondes figées en pleine lecture
/// sur les téléphones lents (Redmi Note 13 Pro).
const _linesPerChunk = 2;

/// Largeur des lignes d’arabe dans la liste de lecture : marges de la liste
/// (16 de chaque côté) et du texte (10 de chaque côté).
double _arabicWidth(BoxConstraints box) =>
    box.maxWidth.isFinite ? math.max(0.0, box.maxWidth - 52) : 0;

List<Widget> _quranArabicChildren(
  String text,
  TextStyle style,
  TextScaler scaler,
  double maxWidth,
) {
  final lines = _markedArabic(text);
  if (lines.isEmpty) return const [];
  final opening = _isBasmala(lines.first.text) ? lines.first : null;
  final body = opening == null ? lines : lines.sublist(1);
  return [
    if (opening != null)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: _BasmalaLine(text: opening.text, style: style, scaler: scaler),
      ),
    if (opening != null && body.isNotEmpty) const SizedBox(height: 18),
    if (body.isNotEmpty) ..._flowChunks(body, style, scaler, maxWidth),
  ];
}

/// Arabe d’un doua, d’une ziyarat ou d’un aamal, justifié de droite à gauche.
///
/// L’arabe s’ouvre sur la basmala, centrée et soulignée comme celle des
/// sourates : celle du texte s’il commence par elle, sinon [basmalaText]. Un
/// texte qui la donne un peu plus bas (une salawat avant, comme le
/// Hadith-e-Kissa) garde son ordre.
List<Widget> _justifiedArabicChildren(
  String text,
  TextStyle style,
  TextStyle proseStyle,
  TextScaler scaler,
  double maxWidth,
) {
  final arabicScript = RegExp(r'[\u0600-\u06FF]');
  final blocks = text
      .split(RegExp(r'\n{2,}'))
      .map((block) => block.trim())
      .where((block) => block.isNotEmpty)
      .toList();
  var opening = -1;
  var openingText = basmalaText;
  final first = blocks.indexWhere(arabicScript.hasMatch);
  if (first >= 0) {
    final lines = blocks[first].split('\n').map((line) => line.trim()).toList();
    if (_isBasmala(lines.first)) {
      opening = first;
      openingText = lines.first;
      blocks[first] = lines.skip(1).join('\n').trim();
    } else if (!lines.take(3).any(_isBasmala)) {
      opening = first;
    }
  }
  return [
    for (final (index, block) in blocks.indexed) ...[
      if (index == opening) ...[
        _BasmalaLine(text: openingText, style: style, scaler: scaler),
        const SizedBox(height: 18),
      ],
      if (block.isEmpty)
        const SizedBox.shrink()
      else if (arabicScript.hasMatch(block))
        ..._flowChunks(
          [_Line(block.replaceAll(RegExp(r'\s+'), ' ').trim())],
          style,
          scaler,
          maxWidth,
          bottom: 8,
        )
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Text(
            block,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            style: proseStyle,
          ),
        ),
    ],
  ];
}

/// Paquets de [_linesPerChunk] lignes : `quran-flow` pour le premier,
/// `quran-flow+2`, `quran-flow+4`… pour les suivants.
List<Widget> _flowChunks(
  List<_Line> lines,
  TextStyle style,
  TextScaler scaler,
  double maxWidth, {
  double bottom = 0,
}) {
  final visual = _cachedQuranLines(lines, style, scaler, maxWidth);
  final units = quranRunUnits(
    lines: [for (final line in lines) (text: line.text, number: line.number)],
    visual: visual,
  );
  return [
    for (var start = 0; start < visual.length; start += _linesPerChunk)
      Padding(
        padding: EdgeInsets.fromLTRB(
          10,
          0,
          10,
          start + _linesPerChunk >= visual.length ? bottom : 0,
        ),
        child: _QuranLines(
          key: start == 0
              ? const Key('quran-flow')
              : ValueKey('quran-flow+$start'),
          lines: visual.sublist(
            start,
            math.min(start + _linesPerChunk, visual.length),
          ),
          first: start,
          style: style,
          scaler: scaler,
          maxWidth: maxWidth,
          units: units.sublist(
            start,
            math.min(start + _linesPerChunk, units.length),
          ),
        ),
      ),
  ];
}

/// Ce que l’appui long copie pour chaque groupe de mots des lignes [visual] :
/// le verset entier auquel il appartient, ou tout le bloc quand ses lignes
/// n’ont pas de numéro (un doua d’un seul tenant).
///
/// Un verset coupé sur deux lignes ne porte son numéro qu’à la fin : les
/// mots qui le précèdent appartiennent au prochain numéro rencontré.
@visibleForTesting
List<List<CopyUnit?>> quranRunUnits({
  required List<({String text, int? number})> lines,
  required List<({List<({String text, int? number})> runs, bool fill})> visual,
}) {
  final verses = <int, String>{
    for (final line in lines)
      if (line.number != null) line.number!: line.text,
  };
  final whole = verses.isEmpty
      ? lines.map((line) => line.text).join('\n').trim()
      : '';
  final units = [
    for (final line in visual) List<CopyUnit?>.filled(line.runs.length, null),
  ];
  int? next;
  for (var i = visual.length - 1; i >= 0; i--) {
    final runs = visual[i].runs;
    for (var j = runs.length - 1; j >= 0; j--) {
      next = runs[j].number ?? next;
      final verse = next == null ? null : verses[next];
      if (verse != null) {
        units[i][j] = CopyUnit(text: verse, label: 'ce verset');
      } else if (whole.isNotEmpty) {
        units[i][j] = CopyUnit(text: whole, label: 'ce paragraphe');
      }
    }
  }
  return units;
}

typedef _VisualLine = ({List<({String text, int? number})> runs, bool fill});

/// Coupures déjà calculées : reconstruire l’écran (favori, réglage de
/// taille, retour sur la lecture) ne remesure pas tout le texte.
final _quranLineCache = <Object, List<_VisualLine>>{};

List<_VisualLine> _cachedQuranLines(
  List<_Line> lines,
  TextStyle style,
  TextScaler scaler,
  double maxWidth,
) {
  final key = (
    lines.map((line) => '${line.number}\u0001${line.text}').join('\n'),
    _metricsKey(style, scaler),
    maxWidth,
  );
  final known = _quranLineCache.remove(key);
  if (known != null) return _quranLineCache[key] = known;
  final visual = layoutQuranLines(
    verses: [for (final line in lines) (text: line.text, number: line.number)],
    style: style,
    scaler: scaler,
    maxWidth: maxWidth,
  );
  if (_quranLineCache.length >= 12) {
    _quranLineCache.remove(_quranLineCache.keys.first);
  }
  return _quranLineCache[key] = visual;
}

/// Ce qui change la largeur d’un mot : police, taille, interligne et échelle
/// de texte du système. Le gras dessiné par-dessus n’en change pas.
String _metricsKey(TextStyle style, TextScaler scaler) =>
    '${style.fontFamily}|${style.fontSize}|${style.height}|'
    '${style.fontWeight?.value}|${style.letterSpacing}|${style.wordSpacing}|'
    '${scaler.scale(100)}';

class _BasmalaLine extends StatelessWidget {
  const _BasmalaLine({
    required this.text,
    required this.style,
    required this.scaler,
  });

  final String text;
  final TextStyle style;
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) {
    final fontSize = style.fontSize ?? 28;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          constraints.maxWidth,
          _measureQuran(text, style, scaler) + 4,
        );
        return SizedBox(
          width: constraints.maxWidth,
          height: fontSize * (style.height ?? 1),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                text,
                key: const Key('quran-basmala'),
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: style,
                textScaler: scaler,
              ),
              Positioned(
                bottom: fontSize * 0.28,
                child: SizedBox(
                  width: width,
                  height: 1,
                  child: ColoredBox(color: context.site.rule),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _QuranFlow extends StatelessWidget {
  const _QuranFlow({
    required this.lines,
    required this.style,
    required this.scaler,
  });

  final List<_Line> lines;
  final TextStyle style;
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        return _QuranLines(
          key: const Key('quran-flow'),
          lines: _cachedQuranLines(lines, style, scaler, maxWidth),
          first: 0,
          style: style,
          scaler: scaler,
          maxWidth: maxWidth,
        );
      },
    );
  }
}

/// Lignes déjà coupées, numérotées à partir de [first].
class _QuranLines extends StatelessWidget {
  const _QuranLines({
    super.key,
    required this.lines,
    required this.first,
    required this.style,
    required this.scaler,
    required this.maxWidth,
    this.units = const [],
  });

  final List<_VisualLine> lines;
  final int first;
  final TextStyle style;
  final TextScaler scaler;
  final double maxWidth;

  /// Pour chaque ligne, ce que l’appui long copie sur chacun de ses groupes
  /// de mots (voir [quranRunUnits]).
  final List<List<CopyUnit?>> units;

  @override
  Widget build(BuildContext context) {
    final visual = lines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visual.length; i++)
          _QuranVisualLine(
            runs: visual[i].runs,
            fill: visual[i].fill,
            style: style,
            scaler: scaler,
            maxWidth: maxWidth,
            index: first + i,
            units: i < units.length ? units[i] : const [],
          ),
      ],
    );
  }
}

class _QuranVisualLine extends StatelessWidget {
  const _QuranVisualLine({
    required this.runs,
    required this.fill,
    required this.style,
    required this.scaler,
    required this.maxWidth,
    required this.index,
    this.units = const [],
  });

  final List<({String text, int? number})> runs;
  final bool fill;
  final TextStyle style;
  final TextScaler scaler;
  final double maxWidth;
  final int index;
  final List<CopyUnit?> units;

  /// [child] fait partie du groupe de mots [run] : l’appui long copie son
  /// verset.
  Widget _copyable(int run, Widget child) {
    final unit = run < units.length ? units[run] : null;
    if (unit == null) return child;
    return copyUnit(text: unit.text, label: unit.label, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = style.fontSize ?? 28;
    final natural = _runsWidth(runs, style, scaler);
    final content = math.min(maxWidth, natural);
    final justified = fill ? _justifiedGlyphs() : null;
    return SizedBox(
      width: maxWidth,
      height: fontSize * (style.height ?? 1),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: justified == null
                ? _packedRow()
                : SizedBox(
                    width: maxWidth,
                    child: Row(
                      key: ValueKey('quran-line-$index'),
                      textDirection: TextDirection.rtl,
                      mainAxisAlignment: justified.length > 1
                          ? MainAxisAlignment.spaceBetween
                          : MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: justified,
                    ),
                  ),
          ),
          Positioned(
            right: 0,
            bottom: fontSize * 0.28,
            child: SizedBox(
              key: ValueKey('quran-rule-$index'),
              width: fill ? maxWidth : content,
              height: 1,
              child: ColoredBox(color: context.site.rule),
            ),
          ),
        ],
      ),
    );
  }

  /// Verset incomplet : les mots restent groupés à droite.
  Widget _packedRow() {
    return Row(
      textDirection: TextDirection.rtl,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < runs.length; i++) ...[
          if (i > 0) SizedBox(width: _measureQuran(' ', style, scaler)),
          if (runs[i].text.isNotEmpty)
            _copyable(i, _arabicWord(runs[i].text, number: runs[i].number)),
          if (runs[i].number != null) _copyable(i, _badge(runs[i].number!)),
        ],
      ],
    );
  }

  /// Ligne coupée : les mots, allongés de tatwîls, vont jusqu’au bord gauche.
  List<Widget> _justifiedGlyphs() {
    final runWords = [for (final run in runs) quranGlyphWords(run.text)];
    final allWords = [for (final words in runWords) ...words];
    // Largeur des mots tels qu’ils sont posés, séparés par l’espace normal :
    // le blanc qui reste est comblé en allongeant les liaisons des lettres,
    // et un petit reste se répartit entre les mots. Une marge de 2 px évite
    // qu’un arrondi fasse déborder la ligne.
    var natural = 0.0;
    var glyphCount = 0;
    for (final (index, run) in runs.indexed) {
      for (final word in runWords[index]) {
        natural += _measureQuran(word, style, scaler);
        glyphCount++;
      }
      final number = run.number;
      if (number != null) {
        natural += 4 + _badgeDiameter(style, number);
        if (runWords[index].isEmpty) glyphCount++;
      }
    }
    if (glyphCount > 1) {
      natural += (glyphCount - 1) * _measureQuran(' ', style, scaler);
    }
    final stretched = _withKashidas(
      allWords,
      math.max(0, maxWidth - natural - 2),
    );
    var next = 0;
    final glyphs = <Widget>[];
    for (final (index, run) in runs.indexed) {
      final words = [
        for (var i = 0; i < runWords[index].length; i++) stretched[next++],
      ];
      for (var i = 0; i < words.length; i++) {
        final last = i == words.length - 1;
        final word = _arabicWord(words[i], number: last ? run.number : null);
        if (!last || run.number == null) {
          glyphs.add(_copyable(index, word));
          continue;
        }
        glyphs.add(
          _copyable(
            index,
            Row(
              textDirection: TextDirection.rtl,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [word, _badge(run.number!)],
            ),
          ),
        );
      }
      if (words.isEmpty && run.number != null) {
        glyphs.add(_copyable(index, _badge(run.number!)));
      }
    }
    return glyphs;
  }

  /// Allonge [words] de tatwîls, une à la fois et mot après mot, tant que la
  /// ligne grandit de moins de [extra] pixels. Chaque mot est remesuré : une
  /// tatwîl peut changer la forme des lettres voisines.
  List<String> _withKashidas(List<String> words, double extra) {
    final result = [...words];
    final slots = [for (final word in words) kashidaSlots(word)];
    final counts = [for (final s in slots) List.filled(s.length, 0)];
    final closed = [for (final s in slots) List.filled(s.length, false)];
    final widths = [
      for (final word in words) _measureQuran(word, style, scaler),
    ];
    var left = extra;
    var grew = true;
    while (grew && left > 0) {
      grew = false;
      for (var w = 0; w < words.length && left > 0; w++) {
        var slot = -1;
        for (var j = 0; j < slots[w].length; j++) {
          if (!closed[w][j] && counts[w][j] < kMaxKashidas) {
            slot = j;
            break;
          }
        }
        if (slot < 0) continue;
        counts[w][slot]++;
        final candidate = insertKashidas(words[w], slots[w], counts[w]);
        final width = _measureQuran(candidate, style, scaler);
        final grow = width - widths[w];
        if (grow <= 0 || grow > left) {
          // Liaison inutilisable ou trop large pour le reste : on la ferme.
          counts[w][slot]--;
          closed[w][slot] = true;
          continue;
        }
        result[w] = candidate;
        widths[w] = width;
        left -= grow;
        grew = true;
      }
    }
    return result;
  }

  Widget _arabicWord(String text, {int? number}) {
    final span = quranSpan(text, style);
    if (span.children != null) {
      return Text.rich(
        span,
        key: number == null ? null : ValueKey('ayah-word-$number'),
        softWrap: false,
        textAlign: TextAlign.right,
        textDirection: TextDirection.rtl,
        textWidthBasis: TextWidthBasis.longestLine,
      );
    }
    return Text(
      text,
      key: number == null ? null : ValueKey('ayah-word-$number'),
      softWrap: false,
      textAlign: TextAlign.right,
      textDirection: TextDirection.rtl,
      textWidthBasis: TextWidthBasis.longestLine,
      style: style,
    );
  }

  Widget _badge(int number) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4),
      child: _AyahBadge(
        number: number,
        diameter: _badgeDiameter(style, number),
      ),
    );
  }
}

/// Marge gardée au bout d’une ligne d’arabe avant de couper : le rendu réel
/// est un peu plus large que la mesure. Plus elle est grande, plus il reste de
/// blanc à répartir entre les mots d’une ligne justifiée.
const double _quranLineMargin = 12;

/// Tatwîls au plus dans une même liaison, pour qu’un mot ne s’étire pas trop :
/// au-delà, on passe à la liaison suivante du mot, puis aux autres mots.
const int kMaxKashidas = 3;

const String _tatweel = 'ـ';

/// Lettres qui se lient à la lettre suivante (formes initiale et médiane).
final Set<int> _joinsNext = {
  ...'بتثجحخسشصضطظعغفقكلمنهيىئـٮٯڡکگںھہیپچٹۂېڤڭ'.codeUnits,
};

/// Lettres qui se lient à la précédente sans se lier à la suivante.
final Set<int> _joinsPrevious = {...'اأإآٱٲٳؤةدذرزوۃےۓڈڑژۀۆۇۈۉۊۋۏ'.codeUnits};

const Set<int> _alifs = {
  0x0622,
  0x0623,
  0x0625,
  0x0627,
  0x0671,
  0x0672,
  0x0673,
};

/// Signes posés sur une lettre : harakat, shadda, sukun, petits signes du
/// Coran. Une tatwîl se place après eux pour qu’ils restent sur leur lettre.
bool _isArabicMark(int c) =>
    (c >= 0x0610 && c <= 0x061A) ||
    (c >= 0x064B && c <= 0x065F) ||
    c == 0x0670 ||
    (c >= 0x06D6 && c <= 0x06DC) ||
    (c >= 0x06DF && c <= 0x06E4) ||
    c == 0x06E7 ||
    c == 0x06E8 ||
    (c >= 0x06EA && c <= 0x06ED);

/// Mots d’une ligne justifiée, chacun posé à part. Un signe écrit seul entre
/// deux espaces, comme le signe d’arrêt « ؕ » après « عَمَلًا », reste collé
/// au mot d’avant : posé seul, sans lettre pour le porter, il n’est pas dessiné.
@visibleForTesting
List<String> quranGlyphWords(String text) {
  final words = <String>[];
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    if (words.isNotEmpty && word.codeUnits.every(_isArabicMark)) {
      words.last = '${words.last} $word';
    } else {
      words.add(word);
    }
  }
  return words;
}

/// Endroits de [word] où une tatwîl peut allonger la liaison entre deux
/// lettres, de la fin du mot vers son début (« بِسْـمِ » plutôt que
/// « بِـسْمِ »). Les lam-alif et le nom « الله » gardent leur ligature.
@visibleForTesting
List<int> kashidaSlots(String word) {
  final units = word.codeUnits;
  final letters = <({int letter, int end})>[];
  var i = 0;
  while (i < units.length) {
    final letter = units[i++];
    while (i < units.length && _isArabicMark(units[i])) {
      i++;
    }
    letters.add((letter: letter, end: i));
  }
  final slots = <int>[];
  for (var k = letters.length - 2; k >= 0; k--) {
    final here = letters[k].letter;
    final next = letters[k + 1].letter;
    if (!_joinsNext.contains(here)) continue;
    if (!_joinsNext.contains(next) && !_joinsPrevious.contains(next)) continue;
    // Une tatwîl déjà écrite porte souvent un signe (« ٱلرَّحْمَـٰنِ ») ou
    // fait partie de « ٱللَّـهِ » : on ne l’allonge pas.
    if (here == 0x0640 || next == 0x0640) continue;
    if (here == 0x0644 &&
        (_alifs.contains(next) || next == 0x0644 || next == 0x0647)) {
      continue;
    }
    slots.add(letters[k].end);
  }
  return slots;
}

/// [word] avec `counts[j]` tatwîls insérées à la position `slots[j]`.
@visibleForTesting
String insertKashidas(String word, List<int> slots, List<int> counts) {
  final add = <int, int>{
    for (var j = 0; j < slots.length; j++)
      if (counts[j] > 0) slots[j]: counts[j],
  };
  if (add.isEmpty) return word;
  final out = StringBuffer();
  for (var i = 0; i <= word.length; i++) {
    final n = add[i];
    if (n != null) out.write(_tatweel * n);
    if (i < word.length) out.writeCharCode(word.codeUnitAt(i));
  }
  return out.toString();
}

@visibleForTesting
List<({List<({String text, int? number})> runs, bool fill})> layoutQuranLines({
  required List<({String text, int? number})> verses,
  required TextStyle style,
  required TextScaler scaler,
  required double maxWidth,
}) {
  final lines = <({List<({String text, int? number})> runs, bool fill})>[];
  final pending = <({String? text, int? number})>[];
  var used = 0.0;
  final gap = _measureQuran(' ', style, scaler);

  void flush({required bool wrapped}) {
    if (pending.isEmpty) return;
    final runs = <({String text, int? number})>[];
    final words = <String>[];
    void push(int? number) {
      if (words.isEmpty && number == null) return;
      runs.add((text: words.join(' '), number: number));
      words.clear();
    }

    for (final token in pending) {
      if (token.number == null) {
        words.add(token.text!);
      } else {
        push(token.number);
      }
    }
    push(null);
    lines.add((runs: runs, fill: wrapped || used >= maxWidth - 1));
    pending.clear();
    used = 0;
  }

  for (final verse in verses) {
    // Mêmes mots que ceux posés à l’écran : un signe d’arrêt reste avec son
    // mot, mesuré avec lui, et ne commence jamais une ligne.
    final parts = quranGlyphWords(verse.text);
    if (parts.isEmpty) continue;
    final badge = verse.number == null
        ? 0.0
        : 4 + _badgeDiameter(style, verse.number!);
    for (var i = 0; i < parts.length; i++) {
      final last = i == parts.length - 1;
      final width = _measureQuran(parts[i], style, scaler);
      final needed = width + (last ? badge : 0);
      final space = pending.isEmpty ? 0.0 : gap;
      // Le rendu réel est un peu plus large que la mesure : on coupe avant.
      if (pending.isNotEmpty &&
          used + space + needed + _quranLineMargin > maxWidth) {
        flush(wrapped: true);
      }
      if (pending.isNotEmpty) used += gap;
      pending.add((text: parts[i], number: null));
      used += width;
      if (last && verse.number != null) {
        pending.add((text: null, number: verse.number));
        used += badge;
      }
    }
  }
  if (pending.isNotEmpty) flush(wrapped: false);
  return lines;
}

double _runsWidth(
  List<({String text, int? number})> runs,
  TextStyle style,
  TextScaler scaler,
) {
  final gap = _measureQuran(' ', style, scaler);
  var width = 0.0;
  for (var i = 0; i < runs.length; i++) {
    if (i > 0) width += gap;
    // Somme des mots déjà mesurés pour couper les lignes : mesurer la ligne
    // entière remettrait en forme tous ses mots à chaque ligne affichée.
    final words = runs[i].text.split(' ').where((word) => word.isNotEmpty);
    var first = true;
    for (final word in words) {
      if (!first) width += gap;
      width += _measureQuran(word, style, scaler);
      first = false;
    }
    final number = runs[i].number;
    if (number != null) width += 4 + _badgeDiameter(style, number);
  }
  return width;
}

/// Largeurs déjà mesurées. Un doua répète beaucoup de mots, et chaque mesure
/// met en forme le mot entier : la seconde fois, elle ne coûte plus rien.
final _quranWidths = <String, double>{};

double _measureQuran(String text, TextStyle style, TextScaler scaler) {
  final key = '${_metricsKey(style, scaler)}\u0001$text';
  final known = _quranWidths[key];
  if (known != null) return known;
  if (_quranWidths.length >= 20000) _quranWidths.clear();
  return _quranWidths[key] = _layoutQuranWidth(text, style, scaler);
}

/// Signes qu’Alvi dessine comme des lettres, avec une largeur, au lieu de les
/// poser sur la lettre : le petit noun (U+06E8) du noun qutni laissait un trou
/// et détachait l’alif dans « اۨلَّذِىۡ ». Ils sont pris dans l’IndoPak, où ce
/// sont de vrais signes. Le petit noun suit toujours un alif, qui ne se lie
/// pas à la lettre suivante : changer de police à cet endroit ne coupe aucune
/// liaison.
const Set<int> _alviMarksFromIndopak = {0x06E8};

/// [text] dans [style], avec les signes mal dessinés par Alvi pris dans
/// l’IndoPak. Sans eux, un simple [TextSpan] sans enfants.
@visibleForTesting
TextSpan quranSpan(String text, TextStyle style) {
  if (style.fontFamily != 'Alvi' ||
      !text.codeUnits.any(_alviMarksFromIndopak.contains)) {
    return TextSpan(text: text, style: style);
  }
  final indopak = style.copyWith(fontFamily: 'Indopak');
  final children = <TextSpan>[];
  final run = StringBuffer();
  for (final unit in text.codeUnits) {
    if (_alviMarksFromIndopak.contains(unit)) {
      if (run.isNotEmpty) children.add(TextSpan(text: run.toString()));
      run.clear();
      children.add(TextSpan(text: String.fromCharCode(unit), style: indopak));
    } else {
      run.writeCharCode(unit);
    }
  }
  if (run.isNotEmpty) children.add(TextSpan(text: run.toString()));
  return TextSpan(style: style, children: children);
}

double _layoutQuranWidth(String text, TextStyle style, TextScaler scaler) {
  final painter = TextPainter(
    text: quranSpan(text, style),
    textDirection: TextDirection.rtl,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

bool _isBasmala(String text) {
  final compact = text.replaceAll(
    RegExp(
      r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640\u200C\u200D\s\uE000-\uF8FF]',
    ),
    '',
  );
  return compact.startsWith('بسم') && compact.length <= 24;
}

double _badgeDiameter(TextStyle style, int number) {
  final digits = '$number'.length;
  return ((style.fontSize ?? 28) * (digits >= 3 ? 1.4 : 0.9)).clamp(26.0, 64.0);
}

/// Étend le trait à tous les glyphes de la ligne, y compris le médaillon.
@visibleForTesting
({double left, double right}) quranRuleEdges({
  required double metricLeft,
  required double metricWidth,
  required double lineTop,
  required double lineBottom,
  required List<TextBox> boxes,
}) {
  var left = metricLeft;
  var right = metricLeft + math.max(0, metricWidth);
  for (final box in boxes) {
    final mid = (box.top + box.bottom) / 2;
    if (mid < lineTop - 1 || mid >= lineBottom + 1) continue;
    if (box.right - box.left < 0.5) continue;
    left = math.min(left, box.left);
    right = math.max(right, box.right);
  }
  return (left: left, right: right);
}

class _AyahBadge extends StatelessWidget {
  const _AyahBadge({
    required this.number,
    required this.diameter,
    this.western = false,
  });

  final int number;
  final double diameter;
  final bool western;

  @override
  Widget build(BuildContext context) {
    final label = western ? '$number' : _indoDigits(number);
    final digits = '$number'.length;
    final fontSize =
        diameter *
        (digits >= 3
            ? 0.34
            : digits == 2
            ? (western ? 0.46 : 0.78)
            : (western ? 0.58 : 0.92));
    final style = western
        ? siteText(
            color: _ayahGold,
            fontSize: fontSize,
            lineHeight: fontSize,
            weight: FontWeight.w700,
          )
        : TextStyle(
            fontFamily: 'Indopak',
            fontFamilyFallback: const [
              'Noto Naskh Arabic',
              'Noto Sans Arabic',
              'Traditional Arabic',
              'Arial',
            ],
            color: _ayahGold,
            fontSize: fontSize,
            height: 1,
          );
    return Semantics(
      label: 'Verset $number',
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: CustomPaint(
          painter: const _OctagonPainter(),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}

class _OctagonPainter extends CustomPainter {
  const _OctagonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = _ayahGold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(_path(size, 1.4), stroke);
    canvas.drawPath(_path(size, size.shortestSide * 0.14), stroke);
  }

  Path _path(Size size, double inset) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - inset;
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final angle = -math.pi / 2 + i * math.pi / 4;
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant _OctagonPainter oldDelegate) => false;
}
