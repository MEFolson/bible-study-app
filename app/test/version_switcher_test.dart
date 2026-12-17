import 'dart:io';
import 'dart:ui' as ui;

import 'package:bible_study/data/bible_repository.dart';
import 'package:bible_study/data/models.dart';
import 'package:bible_study/data/user_repository.dart';
import 'package:bible_study/reader/reader_screen.dart';
import 'package:bible_study/reader/version_groups.dart';
import 'package:bible_study/settings/launch_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' hide Version;

void main() {
  setUpAll(_loadFonts);
  test('versions fall into the catalogue groups', () {
    Version v(String code, String lang, String scheme) =>
        Version(1, code, code, lang, 'ltr', scheme, true, false);
    expect(groupFor(v('engbsb', 'eng', 'KJV')), VersionGroup.english);
    expect(
      groupFor(v('tahot', 'hbo', 'Hebrew'), ot: true),
      VersionGroup.hebrewOt,
    );
    expect(groupFor(v('tagnt', 'grc', 'KJV'), nt: true), VersionGroup.greekNt);
    expect(
      groupFor(v('grcbrent', 'grc', 'LXX'), ot: true),
      VersionGroup.greekOt,
    );
    expect(
      groupFor(v('peshitta', 'syc', 'KJV'), nt: true),
      VersionGroup.aramaic,
    );
    expect(
      groupFor(v('onkelos', 'arc', 'Hebrew'), ot: true),
      VersionGroup.aramaic,
    );
    expect(groupFor(v('latVUC', 'lat', 'Vulgate')), VersionGroup.latin);
    expect(groupFor(v('heb', 'heb', 'KJV'), nt: true), VersionGroup.other);
    expect(shortVersion(v('engbsb', 'eng', 'KJV')), 'BSB');
    expect(shortVersion(v('englsv', 'eng', 'KJV')), 'LSV');
  });

  test(
    'an empty favourites setting is kept, and a missing one uses the defaults',
    () {
      final byCode = {
        'engbsb': Version(1, 'engbsb', 'BSB', 'eng', 'ltr', 'KJV', true, false),
        'missing': Version(2, 'nope', 'n', 'eng', 'ltr', 'KJV', true, false),
      };
      expect(parseFavourites(null, byCode), ['engbsb']);
      expect(parseFavourites('', byCode), isEmpty);
      expect(parseFavourites('engbsb, nope', byCode), ['engbsb']);
    },
  );

  test('compare slots never hold the same version', () {
    expect(placeCompare(['engbsb', 'eng-kjv2006'], 1, 'engbsb'), [
      'eng-kjv2006',
      'engbsb',
    ]);
    expect(placeCompare(['engbsb', 'eng-kjv2006'], 1, 'eng-kjv2006'), [
      'engbsb',
      'eng-kjv2006',
    ]);
    expect(nextFavourite(['a', 'b', 'c'], 'b', 1, skip: {'a'}), 'c');
    expect(nextFavourite(['a', 'b'], 'a', 1, skip: {'b'}), isNull);
  });

  testWidgets(
    'phone width keeps version chips on screen and the sheet filters',
    (tester) async {
      final env = _openFixture();
      addTearDown(env.close);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_app(env));
      await tester.pumpAndSettle();

      final chip = find.byKey(const Key('version-chip-reading-engbsb'));
      expect(chip, findsOneWidget);
      final rect = tester.getRect(chip);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(390));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThan(844));
      expect(find.byType(DropdownButton<String>), findsNothing);
      for (final scroll in tester.widgetList<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      )) {
        expect(scroll.scrollDirection, isNot(Axis.horizontal));
      }

      await _shoot(tester, '18_phone_version_chips');

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('Favourites'), findsOneWidget);
      expect(find.text('Hebrew OT'), findsOneWidget);
      expect(find.text('Greek NT'), findsOneWidget);
      expect(find.text('Greek OT'), findsOneWidget);
      expect(find.text('Aramaic/Syriac'), findsOneWidget);
      expect(find.text('Latin'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(
        find.byKey(const Key('version-tick-english-engbsb')),
        findsOneWidget,
      );
      final tile = tester.widget<ListTile>(
        find.byKey(const Key('version-choice-english-engbsb')),
      );
      expect(tile.selected, isTrue);
      expect(
        find.byKey(const Key('version-choice-greekNt-tagnt-words')),
        findsNothing,
      );
      expect(find.textContaining('Not in this book'), findsWidgets);

      await _shoot(tester, '19_phone_version_sheet');

      await tester.enterText(find.byKey(const Key('version-filter')), 'kjv');
      await tester.pump();
      expect(
        find.byKey(const Key('version-choice-english-eng-kjv2006')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('version-choice-english-engbsb')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('version-choice-greekNt-tagnt')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const Key('version-choice-english-eng-kjv2006')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('version-chip-reading-eng-kjv2006')),
        findsOneWidget,
      );
    },
  );

  testWidgets('a sideways swipe moves to the next favourite version', (
    tester,
  ) async {
    final env = _openFixture();
    addTearDown(env.close);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(env));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('reader-passage')),
      const Offset(-220, 0),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('version-chip-reading-eng-kjv2006')),
      findsOneWidget,
    );
    expect(env.user.get('english'), 'eng-kjv2006');
  });

  testWidgets('chips stay on screen at 375x667', (tester) async {
    await _expectChipOnScreen(tester, const Size(375, 667));
  });

  testWidgets('chips stay on screen at 320x568', (tester) async {
    await _expectChipOnScreen(tester, const Size(320, 568));
  });

  testWidgets('choosing a compare version already on screen swaps the slots', (
    tester,
  ) async {
    final env = _openFixture();
    addTearDown(env.close);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    env.user.set('compare', '1');
    env.user.set('compare_versions', 'engbsb,eng-kjv2006');
    await tester.pumpWidget(_app(env));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('version-chip-compare-engbsb')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('version-chip-compare-eng-kjv2006')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('version-chip-compare-eng-kjv2006')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('version-choice-english-engbsb')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('version-chip-compare-engbsb')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('version-chip-compare-eng-kjv2006')),
      findsOneWidget,
    );
    expect(env.user.get('compare_versions'), 'eng-kjv2006,engbsb');

    await tester.drag(
      find.byKey(const Key('reader-passage')),
      const Offset(-220, 0),
    );
    await tester.pumpAndSettle();
    final keys = <String>[];
    for (final element in find.byType(InputChip).evaluate()) {
      final key = element.widget.key;
      if (key is ValueKey<String> &&
          key.value.startsWith('version-chip-compare-')) {
        keys.add(key.value);
      }
    }
    expect(keys.length, greaterThanOrEqualTo(2));
    expect(keys.toSet().length, keys.length);
  });

  testWidgets(
    'compare mode stacks versions per verse on a phone and sits side by side on a wide window',
    (tester) async {
      final env = _openFixture();
      addTearDown(env.close);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_app(env));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('version-compare-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('verse-label-tagnt')), findsOneWidget);
      expect(find.byKey(const Key('verse-label-engbsb')), findsOneWidget);
      expect(find.text('In the beginning was the Word.'), findsOneWidget);
      expect(find.text('Ἐν ἀρχῇ ἦν ὁ λόγος.'), findsOneWidget);
      expect(find.byKey(const Key('reader-headers')), findsNothing);

      await _shoot(tester, '20_phone_compare_mode');

      await tester.tap(find.byKey(const Key('version-add')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('version-choice-greekNt-tagnt-words')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const Key('version-choice-latin-latVUC')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('version-choice-latin-latVUC')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('verse-label-latVUC')), findsOneWidget);
      expect(find.text('In principio erat Verbum.'), findsOneWidget);
      expect(find.byKey(const Key('vulgate-numbering-note')), findsOneWidget);
      expect(find.text(vulgateNumberingNote), findsWidgets);

      tester.view.physicalSize = const Size(1200, 900);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reader-headers')), findsOneWidget);
      expect(find.byKey(const Key('verse-label-engbsb')), findsNothing);
      expect(find.text('Berean Standard Bible'), findsOneWidget);
      expect(find.text('Clementine Vulgate'), findsOneWidget);
    },
  );
}

