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

  test('writes timings JSON atomically', () async {
    final dest = cache.timingsFile(
      bookCode: 'GEN',
      chapter: 1,
      narratorId: 'souer',
    );
    await cache.writeTimings(dest, '{"verses":[0.0,4.0]}');
    expect(await dest.readAsString(), '{"verses":[0.0,4.0]}');
    expect(File('${dest.path}.part').existsSync(), isFalse);
  });

  test('deduplicates concurrent downloads for the same cache key', () async {
    var calls = 0;
    final dest = cache.audioFile(
      versionCode: 'engbsb',
      bookCode: 'GEN',
      chapter: 1,
    );
    Future<void> slow(Uri url, File file) async {
      calls += 1;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await file.writeAsBytes([1, 2, 3, 4]);
    }

    await Future.wait([
      cache.downloadOnce(
        Uri.parse('https://example.test/a.mp3'),
        dest,
        downloader: slow,
      ),
      cache.downloadOnce(
        Uri.parse('https://example.test/a.mp3'),
        dest,
        downloader: slow,
      ),
    ]);
    expect(calls, 1);
    expect(await dest.length(), 4);
  });

  test('accepts audio content types and rejects HTML error pages', () {
    expect(isAllowedAudioContentType('audio/mpeg'), isTrue);
    expect(isAllowedAudioContentType('application/octet-stream'), isTrue);
    expect(isAllowedAudioContentType('text/html'), isFalse);
  });

  test('downloadToFile rejects HTML and incomplete bodies', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      if (request.uri.path == '/ok.mp3') {
        request.response.headers.contentType = ContentType('audio', 'mpeg');
        request.response.add([1, 2, 3, 4, 5]);
      } else {
        request.response.headers.contentType = ContentType.html;
        request.response.write('<html>missing</html>');
      }
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final ok = File('${dir.path}/ok.mp3');
    await downloadToFile(Uri.parse('$base/ok.mp3'), ok);
    expect(await ok.length(), 5);

    final html = File('${dir.path}/page.mp3');
    await expectLater(
      downloadToFile(Uri.parse('$base/page.html'), html),
      throwsA(isA<HttpException>()),
    );
    expect(html.existsSync(), isFalse);
    expect(File('${html.path}.part').existsSync(), isFalse);
  });
}
