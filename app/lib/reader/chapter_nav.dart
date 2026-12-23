/// Chapter stepping that stays inside books the current text actually has.
///
/// A raw `chapter + 1` at the end of a book must not open a missing chapter
/// such as Revelation 23. When the active translation has no further readable
/// chapter, callers get null and should stop.
class ChapterRef {
  final int bookIndex;
  final int chapter;
  const ChapterRef(this.bookIndex, this.chapter);

  @override
  bool operator ==(Object other) =>
      other is ChapterRef &&
      other.bookIndex == bookIndex &&
      other.chapter == chapter;

  @override
  int get hashCode => Object.hash(bookIndex, chapter);

  @override
  String toString() => 'ChapterRef($bookIndex, $chapter)';
}

/// [chapterCounts] is parallel to the book list. A count of 0 means skip that
/// book, for example a deuterocanonical book when the active text is BSB.
ChapterRef? stepChapterRef({
  required List<int> chapterCounts,
  required int bookIndex,
  required int chapter,
  required int delta,
}) {
  if (bookIndex < 0 || bookIndex >= chapterCounts.length) return null;
  if (delta == 0) return ChapterRef(bookIndex, chapter);

  if (delta > 0) {
    var remaining = delta;
    var b = bookIndex;
    var c = chapter;
    while (remaining > 0) {
      final max = chapterCounts[b];
      if (max > 0 && c < max) {
        c += 1;
        remaining -= 1;
        continue;
      }
      b += 1;
      while (b < chapterCounts.length && chapterCounts[b] <= 0) {
        b += 1;
      }
      if (b >= chapterCounts.length) return null;
      c = 1;
      remaining -= 1;
    }
    return ChapterRef(b, c);
  }

  var remaining = -delta;
  var b = bookIndex;
  var c = chapter;
  while (remaining > 0) {
    final max = chapterCounts[b];
    if (max > 0 && c > 1) {
      c -= 1;
      remaining -= 1;
      continue;
    }
    b -= 1;
    while (b >= 0 && chapterCounts[b] <= 0) {
      b -= 1;
    }
    if (b < 0) return null;
    c = chapterCounts[b];
    remaining -= 1;
  }
  return ChapterRef(b, c);
}