Widget _app(_Fixture env) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xFF6B4E2E),
      useMaterial3: true,
      fontFamily: 'Gentium',
    ),
    home: ReaderScreen(
      bible: env.bible,
      user: env.user,
      options: LaunchOptions()
        ..gotoBook = 'JHN'
        ..gotoChapter = 1
        ..gotoVerse = 1
        ..english = 'engbsb'
        ..original = 'tagnt',
    ),
  );
}

class _Fixture {
  final Directory dir;
  final BibleRepository bible;
  final UserRepository user;
  _Fixture(this.dir, this.bible, this.user);
  void close() {
    bible.close();
    user.close();
    dir.deleteSync(recursive: true);
  }
}

_Fixture _openFixture() {
  final dir = Directory.systemTemp.createTempSync('zagros-switcher');
  final path = '${dir.path}/bible.sqlite';
  final db = sqlite3.open(path);
  final schema = File('../pipeline/schema.sql').readAsStringSync();
  for (final part in schema.split(';')) {
    final sql = part.trim();
    if (sql.isNotEmpty) db.execute(sql);
  }
  db.execute(
    "INSERT INTO book(id, code, osis, name, testament, canon_order) VALUES (1,'GEN','Gen','Genesis','OT',1), (43,'JHN','John','John','NT',43)",
  );
  void source(String id, String name) {
    db.execute(
      'INSERT INTO source(id, name, licence_class, licence_url, credit, url) VALUES (?,?,?,?,?,?)',
      [
        id,
        name,
        'PD',
        'https://example.invalid/$id',
        name,
        'https://example.invalid/$id',
      ],
    );
  }

  void version(int id, String code, String name, String lang, String scheme) {
    source(code, name);
    db.execute(
      'INSERT INTO version(id, code, name, language, direction, scheme, has_text, has_words, source_id) VALUES (?,?,?,?,?,?,1,0,?)',
      [
        id,
        code,
        name,
        lang,
        lang == 'syc' || lang == 'arc' || lang == 'hbo' || lang == 'heb'
            ? 'rtl'
            : 'ltr',
        scheme,
        code,
      ],
    );
  }

  void verse(int vid, int book, int ch, int vs, String text) {
    db.execute(
      'INSERT INTO verse(version_id, book_id, chapter, verse, text) VALUES (?,?,?,?,?)',
      [vid, book, ch, vs, text],
    );
  }

  version(1, 'engbsb', 'Berean Standard Bible', 'eng', 'KJV');
  version(2, 'eng-kjv2006', 'King James Version', 'eng', 'KJV');
  version(3, 'tahot', 'Hebrew OT (STEP Bible TAHOT)', 'hbo', 'Hebrew');
  version(4, 'tagnt', 'Greek NT (TAGNT)', 'grc', 'KJV');
  version(5, 'grcbrent', 'Septuagint, Brenton Greek', 'grc', 'LXX');
  version(6, 'peshitta', 'Syriac Peshitta NT', 'syc', 'KJV');
  version(7, 'onkelos', 'Targum Onkelos', 'arc', 'Hebrew');
  version(8, 'latVUC', 'Clementine Vulgate', 'lat', 'Vulgate');
  version(9, 'heb', 'Delitzsch Hebrew NT', 'heb', 'KJV');
  source('tagnt-words', 'TAGNT words only');
  db.execute(
    'INSERT INTO version(id, code, name, language, direction, scheme, has_text, has_words, source_id) VALUES (?,?,?,?,?,?,0,1,?)',
    [10, 'tagnt-words', 'TAGNT words only', 'grc', 'ltr', 'KJV', 'tagnt-words'],
  );

  verse(1, 43, 1, 1, 'In the beginning was the Word.');
  verse(
    2,
    43,
    1,
    1,
    'In the beginning was the Word, and the Word was with God.',
  );
  verse(3, 1, 1, 1, 'בראשית');
  verse(4, 43, 1, 1, 'Ἐν ἀρχῇ ἦν ὁ λόγος.');
  verse(5, 1, 1, 1, 'Ἐν ἀρχῇ ἐποίησεν ὁ θεὸς τὸν οὐρανὸν καὶ τὴν γῆν.');
  verse(6, 43, 1, 1, 'ܒܪܫܝܬ ܐܝܬܘܗܝ ܗܘܐ ܡܠܬܐ');
  verse(7, 1, 1, 1, 'בקדמין');
  verse(8, 43, 1, 1, 'In principio erat Verbum.');
  verse(9, 43, 1, 1, 'בראשית היה הדבר');
  db.execute("INSERT INTO meta(key, value) VALUES ('built', 'test')");
  db.close();

  return _Fixture(
    dir,
    BibleRepository.open(path),
    UserRepository.open('${dir.path}/user.sqlite'),
  );
}

