import 'dart:io';

import 'package:bible_study/audio/audio_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('WEBW URLs match every chapter in the verified PublicDomainAudioBibles manifest', () {
    final fixture = File('test/fixtures/webw_chapter_urls.tsv');
    expect(fixture.existsSync(), isTrue, reason: fixture.path);
    final rows = fixture
        .readAsLinesSync()
        .where((line) => line.trim().isNotEmpty)
        .toList();
    expect(rows, hasLength(1189));
    expect(webwBookAudio, hasLength(66));
    expect(webwChapterCounts, hasLength(66));

    final seen = <String>{};
    for (final row in rows) {
      final parts = row.split('\t');
      expect(parts, hasLength(3), reason: row);
      final book = parts[0];
      final chapter = int.parse(parts[1]);
      final expected = parts[2];
      expect(
        webwChapterAudioUrl(book, chapter),
        expected,
        reason: '$book $chapter',
      );
      expect(
        humanChapterAudioUrl(
          versionCode: 'eng-web',
          bookCode: book,
          chapter: chapter,
        ),
        expected,
      );
      seen.add('$book.$chapter');
    }
    expect(seen, hasLength(1189));

    expect(
      webwChapterAudioUrl('PSA', 1),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/19_Psa/PSA001.mp3',
    );
    expect(
      webwChapterAudioUrl('PSA', 23),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/19_Psa/PSA023.mp3',
    );
    expect(
      webwChapterAudioUrl('PSA', 150),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/19_Psa/PSA150.mp3',
    );
    expect(
      webwChapterAudioUrl('AMO', 1),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/30_Amos/AMO001.mp3',
    );
    expect(
      webwChapterAudioUrl('AMO', 9),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/30_Amos/AMO009.mp3',
    );
    expect(
      webwChapterAudioUrl('OBA', 1),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/31_Oba/OBA001.mp3',
    );
    expect(
      webwChapterAudioUrl('1CO', 1),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/46_1Cor/1CO1.mp3',
    );
    expect(
      webwChapterAudioUrl('1CO', 10),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/46_1Cor/1CO10.mp3',
    );
    expect(
      webwChapterAudioUrl('2CO', 1),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/47_2Cor/2CO1.mp3',
    );
    expect(
      webwChapterAudioUrl('2CO', 13),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/47_2Cor/2CO13.mp3',
    );
    expect(
      webwChapterAudioUrl('GEN', 1),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/01_Gen/GEN01.mp3',
    );
    expect(
      webwChapterAudioUrl('REV', 22),
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/66_Rev/REV22.mp3',
    );
  });
}
