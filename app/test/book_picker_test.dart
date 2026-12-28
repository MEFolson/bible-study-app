import 'dart:io';

import 'package:bible_study/data/bible_repository.dart';
import 'package:bible_study/data/models.dart';
import 'package:bible_study/reader/book_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' hide Version;

void main() {
  setUpAll(_loadFonts);

  test(
    'chapter columns shrink on a phone and stay capped on a wide dialog',
    () {
      expect(chapterPickerColumnCount(width: 320, minCell: 50, spacing: 8), 5);
      expect(chapterPickerColumnCount(width: 860, minCell: 50, spacing: 8), 12);
      expect(
        chapterPickerMinCell(TextScaler.noScaling),
        greaterThanOrEqualTo(48),
      );
      expect(
        chapterPickerMinCell(const TextScaler.linear(1.6)),
        greaterThan(chapterPickerMinCell(TextScaler.noScaling)),
      );
    },
  );

  testWidgets('Psalms chapter numbers stay readable on a 393x852 iPhone', (
    tester,
  ) async {
    await _expectPsalmsPicker(tester, size: const Size(393, 852), textScale: 1);
  });

  testWidgets(
    'Psalms chapter numbers stay readable with elevated Dynamic Type',
    (tester) async {
      await _expectPsalmsPicker(
        tester,
        size: const Size(393, 852),
        textScale: 1.6,
      );
    },
  );

  testWidgets('Psalms chapter grid stays usable on a desktop window', (
    tester,
  ) async {
    await _expectPsalmsPicker(
      tester,
      size: const Size(1280, 800),
      textScale: 1,
    );
  });
}

Future<void> _expectPsalmsPicker(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) async {
  final env = _openFixture();
  addTearDown(env.close);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  (Book, int)? picked;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF6B4E2E),
        useMaterial3: true,
        fontFamily: 'Gentium',
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              picked = await showDialog<(Book, int)>(
                context: context,
                builder: (_) => BookPicker(
                  bible: env.bible,
                  english: env.english,
                  current: env.psalms,
                ),
              );
            },
            child: const Text('Open picker'),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('Open picker'));
  await tester.pumpAndSettle();
  expect(find.text('Choose a book'), findsOneWidget);
  expect(find.text('Psalms'), findsOneWidget);

  await tester.tap(find.text('Psalms'));
  await tester.pumpAndSettle();
  expect(find.text('Psalms: choose a chapter'), findsOneWidget);
  expect(find.byKey(const Key('chapter-picker-grid')), findsOneWidget);
  expect(tester.takeException(), isNull);

  await _expectChapterNumber(tester, 1, minCell: 48, minTextWidth: 6);
  await _expectChapterNumber(tester, 12, minCell: 48, minTextWidth: 12);

  await tester.scrollUntilVisible(
    find.byKey(const Key('chapter-cell-100')),
    240,
    scrollable: find.descendant(
      of: find.byKey(const Key('chapter-picker-grid')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
  await _expectChapterNumber(tester, 100, minCell: 48, minTextWidth: 18);

  await tester.scrollUntilVisible(
    find.byKey(const Key('chapter-cell-150')),
    240,
    scrollable: find.descendant(
      of: find.byKey(const Key('chapter-picker-grid')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
  await _expectChapterNumber(tester, 150, minCell: 48, minTextWidth: 18);
  expect(tester.takeException(), isNull);

  await tester.tap(find.byKey(const Key('chapter-cell-150')));
  await tester.pumpAndSettle();
  expect(picked, isNotNull);
  expect(picked!.$1.code, 'PSA');
  expect(picked!.$2, 150);
}

Future<void> _expectChapterNumber(
  WidgetTester tester,
  int chapter, {
  required double minCell,
  required double minTextWidth,
}) async {
  final cell = find.byKey(Key('chapter-cell-$chapter'));
  expect(cell, findsOneWidget);
  final cellSize = tester.getSize(cell);
  expect(
    cellSize.width,
    greaterThanOrEqualTo(minCell),
    reason: 'chapter $chapter cell width ${cellSize.width}',
  );
  expect(
    cellSize.height,
    greaterThanOrEqualTo(minCell),
    reason: 'chapter $chapter cell height ${cellSize.height}',
  );

  final label = find.descendant(of: cell, matching: find.text('$chapter'));
  expect(label, findsOneWidget);
  final textSize = tester.getSize(label);
  expect(
    textSize.width,
    greaterThanOrEqualTo(minTextWidth),
    reason: 'chapter $chapter label width ${textSize.width}',
  );
  expect(
    textSize.height,
    greaterThanOrEqualTo(10),
    reason: 'chapter $chapter label height ${textSize.height}',
  );

  final cellRect = tester.getRect(cell);
  final textRect = tester.getRect(label);
  expect(textRect.left, greaterThanOrEqualTo(cellRect.left - 0.5));
  expect(textRect.right, lessThanOrEqualTo(cellRect.right + 0.5));
  expect(textRect.top, greaterThanOrEqualTo(cellRect.top - 0.5));
  expect(textRect.bottom, lessThanOrEqualTo(cellRect.bottom + 0.5));
}

class _Fixture {
  final Directory dir;
  final BibleRepository bible;
  final Version english;
  final Book psalms;
  _Fixture(this.dir, this.bible, this.english, this.psalms);
  void close() {
    bible.close();
    dir.deleteSync(recursive: true);
  }
}

_Fixture _openFixture() {
  final dir = Directory.systemTemp.createTempSync('zagros-picker');
  final path = '${dir.path}/bible.sqlite';
  final db = sqlite3.open(path);
  final schema = File('../pipeline/schema.sql').readAsStringSync();
  for (final part in schema.split(';')) {
    final sql = part.trim();
    if (sql.isNotEmpty) db.execute(sql);
  }
  db.execute(
    "INSERT INTO book(id, code, osis, name, testament, canon_order) VALUES "
    "(1,'GEN','Gen','Genesis','OT',1), "
    "(19,'PSA','Ps','Psalms','OT',19), "
    "(43,'JHN','John','John','NT',43)",
  );
  db.execute(
    "INSERT INTO source(id, name, licence_class, licence_url, credit, url) "
    "VALUES ('engbsb','Berean Standard Bible','PD','https://example.invalid/bsb',"
    "'Berean Standard Bible','https://example.invalid/bsb')",
  );
  db.execute(
    "INSERT INTO version(id, code, name, language, direction, scheme, has_text, has_words, source_id) "
    "VALUES (1,'engbsb','Berean Standard Bible','eng','ltr','KJV',1,0,'engbsb')",
  );
  db.execute(
    "INSERT INTO verse(version_id, book_id, chapter, verse, text) VALUES (1,1,1,1,'In the beginning')",
  );
  db.execute(
    "INSERT INTO verse(version_id, book_id, chapter, verse, text) VALUES (1,43,1,1,'In the beginning was the Word.')",
  );
  for (var chapter = 1; chapter <= 150; chapter++) {
    db.execute(
      'INSERT INTO verse(version_id, book_id, chapter, verse, text) VALUES (1,19,?,1,?)',
      [chapter, 'Psalm $chapter'],
    );
  }
  db.execute("INSERT INTO meta(key, value) VALUES ('built', 'test')");
  db.close();

  final bible = BibleRepository.open(path);
  return _Fixture(
    dir,
    bible,
    bible.versionByCode['engbsb']!,
    bible.bookByCode['PSA']!,
  );
}

Future<void> _loadFonts() async {
  final bytes = File('assets/fonts/Gentium-Regular.ttf').readAsBytesSync();
  final loader = FontLoader('Gentium')
    ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
  await loader.load();
}