Future<void> _expectChipOnScreen(WidgetTester tester, Size size) async {
  final env = _openFixture();
  addTearDown(env.close);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(_app(env));
  await tester.pumpAndSettle();
  final chip = find.byKey(const Key('version-chip-reading-engbsb'));
  expect(chip, findsOneWidget);
  final rect = tester.getRect(chip);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(size.width));
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThan(size.height));
  expect(tester.takeException(), isNull);
}

Future<void> _loadFonts() async {
  Future<void> one(String family, String file) async {
    final bytes = File('assets/fonts/$file').readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
    await loader.load();
  }

  await one('Gentium', 'Gentium-Regular.ttf');
  await one('EzraSIL', 'EzraSIL-Regular.ttf');
  await one('NotoSansSyriac', 'NotoSansSyriac-Regular.ttf');
}

Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.pump();
  final image = await tester.runAsync(() async {
    final view = tester.binding.renderViews.single;
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    // The root layer is the only way to include the bottom sheet, which sits in the overlay.
    // ignore: invalid_use_of_protected_member
    return (view.layer as OffsetLayer).toImage(
      Offset.zero & size,
      pixelRatio: 2,
    );
  });
  if (image == null) return;
  final bytes = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  if (bytes == null) return;
  final out = File('../docs/screenshots/$name.png');
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(bytes.buffer.asUint8List());
}
