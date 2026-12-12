import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perles_divines/core/store.dart';
import 'package:perles_divines/features/catalog/text_screen.dart';
import 'package:perles_divines/features/duas/dua.dart';
import 'package:perles_divines/features/player/audio_card.dart';
import 'package:perles_divines/features/reader/original_page.dart';
import 'package:perles_divines/ui/site.dart';

void main() {
  test('une ligne coupée est soulignée sur toute la largeur', () {
    const style = TextStyle(fontSize: 28, height: 2.06);
    final lines = layoutQuranLines(
      verses: [
        (text: List.filled(24, 'كلمة').join(' '), number: 72),
        (text: 'قصير', number: 73),
      ],
      style: style,
      scaler: TextScaler.noScaling,
      maxWidth: 180,
    );
    expect(lines.first.fill, isTrue);
    expect(lines.last.fill, isFalse);
    expect(lines.last.runs.any((run) => run.number == 73), isTrue);
  });

  test('les liaisons allongeables vont de la fin du mot vers son début', () {
    // ب et س se lient à la lettre suivante ; la tatwîl se place après
    // leurs signes, qui restent sur leur lettre.
    expect(kashidaSlots('بِسْمِ'), [4, 2]);
    expect(insertKashidas('بِسْمِ', [4, 2], [2, 0]), 'بِسْــمِ');
    expect(insertKashidas('بِسْمِ', [4, 2], [1, 1]), 'بِـسْـمِ');
    // Un alif se lie à la lettre d’avant, jamais à celle d’après.
    expect(kashidaSlots('قَالَ'), [2]);
    // Lettres qui ne se lient pas à la suivante : rien à allonger.
    expect(kashidaSlots('دَارٌ'), isEmpty);
    // Les ligatures lam-alif et « الله » restent entières.
    expect(kashidaSlots('لَا'), isEmpty);
    expect(kashidaSlots('اللّٰهِ'), isEmpty);
    // Un signe d’arrêt écrit seul reste collé au mot d’avant.
    expect(quranGlyphWords('اَحۡسَنُ عَمَلًا ؕ وَهُوَ'), [
      'اَحۡسَنُ',
      'عَمَلًا ؕ',
      'وَهُوَ',
    ]);
    // Une tatwîl déjà écrite dans le texte n’est pas allongée.
    expect(kashidaSlots('ٱللَّـهِ'), isEmpty);
    expect(kashidaSlots('ٱلرَّحْمَـٰنِ'), [7, 2]);
  });

  test('l’appui long copie le verset entier, même coupé sur deux lignes', () {
    final units = quranRunUnits(
      lines: [(text: 'أ ب', number: 1), (text: 'ج د', number: 2)],
      visual: [
        (
          runs: [(text: 'أ ب', number: 1), (text: 'ج', number: null)],
          fill: true,
        ),
        (runs: [(text: 'د', number: 2)], fill: false),
      ],
    );
    expect(units[0][0]!.text, 'أ ب');
    expect(units[0][0]!.label, 'ce verset');
    expect(units[0][1]!.text, 'ج د');
    expect(units[1][0]!.text, 'ج د');
  });

  test('un doua sans numéros se copie en entier', () {
    final units = quranRunUnits(
      lines: [(text: 'أ ب ج', number: null)],
      visual: [
        (runs: [(text: 'أ ب', number: null)], fill: true),
        (runs: [(text: 'ج', number: null)], fill: false),
      ],
    );
    expect(units[0][0]!.text, 'أ ب ج');
    expect(units[1][0]!.label, 'ce paragraphe');
  });

  test('le petit noun est pris dans l’IndoPak quand le texte est en Alvi', () {
    const alvi = TextStyle(fontFamily: 'Alvi', fontSize: 28);
    final span = quranSpan('اۨلَّذِىۡ', alvi);
    expect(span.children, hasLength(3));
    expect((span.children![0] as TextSpan).text, 'ا');
    final noon = span.children![1] as TextSpan;
    expect(noon.text, 'ۨ');
    expect(noon.style!.fontFamily, 'Indopak');
    expect((span.children![2] as TextSpan).text, 'لَّذِىۡ');
    expect(span.toPlainText(), 'اۨلَّذِىۡ');
    // Sans petit noun, ou en IndoPak, le mot reste un seul morceau.
    expect(quranSpan('الَّذِىۡ', alvi).children, isNull);
    expect(
      quranSpan('اۨلَّذِىۡ', alvi.copyWith(fontFamily: 'Indopak')).children,
      isNull,
    );
  });

  test('deux versets courts restent sur la même ligne', () {
    const style = TextStyle(fontSize: 28, height: 2.06);
    final lines = layoutQuranLines(
      verses: [(text: 'عِينٌ', number: 22), (text: 'كَأَمْثَالِ', number: 23)],
      style: style,
      scaler: TextScaler.noScaling,
      maxWidth: 420,
    );
    expect(lines, hasLength(1));
    expect(lines.single.fill, isFalse);
    expect(lines.single.runs.map((run) => run.number).toList(), [22, 23]);
  });

  test('un signe d’arrêt ne commence jamais une ligne', () {
    const style = TextStyle(fontSize: 40, height: 2.06);
    final lines = layoutQuranLines(
      verses: [(text: List.filled(30, 'لَهَا ؕ').join(' '), number: 256)],
      style: style,
      scaler: TextScaler.noScaling,
      maxWidth: 300,
    );
    expect(lines.length, greaterThan(1));
    for (final line in lines) {
      final text = line.runs.first.text;
      expect(text.startsWith('ؕ'), isFalse, reason: text);
      expect(text.endsWith('لَهَا'), isFalse, reason: text);
    }
  });

  test('le trait arabe couvre les glyphes au-delà de la métrique', () {
    final edges = quranRuleEdges(
      metricLeft: 180,
      metricWidth: 90,
      lineTop: 0,
      lineBottom: 40,
      boxes: [
        TextBox.fromLTRBD(180, 2, 270, 36, TextDirection.rtl),
        TextBox.fromLTRBD(12, 4, 70, 38, TextDirection.rtl),
        TextBox.fromLTRBD(0, 80, 40, 100, TextDirection.rtl),
      ],
    );
    expect(edges.left, 12);
    expect(edges.right, 270);
  });

  test('les pages d’origine suivent les cinq tailles de texte', () {
    // Petit, Normal, Grand, Très grand, Énorme : le texte de la page grossit
    // avec A+ comme la traduction, sur Android comme sur iOS.
    expect(
      [
        16.0,
        18.0,
        22.0,
        26.0,
        30.0,
      ].map((size) => (pageTextScale(size) * 100).round()).toList(),
      [89, 100, 122, 144, 167],
    );
  });

  test('le chronomètre de lecture reste lisible', () {
    expect(formatPlaybackClock(Duration.zero), '0:00');
    expect(
      formatPlaybackClock(const Duration(minutes: 9, seconds: 16)),
      '9:16',
    );
    expect(formatPlaybackClock(const Duration(seconds: -3)), '0:00');
  });

  testWidgets('l’écran de texte a les trois onglets sans second lecteur', (
    tester,
  ) async {
    const item = DevotionalText(
      id: 'ziyarat-1',
      kind: DevotionalKind.ziyarat,
      title: 'Ziyarat e Aale Yasin',
      arabic: 'بِسْمِ اللّٰهِ',
      translation: 'Au nom d’Allàh, le Tout Miséricordieux.',
      transliteration: 'BISMILLAHIR RAHMANIR RAHEEM',
      references: [],
      audioIds: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Arabe'), findsOneWidget);
    expect(find.text('Traduction'), findsOneWidget);
    expect(find.text('Phonétique'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    expect(find.text('بِسْمِ اللّٰهِ'), findsOneWidget);
    expect(find.text('Au nom d’Allàh, le Tout Miséricordieux.'), findsNothing);

    await tester.tap(find.text('Traduction'));
    await tester.pumpAndSettle();
    expect(
      find.text('Au nom d’Allàh, le Tout Miséricordieux.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Phonétique'));
    await tester.pumpAndSettle();
    // La phonétique en majuscules d’une ziyarat s’affiche en minuscules.
    expect(find.text('Bismillahir rahmanir raheem'), findsOneWidget);

    await tester.tap(find.text('Arabe'));
    await tester.pumpAndSettle();
    // L’arabe de la ziyarat s’ouvre sur sa basmala, centrée comme celle des
    // sourates.
    final arabic = tester.widget<Text>(find.text('بِسْمِ اللّٰهِ'));
    expect(arabic.key, const Key('quran-basmala'));
    expect(arabic.textAlign, TextAlign.center);
    expect(arabic.textDirection, TextDirection.rtl);
    expect(arabic.style!.height, lessThan(2.2));
    expect(arabic.style!.fontFamily, 'Alvi');
    // Les signes propres à l’IndoPak, qu’Alvi n’a pas, sont pris dans l’IndoPak.
    expect(arabic.style!.fontFamilyFallback!.first, 'Indopak');
    expect(find.byIcon(Icons.settings), findsNothing);

    // Sans audio associé, l’en-tête ne propose pas de lecture.
    expect(find.byTooltip('Lire'), findsNothing);
    expect(find.byKey(const Key('text-size-bar')), findsNothing);
  });

  testWidgets('l’étoile se remplit quand le favori arrive après l’ouverture', (
    tester,
  ) async {
    const item = DevotionalText(
      id: 'ghofaylah',
      kind: DevotionalKind.namaz,
      title: 'Namaz-e-Ghofaylah',
      arabic: 'بِسْمِ اللّٰهِ',
      translation: '',
      transliteration: '',
      references: [],
      audioIds: [],
    );
    var favorite = false;
    Future<void> show() {
      return tester.pumpWidget(
        MaterialApp(
          home: TextScreen(
            item: item,
            favorite: favorite,
            onFavorite: () async {},
          ),
        ),
      );
    }

    await show();
    await tester.pump();
    expect(find.byTooltip('Ajouter aux favoris'), findsOneWidget);

    favorite = true;
    await show();
    await tester.pump();
    expect(find.byTooltip('Retirer des favoris'), findsOneWidget);
    expect(
      tester
          .widgetList<Icon>(find.byIcon(Icons.star_rounded))
          .map((icon) => icon.color),
      [siteButtonText],
    );
  });

  testWidgets(
    'les onglets ne laissent pas de bande blanche au-dessus du lecteur',
    (tester) async {
      const item = DevotionalText(
        id: 'ziyarat-1',
        kind: DevotionalKind.ziyarat,
        title: 'Ziyarat e Aale Yasin',
        arabic: 'بِسْمِ اللّٰهِ',
        translation: 'Au nom d’Allàh, le Tout Miséricordieux.',
        transliteration: 'BISMILLAHIR RAHMANIR RAHEEM',
        references: [],
        audioIds: [],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(bottom: 48)),
            child: TextScreen(
              item: item,
              favorite: false,
              onFavorite: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SiteTextTabs)).height, 44);
    },
  );

  testWidgets(
    'une sourate montre le numéro de chaque verset et mémorise la taille',
    (tester) async {
      const verse1 = 'اِذَا وَقَعَتِ الْوَاقِعَةُ';
      const verse2 = 'لَيْسَ لِوَقْعَتِهَا كَاذِبَةٌ';
      const item = DevotionalText(
        id: 'quran-56',
        kind: DevotionalKind.quran,
        title: "Sourate al-Wâqi'ah (56)",
        arabic: 'بِسْمِ اللّٰهِ\n\nاِذَا وَقَعَتِ الْوَاقِعَةُ ﴿١﴾\nلَيْسَ لِوَقْعَتِهَا كَاذِبَةٌ ﴿٢﴾',
        translation: 'Quand l’événement arrivera.\n\nInfos sur la sourate\n\nLieu de révélation:\n\nLa Mecque',
        transliteration: 'Bismillaah\n\nIzaa waqa\nLaisa liwaq',
        references: [],
        audioIds: [],
      );
      final store = AppStore(NativeDatabase.memory());
      addTearDown(store.close);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: TextScreen(
            item: item,
            favorite: false,
            onFavorite: () async {},
            store: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quand l’événement arrivera.'), findsNothing);
      final basmala = tester.widget<Text>(
        find.byKey(const Key('quran-basmala')),
      );
      expect(_quranPlain(basmala), 'بِسْمِ اللّٰهِ');
      expect(basmala.textAlign, TextAlign.center);
      expect(basmala.textDirection, TextDirection.rtl);
      final flow = _flowText(tester);
      final plain = _flowPlain(tester);
      expect(plain.startsWith(verse1), isTrue);
      expect(plain.contains('بِسْمِ'), isFalse);
      expect(plain.contains(verse1), isTrue);
      expect(plain.contains(verse2), isTrue);
      expect(plain.contains('﴿'), isFalse);
      expect(flow.textAlign, TextAlign.right);
      expect(flow.textDirection, TextDirection.rtl);
      expect(flow.textWidthBasis, TextWidthBasis.longestLine);
      expect(flow.maxLines, isNull);
      expect(flow.style!.fontFamily, 'Alvi');
      expect(flow.style!.height, 2.06);
      // Aucun espacement des lettres hérité du thème : l’affichage reste
      // aussi large que la mesure qui remplit les lignes.
      expect(flow.style!.letterSpacing, 0);
      expect(flow.style!.decoration, isNot(TextDecoration.underline));
      expect(find.text('\u06F1'), findsOneWidget);
      expect(find.text('\u06F2'), findsOneWidget);
      final word = tester.getRect(find.byKey(const ValueKey('ayah-word-1')));
      final number = tester.getRect(find.text('\u06F1'));
      expect(
        (word.center.dy - number.center.dy).abs(),
        lessThan(flow.style!.fontSize!),
      );
      expect(number.center.dx, lessThan(word.center.dx));
      expect(find.text('Infos sur la sourate'), findsOneWidget);
      expect(find.text('La Mecque'), findsNothing);
      await tester.tap(find.text('Infos sur la sourate'));
      await tester.pumpAndSettle();
      expect(find.text('La Mecque'), findsOneWidget);

      final before = _flowText(tester).style!.fontSize;
      expect(before, 28);
      await _openSize(tester);
      await tester.tap(find.text('Plus grand'));
      await tester.pump();
      expect(_flowText(tester).style!.fontSize, 34);

      await tester.tap(find.text('Traduction'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.text('Quand l’événement arrivera.'))
            .style!
            .fontSize,
        22,
      );

      await tester.tap(find.text('Phonétique'));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(_verse('Izaa waqa'), findsOneWidget);
      // Les versets d’une sourate partent de la gauche, sans être centrés.
      expect(
        tester.widget<Text>(_verse('Izaa waqa')).textAlign,
        TextAlign.start,
      );

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      final saved = await store.readState('readingFonts');
      expect(saved['arabic'], 34);
      expect(saved['translation'], 22);
      expect(saved['transliteration'], 22);
      expect(saved['gujarati'], 22);

      await tester.pumpWidget(
        MaterialApp(
          home: TextScreen(
            key: const ValueKey('reopen'),
            item: item,
            favorite: false,
            onFavorite: () async {},
            store: store,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      expect(_flowText(tester).style!.fontSize, 34);
    },
  );

  testWidgets('un numéro à trois chiffres reste entier au début du verset', (
    tester,
  ) async {
    const item = DevotionalText(
      id: 'kursi',
      kind: DevotionalKind.quran,
      title: 'Ayat al-Kursî',
      arabic: 'بِسۡمِ اللهِ\n\nاللّٰهُ ﴿٢٥٥﴾\nلَاۤ ﴿٢٥٦﴾\nاَللّٰهُ ﴿٢٥٧﴾',
      translation: 'Par la grâce.\n\n255. Allàh point de divinité.\n\n256. Nulle contrainte.\n\n257. Allàh est le défenseur.',
      transliteration:
          'Bismillaah\n\nAllahu laaa\nLaaa ikraaha\nAllaahu waliyy',
      references: [],
      audioIds: [],
    );
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('\u06F2\u06F5\u06F5'), findsOneWidget);
    expect(find.text('\u06F2\u06F5\u06F6'), findsOneWidget);
    expect(find.text('\u06F2\u06F5\u06F7'), findsOneWidget);
    final arabicNumber = tester.getSize(find.text('\u06F2\u06F5\u06F5'));
    expect(arabicNumber.height, lessThan(arabicNumber.width));

    await tester.tap(find.text('Phonétique'));
    await tester.pumpAndSettle();
    final number = find.text('255');
    expect(number, findsOneWidget);
    final numberSize = tester.getSize(number);
    expect(numberSize.height, lessThan(numberSize.width));
    _expectBadgeBefore(tester, '255', 'Allahu laaa');

    await tester.tap(find.text('Traduction'));
    await tester.pumpAndSettle();
    expect(find.text('256'), findsOneWidget);
    expect(find.text('257'), findsOneWidget);
    expect(find.textContaining('Nulle contrainte'), findsOneWidget);
    expect(find.textContaining('255.'), findsNothing);
    _expectBadgeBefore(tester, '257', 'le défenseur');
  });

  testWidgets('l’arabe d’un doua est justifié de droite à gauche', (
    tester,
  ) async {
    const first = 'نَادِ عَلِيًّا مَظْهَرَ الْعَجَائِبِ';
    const second = 'تَجِدْهُ عَوْنًا لَكَ فِي النَّوَائِبِ';
    final words = List.filled(40, 'ك').join(' ');
    final item = DevotionalText(
      id: 'dua-naad',
      kind: DevotionalKind.dua,
      title: 'Naad-e-Ali',
      arabic: '$words\n$first\n$second',
      translation: 'Traduction.',
      transliteration: 'Naad',
      references: [],
      audioIds: [],
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();

    final flow = tester.getRect(find.byKey(const Key('quran-flow')));
    final line = tester.getRect(find.byKey(const ValueKey('quran-line-0')));
    expect(line.left, closeTo(flow.left, 1));
    expect(line.right, closeTo(flow.right, 1));
    final word = tester.widget<Text>(find.text('ك').first);
    expect(word.textAlign, TextAlign.right);
    expect(word.textDirection, TextDirection.rtl);
    expect(word.style!.fontFamily, 'Alvi');
    expect(word.style!.decoration, isNot(TextDecoration.underline));
    // Les lignes d’arabe ne sont construites que près de l’écran.
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    for (var i = 0; i < 4; i++) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            _withoutKashidas(widget.data ?? '').contains('نَادِ'),
        skipOffstage: false,
      ),
      findsWidgets,
    );

    await tester.tap(find.text('Traduction'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('Traduction.')).style!.decoration,
      isNot(TextDecoration.underline),
    );
    expect(find.byKey(const Key('quran-flow')), findsNothing);
  });

  group('l’arabe d’un doua commence par la basmala', () {
    const naad = 'نَادِ عَلِيًّا مَظْهَرَ الْعَجَائِبِ';
    const own = 'بِسْمِ ٱللَّهِ ٱلرَّحْمٰنِ ٱلرَّحِيمِ';
    const salawat = 'اَللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَ آلِ مُحَمَّدٍ';

    Future<Finder> pumpArabic(
      WidgetTester tester,
      String arabic, {
      DevotionalKind kind = DevotionalKind.dua,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: TextScreen(
            item: DevotionalText(
              id: 'dua-basmala',
              kind: kind,
              title: 'Doua',
              arabic: arabic,
              translation: 'Traduction.',
              transliteration: 'Phonétique',
              references: const [],
              audioIds: const [],
            ),
            favorite: false,
            onFavorite: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      return find.byKey(const Key('quran-basmala'));
    }

    testWidgets('ajoutée en Alvi quand elle manque', (tester) async {
      final basmala = await pumpArabic(tester, naad);
      final text = tester.widget<Text>(basmala);
      expect(text.data, basmalaText);
      expect(text.style!.fontFamily, 'Alvi');
      expect(text.textAlign, TextAlign.center);
      expect(
        tester.getRect(basmala).bottom,
        lessThan(tester.getRect(find.byKey(const Key('quran-flow'))).top),
      );
    });

    testWidgets('celle du texte prend sa place, sans doublon', (tester) async {
      final basmala = await pumpArabic(tester, '$own\n$naad');
      expect(tester.widget<Text>(basmala).data, own);
      expect(_flowPlain(tester).contains('بِسْمِ'), isFalse);
      expect(_flowPlain(tester).contains(naad), isTrue);
    });

    testWidgets('un texte qui la donne après une salawat garde son ordre', (
      tester,
    ) async {
      expect(await pumpArabic(tester, '$salawat\n$own\n$naad'), findsNothing);
    });

    for (final kind in [DevotionalKind.ziyarat, DevotionalKind.aamal]) {
      testWidgets('un texte ${kind.name} la reçoit aussi', (tester) async {
        final basmala = await pumpArabic(tester, naad, kind: kind);
        expect(tester.widget<Text>(basmala).data, basmalaText);
      });
    }
  });

  test('la basmala précède la première calligraphie d’une page', () {
    const page = OriginalPage(
      title: 'Doua',
      blocks: [
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: 'Titre')],
        ),
        ImageBlock(
          anchors: [],
          name: 'doua.gif',
          intrinsicWidth: 480,
          intrinsicHeight: 600,
        ),
      ],
    );
    final blocks = withLeadingBasmala(page).blocks;
    expect(blocks, hasLength(3));
    final basmala = blocks[1] as ParagraphBlock;
    expect(basmala.text, basmalaText);
    expect(basmala.arabic, isTrue);
    expect(blocks[2], isA<ImageBlock>());
  });

  test('l’introduction d’une page d’origine est retirée à sa place', () {
    const intro =
        'L’Imam Ja’far Sadiq (a.s.) nous a recommandé de réciter cette invocation.\n\nElle est source de miséricorde.';
    const page = OriginalPage(
      title: 'Doua',
      blocks: [
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: 'Doua-e-Hifz-e-Eimaan')],
        ),
        ParagraphBlock(
          anchors: [],
          spans: [
            PageSpan(
              text: 'L’Imam Ja’far Sadiq (a.s.) nous a recommandé\nde réciter cette invocation.',
            ),
          ],
        ),
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: 'Elle est source de miséricorde.')],
        ),
        ImageBlock(
          anchors: [],
          name: 'doua.gif',
          intrinsicWidth: 480,
          intrinsicHeight: 600,
        ),
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: 'Elle est source de miséricorde.')],
        ),
      ],
    );
    final folded = withoutIntroduction(page, intro)!;
    expect(folded.at, 1);
    expect(folded.page.blocks, hasLength(3));
    expect(
      (folded.page.blocks[0] as ParagraphBlock).text,
      'Doua-e-Hifz-e-Eimaan',
    );
    expect(folded.page.blocks[1], isA<ImageBlock>());
    // Après la calligraphie, le texte de la page reste tel quel.
    expect(folded.page.blocks[2], isA<ParagraphBlock>());

    // Un sommaire fait de liens n’est pas une introduction.
    const links = OriginalPage(
      title: 'Ramadhan',
      blocks: [
        ParagraphBlock(
          anchors: [],
          spans: [
            PageSpan(text: 'Doua lors de la rupture du jeûne', link: '#a'),
          ],
        ),
      ],
    );
    expect(
      withoutIntroduction(links, 'Doua lors de la rupture du jeûne'),
      isNull,
    );
    expect(withoutIntroduction(page, ''), isNull);
  });

  testWidgets('l’introduction d’une page d’origine se replie en arabe', (
    tester,
  ) async {
    const intro =
        'Cette invocation est à lire à chaque départ de voyage, avant de partir.';
    const item = DevotionalText(
      id: 'doua-safar-voyage',
      kind: DevotionalKind.dua,
      title: 'Doua-e-Safar',
      arabic: '',
      translation: 'Au nom d’Allàh.',
      transliteration: 'Bismillah',
      introduction: intro,
      pagePath: 'pages/doua-safar-voyage.html',
      references: [],
      audioIds: [],
    );
    const page = OriginalPage(
      title: 'Doua-e-Safar',
      blocks: [
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: 'Doua-e-Safar')],
        ),
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: intro)],
        ),
        ParagraphBlock(
          anchors: [],
          spans: [PageSpan(text: 'Suite de la page.')],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(
          item: item,
          favorite: false,
          onFavorite: () async {},
          originalPage: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Infos sur le doua'), findsOneWidget);
    expect(find.textContaining('départ de voyage'), findsNothing);
    expect(
      tester.getTopLeft(find.textContaining('Doua-e-Safar').last).dy,
      lessThan(tester.getTopLeft(find.text('Infos sur le doua')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Infos sur le doua')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Suite de la page')).dy),
    );
    await tester.tap(find.text('Infos sur le doua'));
    await tester.pumpAndSettle();
    expect(find.text(intro), findsOneWidget);
  });

  testWidgets('l’arabe d’une ziyarat est justifié de droite à gauche', (
    tester,
  ) async {
    const instruction = 'Réciter 100 fois :';
    final words = List.filled(160, 'ك').join(' ');
    final item = DevotionalText(
      id: 'ziyarat-ashura',
      kind: DevotionalKind.ziyarat,
      title: 'Zyaarat-e-Âchourâ',
      arabic: '$words\n\n$instruction\n\nاَلسَّلاَمُ عَلَيْكَ',
      translation: 'Traduction.',
      transliteration: 'assalamu',
      references: [],
      audioIds: [],
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();

    final flow = tester.getRect(find.byKey(const Key('quran-flow')).first);
    final line = tester.getRect(
      find.byKey(const ValueKey('quran-line-0')).first,
    );
    expect(line.left, closeTo(flow.left, 1));
    expect(line.right, closeTo(flow.right, 1));
    final word = tester.widget<Text>(find.text('ك').first);
    expect(word.textAlign, TextAlign.right);
    expect(word.textDirection, TextDirection.rtl);
    expect(word.style!.fontFamily, 'Alvi');

    // Les lignes d’arabe ne sont construites que près de l’écran : la fin
    // du texte n’existe qu’une fois la lecture descendue jusqu’à elle.
    expect(find.text(instruction), findsNothing);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    for (var i = 0; i < 4; i++) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    final caption = tester.widget<Text>(find.text(instruction));
    expect(caption.textAlign, TextAlign.center);
    expect(caption.textDirection, TextDirection.ltr);
    expect(find.text('اَلسَّلاَمُ عَلَيْكَ'), findsOneWidget);
  });

  testWidgets('un long verset garde la même taille et passe à la ligne', (
    tester,
  ) async {
    const short = 'تَنْزِيلَ الْعَزِيزِ الرَّحِيمِ';
    const long =
        'إِنَّمَا تُنْذِرُ مَنِ اتَّبَعَ الذِّكْرَ وَخَشِيَ الرَّحْمَٰنَ بِالْغَيْبِ فَبَشِّرْهُ بِمَغْفِرَةٍ وَأَجْرٍ كَرِيمٍ';
    final item = DevotionalText(
      id: 'quran-long',
      kind: DevotionalKind.quran,
      title: 'Sourate',
      arabic: '$short ﴿٥﴾\n$long ﴿١١﴾',
      translation: 'Traduction.',
      transliteration: 'Translit',
      references: [],
      audioIds: [],
    );
    // Assez haut pour que toutes les lignes, construites à la demande, le soient.
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(_flowPlain(tester), contains(short));
    await _openSize(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Plus grand'));
      await tester.pump();
    }
    final flow = _flowText(tester);
    final plain = _flowPlain(tester);
    expect(flow.style!.fontSize, 46);
    expect(flow.style!.fontFamily, 'Alvi');
    expect(plain, contains(short));
    expect(plain, contains(long));
    expect(
      find.ancestor(
        of: find.byKey(const Key('quran-flow')),
        matching: find.byType(FittedBox),
      ),
      findsNothing,
    );
    expect(
      tester.getSize(find.byKey(const Key('quran-flow'))).height,
      greaterThan(46 * 2.06 * 1.4),
    );
  });

  testWidgets('une ligne pleine atteint le bord gauche', (tester) async {
    final words = List.filled(40, 'ك').join(' ');
    final item = DevotionalText(
      id: 'quran-justify',
      kind: DevotionalKind.quran,
      title: 'Sourate',
      arabic: 'بِسْمِ اللّٰهِ\n\n$words ﴿١﴾\nقصير ﴿٢﴾',
      translation: 'Traduction.',
      transliteration: 'Translit',
      references: [],
      audioIds: [],
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();

    final flow = tester.getRect(find.byKey(const Key('quran-flow')));
    final line = tester.getRect(find.byKey(const ValueKey('quran-line-0')));
    expect(line.left, closeTo(flow.left, 1));
    expect(line.right, closeTo(flow.right, 1));

    final render = tester.renderObject<RenderFlex>(
      find.byKey(const ValueKey('quran-line-0')),
    );
    final boxes = <RenderBox>[];
    render.visitChildren((child) => boxes.add(child as RenderBox));
    final origin = render.localToGlobal(Offset.zero);
    final first = boxes.first;
    final last = boxes.last;
    expect(
      first.localToGlobal(Offset(first.size.width, 0)).dx,
      closeTo(origin.dx + render.size.width, 1),
    );
    expect(last.localToGlobal(Offset.zero).dx, closeTo(origin.dx, 1));
    expect(boxes.length, greaterThan(1));
  });

  testWidgets('un verset court reste groupé au lieu de s’étirer', (
    tester,
  ) async {
    const before = 'وَحُورٌ';
    const last = 'عِينٌ';
    const item = DevotionalText(
      id: 'quran-gap',
      kind: DevotionalKind.quran,
      title: 'Sourate',
      arabic: 'بِسْمِ اللّٰهِ\n\n$before $last ﴿٢٢﴾',
      translation: 'Traduction.',
      transliteration: 'Translit',
      references: [],
      audioIds: [],
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    final word = tester.getRect(find.byKey(const ValueKey('ayah-word-22')));
    final badge = tester.getRect(find.text('\u06F2\u06F2'));
    expect(word.left - badge.right, inInclusiveRange(0, 16));
    final rule = tester.getSize(find.byKey(const ValueKey('quran-rule-0')));
    expect(
      rule.width,
      lessThan(tester.getSize(find.byKey(const Key('quran-flow'))).width - 40),
    );
  });

  testWidgets('les infos d’une longue sourate s’affichent au tap', (
    tester,
  ) async {
    final verses = [for (var i = 1; i <= 40; i++) 'نَصُّ الْآيَةِ $i ﴿$i﴾']
        .join('\n');
    final item = DevotionalText(
      id: 'quran-long-info',
      kind: DevotionalKind.quran,
      title: 'Sourate',
      arabic: verses,
      translation: 'Traduction du verset.\n\nInfos sur la sourate\n\nLieu de révélation:\n\nLa Mecque\n\nNombre de versets: 40 versets',
      transliteration: 'Translit',
      references: [],
      audioIds: [],
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('La Mecque'), findsNothing);
    await tester.tap(find.text('Infos sur la sourate'));
    await tester.pumpAndSettle();
    expect(find.text('La Mecque'), findsOneWidget);
    expect(find.text('Nombre de versets:'), findsOneWidget);
    expect(find.text('40 versets'), findsOneWidget);

    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Infos sur la sourate').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Traduction'));
    await tester.pumpAndSettle();
    expect(find.text('La Mecque'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Infos sur la sourate')).dy,
      lessThan(tester.getTopLeft(find.text('Traduction du verset.')).dy),
    );
    await tester.tap(find.text('Infos sur la sourate'));
    await tester.pumpAndSettle();
    expect(find.text('La Mecque'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text('40 versets')).dy,
      lessThan(tester.getTopLeft(find.text('Traduction du verset.')).dy),
    );
    // Le cadre vert et la flèche montrent que c’est un bouton.
    final frame = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.text('La Mecque'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = frame.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xFFF7F8F4));
    expect(decoration.border, Border.all(color: siteWhiteButtonBorder));
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(const Key('surah-info'))),
      isSemantics(
        isButton: true,
        isExpanded: true,
        hasTapAction: true,
        label: 'Infos sur la sourate',
      ),
    );

    // Refermé : les infos repartent en glissant, puis disparaissent.
    await tester.tap(find.text('Infos sur la sourate'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('La Mecque'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('La Mecque'), findsNothing);
  });

  testWidgets(
    'l’introduction d’un doua se replie comme les infos d’une sourate',
    (tester) async {
      const intro =
          'En cas de difficulté sérieuse, cet appel à Hazrat Ali (as) est recommandé.';
      const item = DevotionalText(
        id: 'dua-naad-info',
        kind: DevotionalKind.dua,
        title: 'Naad-e-Ali',
        arabic: 'نَادِ عَلِيًّا',
        translation: 'Faites appel à Ali.',
        transliteration: 'Naad-e-ali',
        introduction: intro,
        references: [],
        audioIds: [],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TextScreen(
            item: item,
            favorite: false,
            onFavorite: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Replié au départ : seul le bouton se voit, au-dessus de l’arabe.
      expect(find.text(intro), findsNothing);
      expect(find.text('Infos sur le doua'), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(const Key('text-info'))),
        isSemantics(
          isButton: true,
          isExpanded: false,
          hasTapAction: true,
          label: 'Infos sur le doua',
        ),
      );
      await tester.tap(find.text('Infos sur le doua'));
      await tester.pumpAndSettle();
      _expectFoldedInfo(tester, intro);

      // Ouvert dans une lecture, il l’est aussi dans les autres.
      await tester.tap(find.text('Traduction'));
      await tester.pumpAndSettle();
      _expectFoldedInfo(tester, intro);
      expect(find.text('Faites appel à Ali.'), findsOneWidget);

      await tester.tap(find.text('Phonétique'));
      await tester.pumpAndSettle();
      _expectFoldedInfo(tester, intro);
      expect(find.text('Naad-e-ali'), findsOneWidget);

      await tester.tap(find.text('Infos sur le doua'));
      await tester.pumpAndSettle();
      expect(find.text(intro), findsNothing);
    },
  );

  test('le bouton d’introduction dit de quel texte il s’agit', () {
    expect(introLabel(DevotionalKind.dua), 'Infos sur le doua');
    expect(introLabel(DevotionalKind.ziyarat), 'Infos sur la zyaarat');
    expect(introLabel(DevotionalKind.aamal), 'Infos sur l’aamal');
    expect(introLabel(DevotionalKind.quran), isNull);
    expect(introLabel(DevotionalKind.namaz), isNull);
  });

  testWidgets('des consignes seules restent ouvertes au début d’une zyaarat', (
    tester,
  ) async {
    const intro = 'Dire 3 fois:\n\nPuis réciter:';
    expect(introIsInstructions(intro), isTrue);
    expect(
      introIsInstructions(
        'Il est recommandé de lire cette invocation pour augmenter son savoir et ses connaissances :',
      ),
      isFalse,
    );
    const item = DevotionalText(
      id: 'zyaarat-samedi',
      kind: DevotionalKind.ziyarat,
      title: 'Zyaarat du Samedi',
      arabic: 'السَّلَامُ عَلَيْكَ',
      translation: 'Que la paix soit sur toi.',
      transliteration: 'Assalamo alayka',
      introduction: intro,
      references: [],
      audioIds: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dire 3 fois:'), findsOneWidget);
    expect(find.text('Infos sur la zyaarat'), findsNothing);
  });

  test(
    'la phonétique en majuscules passe en minuscules, une phrase par ligne',
    () {
      // La basmala, chaque phrase et la consigne en français ont leur ligne.
      expect(
        readableTransliteration(
          'BISMILLAHIR RAHMANIR RAHEEM YA KARIME,WA ZIDNI. Puis, l’Imam (as) dit : YA ZAL',
        ),
        'Bismillahir rahmanir raheem\nYa karime, wa zidni.\n'
        'Puis, l’Imam (as) dit :\nYa zal',
      );
      expect(
        readableTransliteration('ALLAHUMMA ÇALLI\nWA ALIHI'),
        'Allahumma çalli\nWa alihi',
      );
      // Une abréviation n’est pas une fin de phrase.
      expect(
        readableTransliteration('Imam Hussayn (a.s.) On formule. Puis'),
        'Imam Hussayn (a.s.) On formule.\nPuis',
      );
      // Une phonétique déjà en minuscules, ligne par ligne, reste telle quelle.
      const plain = 'allahumma inni as’aluka\nNaad-e-‘ali';
      expect(readableTransliteration(plain), plain);
    },
  );

  test('un long bloc de salutations est coupé à chaque salutation', () {
    const names = [
      'rasoolillaahe',
      'ameeril momineena',
      'hujjatal laahe',
      'nooral laahe',
      'seraatal laahe',
    ];
    final block = [
      for (final name in names)
        'ASSALAAMO A\'LAYKA YAA ${name.toUpperCase()} WA RAHMATUL LAAHE',
    ].join(' ');
    expect(
      readableTransliteration('BISMILLAHIR RAHMANIR RAHEEM $block'),
      [
        'Bismillahir rahmanir raheem',
        for (final name in names)
          'Assalaamo a\'layka yaa $name wa rahmatul laahe',
      ].join('\n'),
    );
    // Un « wa » devant la formule part avec elle.
    final asking = List.filled(
      4,
      'WA AS-ALUKAL AMAANA YAWMA LAA YANFA-U MAALUN WA LAA BANOONUN',
    ).join(' ');
    expect(
      readableTransliteration('ALLAAHUMMA INNEE $asking').split('\n'),
      hasLength(5),
    );
  });

  testWidgets(
    'la phonétique d’une ziyarat se lit de gauche à droite, en italique',
    (tester) async {
      await _pumpReading(
        tester,
        _sample(
          transliteration: 'BISMILLAHIR RAHMANIR RAHEEM',
          kind: DevotionalKind.ziyarat,
        ),
      );
      await tester.tap(find.text('Phonétique'));
      await tester.pumpAndSettle();
      expect(find.text('BISMILLAHIR RAHMANIR RAHEEM'), findsNothing);
      final line = tester.widget<RichText>(
        find.text('Bismillahir rahmanir raheem', findRichText: true),
      );
      expect(line.textAlign, TextAlign.start);
      final span = (line.text as TextSpan).children!.single as TextSpan;
      expect(span.style!.fontStyle, FontStyle.italic);
    },
  );

  testWidgets('l’onglet Gujarati n’apparaît que s’il y a un texte', (
    tester,
  ) async {
    const item = DevotionalText(
      id: 'ashura',
      kind: DevotionalKind.ziyarat,
      title: 'Zyaarat-e-Âchourâ',
      arabic: 'اَلسَّلاَمُ',
      translation: 'Que la paix soit sur toi.',
      transliteration: 'assalamu',
      gujarati: 'સલામ આપ પર.\n\nખુદા લાનત કરે.',
      references: [],
      audioIds: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gujarati'), findsOneWidget);
    expect(find.text('સલામ આપ પર.'), findsNothing);

    await tester.tap(find.text('Gujarati'));
    await tester.pumpAndSettle();
    expect(find.text('સલામ આપ પર.'), findsOneWidget);
    expect(find.text('ખુદા લાનત કરે.'), findsOneWidget);
    expect(find.text('Que la paix soit sur toi.'), findsNothing);

    final gujarati = tester.widget<Text>(find.text('સલામ આપ પર.'));
    expect(gujarati.style!.fontFamily, 'NotoSansGujarati');
    expect(gujarati.style!.height, greaterThan(1.6));

    await _openSize(tester);
    expect(find.text('Plus grand'), findsOneWidget);
    expect(find.byIcon(Icons.settings), findsNothing);
  });

  testWidgets(
    'Nudba en gujarati montre tout le texte, défile et suit la taille',
    (tester) async {
      final catalog = jsonDecode(
        File('assets/content/catalog.json').readAsStringSync(),
      ) as List<dynamic>;
      final item = DevotionalText.fromJson(
        catalog.cast<Map<String, dynamic>>().firstWhere(
          (entry) => entry['title'] == 'Doua-e-Nudba',
        ),
      );
      final paragraphs = item.gujarati
          .split(RegExp(r'\n{2,}'))
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toList();
      expect(paragraphs.length, 23);

      await tester.pumpWidget(
        MaterialApp(
          home: TextScreen(
            item: item,
            favorite: false,
            onFavorite: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gujarati'));
      await tester.pumpAndSettle();

      expect(find.text(paragraphs.first), findsOneWidget);
      final before = tester
          .widget<Text>(find.text(paragraphs.first))
          .style!
          .fontSize;

      await tester.scrollUntilVisible(find.text(paragraphs.last), 400);
      expect(find.text(paragraphs.last), findsOneWidget);

      await _openSize(tester);
      await tester.tap(find.text('Plus grand'));
      await tester.pumpAndSettle();
      final grown = tester
          .widget<Text>(find.text(paragraphs.last))
          .style!
          .fontSize;
      expect(grown, greaterThan(before!));
    },
  );

  testWidgets(
    'la barre de taille est au-dessus des onglets, sans roue dentée',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await _pumpReading(tester, _sample());
        expect(find.byIcon(Icons.settings), findsNothing);
        expect(find.byTooltip('Fermer la taille du texte'), findsOneWidget);
        expect(find.byTooltip('Agrandir l’arabe'), findsNothing);
        expect(find.text('A−'), findsOneWidget);
        expect(find.text('Plus petit'), findsOneWidget);
        expect(find.text('A+'), findsOneWidget);
        expect(find.text('Plus grand'), findsOneWidget);
        expect(find.text('Normal'), findsOneWidget);
        expect(find.bySemanticsLabel('Taille du texte'), findsOneWidget);
        expect(find.bySemanticsLabel('Plus petit'), findsOneWidget);
        expect(find.bySemanticsLabel('Plus grand'), findsOneWidget);
        expect(find.byTooltip('Plus d’options'), findsOneWidget);
        expect(find.bySemanticsLabel('Page précédente'), findsNothing);
        expect(find.byIcon(Icons.chevron_left), findsNothing);

        final bar = tester.getRect(find.byKey(const Key('text-size-bar')));
        final tabs = tester.getRect(find.byType(SiteTextTabs));
        final reading = tester.getRect(find.byType(Scrollable));
        final header = tester.getRect(find.byType(SiteReaderHeader));
        expect(bar.height, tabs.height);
        expect(bar.height, siteReaderBarHeight);
        expect(reading.top, closeTo(header.bottom, 0.5));
        expect(reading.bottom, lessThanOrEqualTo(bar.top + 0.5));
        expect(bar.bottom, lessThanOrEqualTo(tabs.top + 0.5));

        final smaller = tester.widget<Text>(find.text('Plus petit'));
        final level = tester.widget<Text>(find.text('Normal'));
        expect(smaller.style!.fontSize, 14);
        expect(smaller.style!.color, Colors.white);
        expect(smaller.style!.fontWeight, FontWeight.w700);
        expect(level.style!.fontSize, 13);
        expect(level.style!.fontWeight, FontWeight.w700);
        expect(
          tester.widget<Material>(_buttonMaterial('smaller-text')).color,
          siteGreenSolid,
        );
        final smallerBox = tester.getRect(
          find.byKey(const Key('smaller-text')),
        );
        final largerBox = tester.getRect(find.byKey(const Key('larger-text')));
        final levelBox = tester.getRect(find.text('Normal'));
        expect(smallerBox.height, closeTo(bar.height, 0.5));
        expect(smallerBox.center.dy, closeTo(largerBox.center.dy, 0.5));
        expect(levelBox.center.dy, closeTo(smallerBox.center.dy, 0.5));
        expect(smallerBox.center.dx, lessThan(levelBox.center.dx));
        expect(levelBox.center.dx, lessThan(largerBox.center.dx));

        // Retour, titre, puis Aa, favori et menu, alignés sur une ligne.
        final back = tester.getCenter(find.byTooltip('Retour'));
        final size = tester.getCenter(
          find.byKey(const Key('text-size-toggle')),
        );
        final star = tester.getCenter(find.byTooltip('Ajouter aux favoris'));
        final menu = tester.getCenter(find.byKey(const Key('reader-menu')));
        final title = tester.getRect(
          find.descendant(
            of: find.byType(SiteReaderHeader),
            matching: find.text('Texte'),
          ),
        );
        expect(header.contains(menu), isTrue);
        expect(back.dx, lessThan(title.left));
        expect(title.right, lessThan(size.dx));
        expect(size.dx, lessThan(star.dx));
        expect(star.dx, lessThan(menu.dx));
        expect(size.dy, closeTo(back.dy, 1));
        expect(star.dy, closeTo(back.dy, 1));
        expect(menu.dy, closeTo(back.dy, 1));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('Plus grand et Plus petit changent les quatre tailles ensemble', (
    tester,
  ) async {
    const arabic = 'بِسْمِ اللّٰهِ';
    const translation = 'Au nom d’Allàh.';
    const transliteration = 'Bismillah';
    const gujarati = 'સલામ';
    final store = AppStore(NativeDatabase.memory());
    addTearDown(store.close);
    await _pumpReading(
      tester,
      _sample(
        arabic: arabic,
        translation: translation,
        transliteration: transliteration,
        gujarati: gujarati,
      ),
      store: store,
    );
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 28);

    await tester.tap(find.text('Plus grand'));
    await tester.pump();
    expect(find.text('Grand'), findsOneWidget);
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 34);

    await tester.tap(find.text('Traduction'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(translation)).style!.fontSize, 22);

    await tester.tap(find.text('Phonétique'));
    await tester.pumpAndSettle();
    expect(_fontSize(tester, transliteration), 22);

    await tester.tap(find.text('Gujarati'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(gujarati)).style!.fontSize, 22);

    await tester.tap(find.text('Plus petit'));
    await tester.pump();
    expect(find.text('Normal'), findsOneWidget);
    expect(tester.widget<Text>(find.text(gujarati)).style!.fontSize, 18);

    await tester.tap(find.text('Arabe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plus petit'));
    await tester.pump();
    expect(find.text('Petit'), findsNothing);
    expect(find.text('Taille minimale'), findsOneWidget);
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 24);
    expect(
      tester.widget<InkWell>(find.byKey(const Key('smaller-text'))).onTap,
      isNull,
    );
    expect(
      tester.widget<Material>(_buttonMaterial('smaller-text')).color,
      const Color(0xFFD0D0D0),
    );
    expect(
      tester.widget<InkWell>(find.byKey(const Key('larger-text'))).onTap,
      isNotNull,
    );

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    final saved = await store.readState('readingFonts');
    expect(saved['arabic'], 24);
    expect(saved['translation'], 16);
    expect(saved['transliteration'], 16);
    expect(saved['gujarati'], 16);
  });

  testWidgets('aux extrémités le bouton est grisé et le libellé le dit', (
    tester,
  ) async {
    await _pumpReading(tester, _sample());
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Plus grand'));
      await tester.pump();
    }
    expect(find.text('Énorme'), findsNothing);
    expect(find.text('Taille maximale'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Plus grand')).style!.color,
      isNot(Colors.white),
    );
    expect(
      tester.widget<InkWell>(find.byKey(const Key('larger-text'))).onTap,
      isNull,
    );
    expect(
      tester.widget<Material>(_buttonMaterial('larger-text')).color,
      const Color(0xFFD0D0D0),
    );
    expect(
      tester.widget<InkWell>(find.byKey(const Key('smaller-text'))).onTap,
      isNotNull,
    );
    await tester.tap(find.byKey(const Key('larger-text')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.textContaining('بِسْمِ').first).style!.fontSize,
      46,
    );

    await tester.tap(find.text('Plus petit'));
    await tester.pump();
    expect(find.text('Très grand'), findsOneWidget);
    expect(
      tester.widget<Text>(find.textContaining('بِسْمِ').first).style!.fontSize,
      40,
    );
  });

  testWidgets('la taille choisie est retrouvée après reconstruction', (
    tester,
  ) async {
    const arabic = 'بِسْمِ اللّٰهِ';
    final store = AppStore(NativeDatabase.memory());
    addTearDown(store.close);
    final item = _sample(arabic: arabic);
    await _pumpReading(tester, item, store: store);
    await tester.tap(find.text('Plus grand'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 34);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(
          key: const ValueKey('reopen'),
          item: item,
          favorite: false,
          onFavorite: () async {},
          store: store,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    await _openSize(tester);
    expect(find.text('Grand'), findsOneWidget);
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 34);
    final saved = await store.readState('readingFonts');
    expect(saved['arabic'], 34);
    expect(saved['translation'], 22);
    expect(saved['transliteration'], 22);
    expect(saved['gujarati'], 22);
  });

  testWidgets('un appui pendant le chargement n’est pas écrasé', (
    tester,
  ) async {
    const arabic = 'بِسْمِ اللّٰهِ';
    final store = _GateStore(NativeDatabase.memory());
    addTearDown(store.close);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(
          item: _sample(arabic: arabic),
          favorite: false,
          onFavorite: () async {},
          store: store,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('text-size-toggle')));
    await tester.pump();
    await tester.tap(find.text('Plus grand'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 34);
    store.release({
      'arabic': 24,
      'translation': 16,
      'transliteration': 16,
      'gujarati': 16,
    });
    await tester.pump();
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 34);
    expect(find.text('Grand'), findsOneWidget);
  });

  testWidgets('d’anciens réglages donnent le niveau le plus proche', (
    tester,
  ) async {
    const arabic = 'بِسْمِ اللّٰهِ';
    const translation = 'Au nom d’Allàh.';
    final store = AppStore(NativeDatabase.memory());
    addTearDown(store.close);
    await tester.runAsync(
      () => store.writeState('readingFonts', {
        'arabic': 28,
        'translation': 18,
        'transliteration': 18,
        'gujarati': 18,
      }),
    );
    final item = _sample(arabic: arabic, translation: translation);
    await _pumpReading(tester, item, store: store, settleStore: true);
    expect(find.text('Normal'), findsOneWidget);
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 28);
    var saved = await store.readState('readingFonts');
    expect(saved['arabic'], 28);
    expect(saved['translation'], 18);

    await tester.runAsync(
      () => store.writeState('readingFonts', {
        'arabic': 20,
        'translation': 14,
        'transliteration': 14,
        'gujarati': 14,
      }),
    );
    await _pumpReading(
      tester,
      item,
      store: store,
      settleStore: true,
      key: const ValueKey('old-small'),
    );
    expect(find.text('Taille minimale'), findsOneWidget);
    expect(tester.widget<Text>(find.text(arabic)).style!.fontSize, 20);
    await tester.tap(find.text('Traduction'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(translation)).style!.fontSize, 14);
    saved = await store.readState('readingFonts');
    expect(saved['arabic'], 20);
    expect(saved['translation'], 14);
    expect(saved['transliteration'], 14);
    expect(saved['gujarati'], 14);
  });

  testWidgets('sommaire, retour et haut de page fonctionnent', (tester) async {
    final item = _sample(
      arabic: List.filled(
        24,
        'نَصٌّ لِلْقِرَاءَةِ يَمْلَأُ الصَّفْحَةَ',
      ).join('\n\n'),
    );
    final router = GoRouter(
      initialLocation: '/texte',
      routes: [
        GoRoute(
          path: '/sommaire',
          builder: (context, state) =>
              const Scaffold(body: Text('Écran sommaire')),
        ),
        GoRoute(
          path: '/texte',
          builder: (context, state) =>
              TextScreen(item: item, favorite: false, onFavorite: () async {}),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await _openMenu(tester, 'Sommaire');
    expect(find.text('Écran sommaire'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => TextScreen(
                      item: _sample(),
                      favorite: false,
                      onFavorite: () async {},
                    ),
                  ),
                );
              },
              child: const Text('Ouvrir la lecture'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir la lecture'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(find.text('Ouvrir la lecture'), findsOneWidget);
    expect(find.byType(TextScreen), findsNothing);

    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: TextScreen(item: item, favorite: false, onFavorite: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(position.maxScrollExtent, greaterThan(80));
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(80));
    await _openMenu(tester, 'Haut de la page');
    expect(position.pixels, 0);
  });

  testWidgets('la barre ne déborde pas sur 320 px ni à 200 %', (tester) async {
    final item = _sample(gujarati: 'સલામ', title: 'Naad-e-Ali');
    await _pumpReading(tester, item, size: const Size(320, 700), textScale: 1);
    expect(tester.takeException(), isNull);
    expect(find.text('Gujarati'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Plus grand'));
      await tester.pump();
    }
    expect(find.text('Taille maximale'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pumpReading(
      tester,
      item,
      size: const Size(320, 700),
      textScale: 2,
      key: const ValueKey('large-text'),
    );
    expect(find.text('Plus petit'), findsOneWidget);
    expect(find.text('Plus grand'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'la proportion de défilement reste stable quand la taille change',
    (tester) async {
      final item = _sample(
        arabic: List.filled(
          30,
          'نَصٌّ لِلْقِرَاءَةِ يَمْلَأُ الصَّفْحَةَ',
        ).join('\n\n'),
      );
      await _pumpReading(tester, item, size: const Size(390, 640));
      final beforePosition = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(beforePosition.maxScrollExtent, greaterThan(200));
      beforePosition.jumpTo(beforePosition.maxScrollExtent * 0.45);
      await tester.pumpAndSettle();
      final before = beforePosition.pixels / beforePosition.maxScrollExtent;

      await tester.tap(find.text('Plus grand'));
      await tester.pumpAndSettle();
      final afterPosition = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final after = afterPosition.pixels / afterPosition.maxScrollExtent;
      expect((after - before).abs(), lessThan(0.03));

      await tester.tap(find.text('Plus petit'));
      await tester.pumpAndSettle();
      final restored = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(
        (restored.pixels / restored.maxScrollExtent - before).abs(),
        lessThan(0.03),
      );
    },
  );
}

Text _flowText(WidgetTester tester) {
  return tester.widget<Text>(
    find
        .descendant(
          of: find.byKey(const Key('quran-flow')),
          matching: find.byType(Text),
        )
        .first,
  );
}

/// Tous les paquets de lignes d’arabe construits, dans l’ordre.
final _flowChunks = find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith('quran-flow');
});

String _flowPlain(WidgetTester tester) {
  final texts = tester.widgetList<Text>(
    find.descendant(of: _flowChunks, matching: find.byType(Text)),
  );
  return texts
      .map((text) => _withoutKashidas(text.data ?? ''))
      .where((value) => value.isNotEmpty)
      .join(' ');
}

/// Le texte sans les tatwîls ajoutées à l’écran pour remplir les lignes.
String _withoutKashidas(String text) => text.replaceAll('ـ', '');

String _quranPlain(Text flow) {
  if (flow.textSpan == null) return flow.data ?? '';
  final buffer = StringBuffer();
  void walk(InlineSpan span) {
    if (span is TextSpan) {
      buffer.write(span.text ?? '');
      span.children?.forEach(walk);
    } else if (span is WidgetSpan && span.child is Row) {
      for (final child in (span.child as Row).children) {
        if (child is Text) buffer.write(child.data ?? '');
      }
    }
  }

  walk(flow.textSpan!);
  return buffer.toString();
}

/// L’introduction dépliée, posée dans le cadre du bouton, comme les infos
/// d’une sourate.
void _expectFoldedInfo(WidgetTester tester, String value) {
  final text = tester.widget<Text>(find.text(value));
  expect(text.style!.fontStyle, isNot(FontStyle.italic));
  final box = tester.widget<DecoratedBox>(
    find
        .ancestor(of: find.text(value), matching: find.byType(DecoratedBox))
        .first,
  );
  final decoration = box.decoration as BoxDecoration;
  expect(decoration.color, const Color(0xFFF7F8F4));
  expect(decoration.borderRadius, BorderRadius.circular(12));
  expect(decoration.border, Border.all(color: siteWhiteButtonBorder));
  expect(
    tester.getTopLeft(find.text('Infos sur le doua')).dy,
    lessThan(tester.getTopLeft(find.text(value)).dy),
  );
}

DevotionalText _sample({
  String arabic = 'بِسْمِ اللّٰهِ',
  String translation = 'Au nom d’Allàh.',
  String transliteration = 'Bismillah',
  String gujarati = '',
  String title = 'Texte',
  DevotionalKind kind = DevotionalKind.dua,
}) {
  return DevotionalText(
    id: 'texte',
    kind: kind,
    title: title,
    arabic: arabic,
    translation: translation,
    transliteration: transliteration,
    gujarati: gujarati,
    references: const [],
    audioIds: const [],
  );
}

Future<void> _pumpReading(
  WidgetTester tester,
  DevotionalText item, {
  AppStore? store,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool settleStore = false,
  Key? key,
  bool openSize = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: TextScreen(
        key: key,
        item: item,
        favorite: false,
        onFavorite: () async {},
        store: store,
      ),
    ),
  );
  if (settleStore) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
  }
  await tester.pumpAndSettle();
  if (openSize) await _openSize(tester);
}

/// Choisit une action du menu ⋮ de l’en-tête.
Future<void> _openMenu(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('reader-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// Le réglage de taille reste fermé tant qu’on n’appuie pas sur « Aa ».
Future<void> _openSize(WidgetTester tester) async {
  if (find.byKey(const Key('text-size-bar')).evaluate().isNotEmpty) return;
  await tester.tap(find.byKey(const Key('text-size-toggle')));
  await tester.pumpAndSettle();
}

Finder _buttonMaterial(String key) => find
    .ancestor(of: find.byKey(Key(key)), matching: find.byType(Material))
    .first;

double? _fontSize(WidgetTester tester, String value) {
  final text = tester.widget<Text>(find.text(value));
  return text.style?.fontSize ?? text.textSpan?.style?.fontSize;
}

class _GateStore extends AppStore {
  _GateStore(super.executor);

  final _gate = Completer<Object?>();

  void release(Object? value) {
    if (!_gate.isCompleted) _gate.complete(value);
  }

  @override
  Future<dynamic> readState(String key) => _gate.future;
}

void _expectBadgeBefore(WidgetTester tester, String number, String snippet) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .singleWhere((item) => item.text.toPlainText().contains(snippet));
  final plain = paragraph.text.toPlainText();
  final at = plain.indexOf(snippet);
  expect(at, greaterThanOrEqualTo(0));
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: at, extentOffset: at + snippet.length),
  );
  expect(boxes, isNotEmpty);
  final words = paragraph.localToGlobal(
    Offset(boxes.first.left, boxes.first.top),
  );
  final badge = tester.getRect(find.text(number));
  expect(badge.right, lessThan(words.dx));
  expect((badge.center.dy - words.dy).abs(), lessThan(badge.height));
}

Finder _verse(String value) => find.byWidgetPredicate((widget) {
  if (widget is! Text) return false;
  final plain =
      widget.data ??
      widget.textSpan?.toPlainText(includePlaceholders: false) ??
      '';
  return plain == value;
});
