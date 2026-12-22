import 'package:bible_study/audio/audio_timings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses HelloAO verse start times', () {
    final timings = parseTimingsJson(
      '{"verses":[5.193,9.155,19.001],"reader":"souer"}',
    );
    expect(timings, isNotNull);
    expect(timings!.starts, [5.193, 9.155, 19.001]);
  });

  test('looks up the verse being spoken, including Psalm titles', () {
    const timings = ChapterTimings([7.951, 12.658, 17.736]);
    // BSB Psalm 3 in Zagros has a title row at verse 0, then verses 1-3.
    expect(timings.verseAt(0, [0, 1, 2, 3]), 1);
    expect(timings.verseAt(8.0, [0, 1, 2, 3]), 1);
    expect(timings.verseAt(12.7, [0, 1, 2, 3]), 2);
    expect(timings.verseAt(20, [0, 1, 2, 3]), 3);
    expect(timings.startOfVerse(2, [0, 1, 2, 3]), 12.658);
  });

  test('aligns timings when every displayed verse is numbered', () {
    const timings = ChapterTimings([0, 4.32, 10.28]);
    expect(timings.verseAt(4.5, [1, 2, 3]), 2);
    expect(timings.startOfVerse(3, [1, 2, 3]), 10.28);
  });

  test('rejects empty or invalid timing payloads', () {
    expect(parseTimingsJson('{"verses":[]}'), isNull);
    expect(parseTimingsJson('[]'), isNull);
    expect(parseTimingsJson('{"reader":"hays"}'), isNull);
  });
}
