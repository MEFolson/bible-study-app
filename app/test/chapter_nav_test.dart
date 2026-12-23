import 'package:bible_study/reader/chapter_nav.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Protestant 66-book counts, Revelation last. Index 0 is Genesis.
  const counts = [
    50,
    40,
    27,
    36,
    34,
    24,
    21,
    4,
    31,
    24,
    22,
    25,
    29,
    36,
    10,
    13,
    10,
    42,
    150,
    31,
    12,
    8,
    66,
    52,
    5,
    48,
    12,
    14,
    3,
    9,
    1,
    4,
    7,
    3,
    3,
    3,
    2,
    14,
    4,
    28,
    16,
    24,
    21,
    28,
    16,
    16,
    13,
    6,
    6,
    4,
    4,
    5,
    3,
    6,
    4,
    3,
    1,
    13,
    5,
    5,
    3,
    5,
    1,
    1,
    1,
    22,
  ];

  test('advances within a book and across Genesis 50 to Exodus 1', () {
    expect(
      stepChapterRef(chapterCounts: counts, bookIndex: 0, chapter: 1, delta: 1),
      const ChapterRef(0, 2),
    );
    expect(
      stepChapterRef(
        chapterCounts: counts,
        bookIndex: 0,
        chapter: 50,
        delta: 1,
      ),
      const ChapterRef(1, 1),
    );
  });

  test('stops after Revelation 22 and never opens chapter 23', () {
    expect(
      stepChapterRef(
        chapterCounts: counts,
        bookIndex: 65,
        chapter: 22,
        delta: 1,
      ),
      isNull,
    );
    expect(
      stepChapterRef(
        chapterCounts: counts,
        bookIndex: 65,
        chapter: 21,
        delta: 1,
      ),
      const ChapterRef(65, 22),
    );
  });

  test('skips books with no chapters in the active text', () {
    final withGap = [...counts, 0, 14];
    expect(
      stepChapterRef(
        chapterCounts: withGap,
        bookIndex: 65,
        chapter: 22,
        delta: 1,
      ),
      const ChapterRef(67, 1),
    );
    final bsbLike = [...counts, 0, 0];
    expect(
      stepChapterRef(
        chapterCounts: bsbLike,
        bookIndex: 65,
        chapter: 22,
        delta: 1,
      ),
      isNull,
    );
  });
}
