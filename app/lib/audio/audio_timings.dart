import 'dart:convert';

/// Per-verse start times in seconds. Index 0 is the first timed verse.
class ChapterTimings {
  final List<double> starts;
  const ChapterTimings(this.starts);

  bool get isEmpty => starts.isEmpty;

  /// Verse number spoken at [seconds], using [verseNumbers] in chapter order.
  ///
  /// BSB Psalm titles are stored as verse 0 in Zagros, while the published
  /// timings cover the numbered verses only. When the counts differ by that
  /// title row, timings are aligned to verses greater than zero.
  int? verseAt(double seconds, List<int> verseNumbers) {
    if (starts.isEmpty || verseNumbers.isEmpty) return null;
    final numbered = [
      for (final v in verseNumbers)
        if (v > 0) v,
    ];
    final mapped = starts.length == verseNumbers.length
        ? verseNumbers
        : starts.length == numbered.length
        ? numbered
        : numbered.take(starts.length).toList();
    if (mapped.isEmpty) return null;
    var index = 0;
    for (var i = 0; i < starts.length && i < mapped.length; i++) {
      if (seconds + 0.05 >= starts[i]) {
        index = i;
      } else {
        break;
      }
    }
    return mapped[index];
  }

  double? startOfVerse(int verse, List<int> verseNumbers) {
    if (starts.isEmpty) return null;
    final numbered = [
      for (final v in verseNumbers)
        if (v > 0) v,
    ];
    final mapped = starts.length == verseNumbers.length
        ? verseNumbers
        : numbered;
    final i = mapped.indexOf(verse);
    if (i < 0 || i >= starts.length) return starts.first;
    return starts[i];
  }
}

ChapterTimings? parseTimingsJson(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return null;
  final raw = decoded['verses'];
  if (raw is! List || raw.isEmpty) return null;
  final starts = <double>[
    for (final v in raw)
      if (v is num) v.toDouble(),
  ];
  if (starts.isEmpty) return null;
  return ChapterTimings(starts);
}
