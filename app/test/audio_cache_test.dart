import 'dart:io';

import 'package:bible_study/audio/audio_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late AudioCache cache;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('zagros-audio-cache');
    cache = AudioCache(dir);
    await cache.ensureReady();
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('reports missing chapters, then finds a cached MP3', () async {
    expect(
      await cache.existingAudio(
        versionCode: 'engbsb',
        bookCode: 'GEN',
        chapter: 1,
      ),
      isNull,
    );
    final file = cache.audioFile(
      versionCode: 'engbsb',
      bookCode: 'GEN',
      chapter: 1,
      narratorId: 'souer',
    );
    await file.writeAsBytes(List<int>.filled(2048, 1));
    final found = await cache.existingAudio(
      versionCode: 'engbsb',
      bookCode: 'GEN',
      chapter: 1,
    );
    expect(found, isNotNull);
    expect(await cache.sizeBytes(), 2048);
    expect(AudioCache.formatSize(2048), '2.0 KB');
  });

  test('clear removes cached audio and leaves an empty folder', () async {
    final file = cache.audioFile(
      versionCode: 'engwebp',
      bookCode: 'JHN',
      chapter: 3,
    );
    await file.writeAsBytes([1, 2, 3, 4]);
    expect(await cache.sizeBytes(), 4);
    await cache.clear();
    expect(await cache.sizeBytes(), 0);
    expect(dir.existsSync(), isTrue);
    expect(
      await cache.existingAudio(
        versionCode: 'engwebp',
        bookCode: 'JHN',
        chapter: 3,
      ),
      isNull,
    );
  });
}
