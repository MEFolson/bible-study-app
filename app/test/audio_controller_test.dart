import 'dart:async';
import 'dart:io';

import 'package:bible_study/audio/audio_cache.dart';
import 'package:bible_study/audio/audio_catalog.dart';
import 'package:bible_study/audio/audio_controller.dart';
import 'package:bible_study/audio/audio_engine.dart';
import 'package:bible_study/data/user_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late UserRepository user;
  late FakePlayer player;
  late FakeSpeech speech;
  late AudioCache cache;

  AudioChapterRequest chapter({
    String version = 'engbsb',
    String language = 'eng',
    int start = 1,
  }) => AudioChapterRequest(
    versionCode: version,
    versionName: version,
    language: language,
    bookCode: 'GEN',
    bookName: 'Genesis',
    chapter: 1,
    startVerse: start,
    verses: const [
      SpokenVerse(1, 'In the beginning'),
      SpokenVerse(2, 'The earth was formless'),
    ],
    englishAvailable: language == 'eng',
  );

  AudioController makeController({
    Future<void> Function(Uri url, File dest)? downloader,
    Future<String?> Function(Uri url)? textFetcher,
  }) {
    return AudioController(
      user: user,
      playerFactory: () => player,
      speechFactory: () => speech,
      cacheFactory: () async => cache,
      downloader:
          downloader ??
          (url, dest) async {
            await dest.writeAsBytes([1, 2, 3]);
          },
      textFetcher: textFetcher ?? (url) async => '{"verses":[0.0, 4.0]}',
    );
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('zagros-audio-ctrl');
    user = UserRepository.open('${dir.path}/user.sqlite');
    cache = AudioCache(Directory('${dir.path}/cache'));
    player = FakePlayer();
    speech = FakeSpeech();
  });

  tearDown(() {
    user.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('plays cached BSB audio and follows verse timings', () async {
    await cache.ensureReady();
    await cache
        .audioFile(
          versionCode: 'engbsb',
          bookCode: 'GEN',
          chapter: 1,
          narratorId: 'souer',
        )
        .writeAsBytes([9, 9, 9]);
    final audio = makeController();
    addTearDown(audio.dispose);
    audio.restoreSettings();
    await audio.playRequest(chapter());
    expect(audio.status, AudioStatus.playing);
    expect(audio.usingHuman, isTrue);
    expect(player.playedFile, isNotNull);
    player.emitPosition(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    expect(audio.currentVerse, 2);
    await audio.pause();
    expect(audio.status, AudioStatus.paused);
    await audio.resume();
    expect(audio.status, AudioStatus.playing);
    await audio.stop();
    expect(audio.status, AudioStatus.idle);
    expect(audio.visible, isFalse);
  });

  test(
    'falls back to device voice when human audio cannot be fetched',
    () async {
      final audio = makeController(
        downloader: (url, dest) async {
          throw const SocketException('offline');
        },
      );
      addTearDown(audio.dispose);
      player.failUrl = true;
      await audio.playRequest(chapter());
      await Future<void>.delayed(Duration.zero);
      expect(audio.usingHuman, isFalse);
      expect(audio.status, AudioStatus.playing);
      expect(audio.note, contains('device voice'));
      expect(speech.spoken, ['In the beginning']);
      speech.complete();
      await Future<void>.delayed(Duration.zero);
      expect(speech.spoken.last, 'The earth was formless');
      expect(audio.currentVerse, 2);
      speech.complete();
    },
  );

  test('uses device voice for translations without human recordings', () async {
    final audio = makeController();
    addTearDown(audio.dispose);
    await audio.playRequest(chapter(version: 'eng-kjv2006'));
    await Future<void>.delayed(Duration.zero);
    expect(audio.usingHuman, isFalse);
    expect(speech.spoken, isNotEmpty);
    speech.complete();
  });

  test('explains when the active text is not English', () async {
    final audio = makeController();
    addTearDown(audio.dispose);
    await audio.playRequest(chapter(language: 'hbo'));
    expect(audio.error, contains('English translations'));
    expect(audio.status, AudioStatus.idle);
  });

  test('starts device voice from the requested verse', () async {
    final audio = makeController();
    addTearDown(audio.dispose);
    await audio.setPreference(AudioSourcePreference.device);
    await audio.playRequest(chapter(), startVerse: 2);
    await Future<void>.delayed(Duration.zero);
    expect(audio.currentVerse, 2);
    expect(speech.spoken, ['The earth was formless']);
    speech.complete();
  });

  test(
    'iOS-style play futures do not block playing, seek, pause, or auto-advance',
    () async {
      final hanging = IosLikeFakePlayer();
      player = hanging;
      await cache.ensureReady();
      await cache
          .audioFile(
            versionCode: 'engbsb',
            bookCode: 'GEN',
            chapter: 1,
            narratorId: 'souer',
          )
          .writeAsBytes([9, 9, 9]);
      await cache
          .audioFile(
            versionCode: 'engbsb',
            bookCode: 'GEN',
            chapter: 2,
            narratorId: 'souer',
          )
          .writeAsBytes([8, 8, 8]);
      final audio = makeController();
      addTearDown(audio.dispose);
      audio.stepChapter = (delta) async => AudioChapterRequest(
        versionCode: 'engbsb',
        versionName: 'BSB',
        language: 'eng',
        bookCode: 'GEN',
        bookName: 'Genesis',
        chapter: 2,
        startVerse: 1,
        verses: const [SpokenVerse(1, 'Next chapter')],
        englishAvailable: true,
      );
      await audio
          .playRequest(chapter(), startVerse: 2)
          .timeout(const Duration(seconds: 2));
      expect(audio.status, AudioStatus.playing);
      expect(hanging.playedFile, isNotNull);
      expect(hanging.position, const Duration(seconds: 4));
      await audio.pause();
      expect(audio.status, AudioStatus.paused);
      await audio.resume().timeout(const Duration(seconds: 2));
      expect(audio.status, AudioStatus.playing);
      hanging.completeChapter();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.current?.chapter, 2);
      expect(audio.status, AudioStatus.playing);
    },
  );

  test('stop during async load does not start playback afterwards', () async {
    await cache.ensureReady();
    final gate = Completer<void>();
    final audio = makeController(
      textFetcher: (url) async {
        await gate.future;
        return '{"verses":[0.0, 4.0]}';
      },
    );
    addTearDown(audio.dispose);
    await cache
        .audioFile(
          versionCode: 'engbsb',
          bookCode: 'GEN',
          chapter: 1,
          narratorId: 'souer',
        )
        .writeAsBytes([1, 2, 3]);
    final pending = audio.playRequest(chapter());
    await Future<void>.delayed(Duration.zero);
    await audio.stop();
    gate.complete();
    await pending;
    expect(audio.status, AudioStatus.idle);
    expect(audio.visible, isFalse);
    expect(player.playedFile, isNull);
  });

  test('rapid narrator switches keep only the latest request', () async {
    await cache.ensureReady();
    for (final narrator in ['souer', 'hays']) {
      await cache
          .audioFile(
            versionCode: 'engbsb',
            bookCode: 'GEN',
            chapter: 1,
            narratorId: narrator,
          )
          .writeAsBytes([1, 2, 3]);
    }
    final gates = <String, Completer<void>>{
      'souer': Completer<void>(),
      'hays': Completer<void>(),
    };
    final audio = makeController(
      textFetcher: (url) async {
        final narrator = url.path.contains('hays') ? 'hays' : 'souer';
        await gates[narrator]!.future;
        return '{"verses":[0.0, 4.0]}';
      },
    );
    addTearDown(audio.dispose);
    final first = audio.playRequest(chapter());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await audio.setNarrator('hays');
    final second = audio.playRequest(chapter());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    gates['hays']!.complete();
    await Future<void>.delayed(Duration.zero);
    gates['souer']!.complete();
    await first;
    await second;
    expect(audio.narratorId, 'hays');
    expect(audio.status, AudioStatus.playing);
    expect(player.playedFile, contains('hays'));
  });

  test('rapid chapter switches do not double-speak verses', () async {
    final audio = makeController();
    addTearDown(audio.dispose);
    await audio.setPreference(AudioSourcePreference.device);
    final first = audio.playRequest(chapter());
    await Future<void>.delayed(Duration.zero);
    final second = audio.playRequest(
      AudioChapterRequest(
        versionCode: 'eng-kjv2006',
        versionName: 'KJV',
        language: 'eng',
        bookCode: 'GEN',
        bookName: 'Genesis',
        chapter: 2,
        startVerse: 1,
        verses: const [SpokenVerse(1, 'Chapter two verse one')],
        englishAvailable: true,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(speech.spoken, isNot(contains('The earth was formless')));
    expect(speech.spoken.last, 'Chapter two verse one');
    speech.complete();
    await first;
    await second;
    speech.complete();
  });

  AudioChapterRequest chapterAt({
    required String bookCode,
    required String bookName,
    required int chapter,
    String version = 'engbsb',
    List<SpokenVerse> verses = const [SpokenVerse(1, 'Verse one')],
  }) => AudioChapterRequest(
    versionCode: version,
    versionName: version,
    language: 'eng',
    bookCode: bookCode,
    bookName: bookName,
    chapter: chapter,
    startVerse: 1,
    verses: verses,
    englishAvailable: true,
  );

  test(
    'falls back to device voice when eng-web human audio cannot be fetched',
    () async {
      final audio = makeController(
        downloader: (url, dest) async {
          throw const SocketException('offline');
        },
      );
      addTearDown(audio.dispose);
      player.failUrl = true;
      await audio.playRequest(
        chapterAt(
          bookCode: 'PSA',
          bookName: 'Psalm',
          chapter: 23,
          version: 'eng-web',
          verses: const [
            SpokenVerse(1, 'Yahweh is my shepherd; I shall lack nothing.'),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(audio.usingHuman, isFalse);
      expect(audio.status, AudioStatus.playing);
      expect(audio.note, contains('device voice'));
      expect(speech.spoken.single, contains('Yahweh'));
      speech.complete();
    },
  );

  test('plays eng-web from the WEBW URL and queues the next chapter', () async {
    final audio = makeController();
    addTearDown(audio.dispose);
    audio.peekChapter = (delta) async => chapterAt(
      bookCode: 'GEN',
      bookName: 'Genesis',
      chapter: 2,
      version: 'eng-web',
    );
    audio.stepChapter = (delta) async => chapterAt(
      bookCode: 'GEN',
      bookName: 'Genesis',
      chapter: 2,
      version: 'eng-web',
    );
    await audio.playRequest(
      chapterAt(
        bookCode: 'GEN',
        bookName: 'Genesis',
        chapter: 1,
        version: 'eng-web',
      ),
    );
    expect(audio.usingHuman, isTrue);
    expect(
      player.playedUrl,
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/01_Gen/GEN01.mp3',
    );
    expect(player.playedSources, hasLength(2));
    expect(
      player.playedSources.last.url,
      'https://publicdomainaudiobibles.com/content/mp3/WEBW/01_Gen/GEN02.mp3',
    );
    expect(audio.sourceLabel, 'Winfred W. Henson');
  });

  test(
    'queued human playback advances to the next chapter without stopping',
    () async {
      await cache.ensureReady();
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: 1)
          .writeAsBytes([1, 1, 1]);
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: 2)
          .writeAsBytes([2, 2, 2]);
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'EXO', chapter: 1)
          .writeAsBytes([3, 3, 3]);
      final audio = makeController();
      addTearDown(audio.dispose);
      var book = 'GEN';
      var chapterNo = 50;
      AudioChapterRequest currentReq() => chapterAt(
        bookCode: book,
        bookName: book == 'GEN' ? 'Genesis' : 'Exodus',
        chapter: chapterNo,
      );
      AudioChapterRequest? nextReq() {
        if (book == 'GEN' && chapterNo == 50) {
          return chapterAt(bookCode: 'EXO', bookName: 'Exodus', chapter: 1);
        }
        if (book == 'EXO' && chapterNo == 1) {
          return chapterAt(bookCode: 'EXO', bookName: 'Exodus', chapter: 2);
        }
        return null;
      }

      audio.peekChapter = (delta) async => nextReq();
      audio.stepChapter = (delta) async {
        final next = nextReq();
        if (next == null) return null;
        book = next.bookCode;
        chapterNo = next.chapter;
        return next;
      };
      await audio.playRequest(currentReq());
      expect(player.playedSources, hasLength(2));
      expect(player.playedSources.last.filePath, contains('EXO_1'));
      player.advanceQueue();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.current?.bookCode, 'EXO');
      expect(audio.current?.chapter, 1);
      expect(audio.status, AudioStatus.playing);
      expect(player.playing, isTrue);
      expect(player.playedSources.length, greaterThanOrEqualTo(2));
    },
  );

  test(
    'device voice autoplays the next chapter and stops after Revelation 22',
    () async {
      final audio = makeController();
      addTearDown(audio.dispose);
      await audio.setPreference(AudioSourcePreference.device);
      var chapterNo = 21;
      final stepped = <int>[];
      audio.stepChapter = (delta) async {
        if (chapterNo >= 22) {
          stepped.add(chapterNo);
          return null;
        }
        chapterNo += delta;
        stepped.add(chapterNo);
        return chapterAt(
          bookCode: 'REV',
          bookName: 'Revelation',
          chapter: chapterNo,
          version: 'eng-web',
          verses: [SpokenVerse(1, 'Revelation $chapterNo verse 1')],
        );
      };
      await audio.playRequest(
        chapterAt(
          bookCode: 'REV',
          bookName: 'Revelation',
          chapter: 21,
          version: 'eng-web',
          verses: const [SpokenVerse(1, 'Revelation 21 verse 1')],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(speech.spoken, ['Revelation 21 verse 1']);
      speech.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.current?.chapter, 22);
      expect(speech.spoken.last, 'Revelation 22 verse 1');
      speech.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.status, AudioStatus.idle);
      expect(audio.current?.chapter, 22);
      expect(stepped, [22, 22]);
      expect(stepped, isNot(contains(23)));
    },
  );

  test(
    'human playback stops after Revelation 22 without requesting chapter 23',
    () async {
      await cache.ensureReady();
      await cache
          .audioFile(versionCode: 'eng-web', bookCode: 'REV', chapter: 22)
          .writeAsBytes([9, 9, 9]);
      final audio = makeController();
      addTearDown(audio.dispose);
      final peeked = <String>[];
      audio.peekChapter = (delta) async {
        peeked.add('peek+$delta');
        return null;
      };
      audio.stepChapter = (delta) async {
        peeked.add('step+$delta');
        return null;
      };
      await audio.playRequest(
        chapterAt(
          bookCode: 'REV',
          bookName: 'Revelation',
          chapter: 22,
          version: 'eng-web',
        ),
      );
      expect(player.playedSources, hasLength(1));
      expect(player.playedFile, contains('webw_REV_22'));
      player.completeChapter();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.status, AudioStatus.idle);
      expect(audio.current?.chapter, 22);
      expect(peeked, isNot(contains('REV23')));
      expect(
        player.playedSources.any(
          (source) => (source.url ?? source.filePath ?? '').contains('REV_23'),
        ),
        isFalse,
      );
      expect(webwChapterAudioUrl('REV', 23), isNull);
    },
  );

  test('playback-time player errors fall back to device voice', () async {
    await cache.ensureReady();
    await cache
        .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: 1)
        .writeAsBytes([1, 1, 1]);
    final audio = makeController();
    addTearDown(audio.dispose);
    await audio.playRequest(chapter());
    expect(audio.usingHuman, isTrue);
    expect(audio.status, AudioStatus.playing);
    player.failPlayback();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(audio.usingHuman, isFalse);
    expect(audio.status, AudioStatus.playing);
    expect(audio.note, contains('device voice'));
    expect(speech.spoken, isNotEmpty);
    speech.complete();
  });

  test(
    'queued next-chapter playback errors fall back to device voice',
    () async {
      await cache.ensureReady();
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: 1)
          .writeAsBytes([1, 1, 1]);
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: 2)
          .writeAsBytes([2, 2, 2]);
      final audio = makeController();
      addTearDown(audio.dispose);
      var chapterNo = 1;
      audio.peekChapter = (delta) async => chapterAt(
        bookCode: 'GEN',
        bookName: 'Genesis',
        chapter: chapterNo + delta,
      );
      audio.stepChapter = (delta) async {
        chapterNo += delta;
        return chapterAt(
          bookCode: 'GEN',
          bookName: 'Genesis',
          chapter: chapterNo,
        );
      };
      await audio.playRequest(
        chapterAt(bookCode: 'GEN', bookName: 'Genesis', chapter: 1),
      );
      expect(player.playedSources, hasLength(2));
      player.advanceQueue();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.current?.chapter, 2);
      player.failPlayback();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.usingHuman, isFalse);
      expect(audio.current?.chapter, 2);
      expect(audio.note, contains('device voice'));
      expect(speech.spoken, isNotEmpty);
      speech.complete();
    },
  );

  test('restarting after autoplay stays on the requested chapter', () async {
    await cache.ensureReady();
    for (final n in [1, 2, 3, 5, 6]) {
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: n)
          .writeAsBytes([n, n, n]);
    }
    final audio = makeController();
    addTearDown(audio.dispose);
    var chapterNo = 1;
    audio.peekChapter = (delta) async => chapterAt(
      bookCode: 'GEN',
      bookName: 'Genesis',
      chapter: chapterNo + delta,
    );
    audio.stepChapter = (delta) async {
      chapterNo += delta;
      return chapterAt(
        bookCode: 'GEN',
        bookName: 'Genesis',
        chapter: chapterNo,
      );
    };
    await audio.playRequest(
      chapterAt(bookCode: 'GEN', bookName: 'Genesis', chapter: 1),
    );
    expect(player.playedSources.last.filePath, contains('GEN_2'));
    player.advanceQueue();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(audio.current?.chapter, 2);
    expect(player.currentIndex, 1);

    chapterNo = 5;
    await audio.playRequest(
      chapterAt(bookCode: 'GEN', bookName: 'Genesis', chapter: 5),
    );
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(audio.current?.chapter, 5);
    expect(chapterNo, 5);
    expect(player.playedSources, hasLength(2));
    expect(player.playedSources.first.filePath, contains('GEN_5'));
    expect(player.playedSources.last.filePath, contains('GEN_6'));
  });

  test('queued human playback can advance across two chapters', () async {
    await cache.ensureReady();
    for (final n in [1, 2, 3, 4]) {
      await cache
          .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: n)
          .writeAsBytes([n, n, n]);
    }
    final audio = makeController();
    addTearDown(audio.dispose);
    var chapterNo = 1;
    audio.peekChapter = (delta) async => chapterAt(
      bookCode: 'GEN',
      bookName: 'Genesis',
      chapter: chapterNo + delta,
    );
    audio.stepChapter = (delta) async {
      chapterNo += delta;
      return chapterAt(
        bookCode: 'GEN',
        bookName: 'Genesis',
        chapter: chapterNo,
      );
    };
    await audio.playRequest(
      chapterAt(bookCode: 'GEN', bookName: 'Genesis', chapter: 1),
    );
    expect(player.playedSources.last.filePath, contains('GEN_2'));
    player.advanceQueue();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(audio.current?.chapter, 2);
    expect(
      player.playedSources.any(
        (source) => (source.filePath ?? '').contains('GEN_3'),
      ),
      isTrue,
    );
    player.advanceQueue();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(audio.current?.chapter, 3);
    expect(audio.status, AudioStatus.playing);
    expect(
      player.playedSources.any(
        (source) => (source.filePath ?? '').contains('GEN_4'),
      ),
      isTrue,
    );
  });

  test('changes narrator, speed, and clears the cache', () async {
    final audio = makeController();
    addTearDown(audio.dispose);
    await cache.ensureReady();
    await cache
        .audioFile(versionCode: 'engbsb', bookCode: 'GEN', chapter: 1)
        .writeAsBytes([1, 2, 3, 4]);
    await audio.refreshCacheSize();
    expect(audio.cacheBytes, 4);
    await audio.setNarrator('hays');
    expect(audio.narratorId, 'hays');
    await audio.setSpeed(1.5);
    expect(audio.speed, 1.5);
    await audio.clearCache();
    expect(audio.cacheBytes, 0);
  });
}

/// Models just_audio on iOS and Android, where play() completes only after
/// pause, stop, or the end of the chapter.
class IosLikeFakePlayer extends FakePlayer {
  Completer<void>? _session;

  Future<void> _beginPlay() {
    _isPlaying = true;
    _session = Completer<void>();
    return _session!.future;
  }

  void _endPlay() {
    final session = _session;
    _session = null;
    if (session != null && !session.isCompleted) session.complete();
  }

  @override
  void completeChapter() {
    _endPlay();
    super.completeChapter();
  }

  @override
  void advanceQueue() {
    super.advanceQueue();
    if (_isPlaying) unawaited(_beginPlay());
  }

  @override
  Future<void> playUrl(String url) =>
      playSources([ChapterAudioSource.url(url)]);

  @override
  Future<void> playFile(String path) =>
      playSources([ChapterAudioSource.file(path)]);

  @override
  Future<void> playSources(List<ChapterAudioSource> sources) async {
    if (sources.any((s) => s.url != null) && failUrl) {
      throw const SocketException('offline');
    }
    playedSources
      ..clear()
      ..addAll(sources);
    _currentIndex = 0;
    playedUrl = sources.first.url;
    playedFile = sources.first.filePath;
    _index.add(0);
    _duration.add(duration);
    unawaited(_beginPlay());
  }

  @override
  Future<void> pause() async {
    _isPlaying = false;
    _endPlay();
  }

  @override
  Future<void> resume() async {
    unawaited(_beginPlay());
  }

  @override
  Future<void> stop() async {
    _isPlaying = false;
    _endPlay();
  }
}

class FakePlayer implements ChapterPlayer {
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<void>.broadcast();
  String? playedFile;
  String? playedUrl;
  bool failUrl = false;
  bool _isPlaying = false;
  Duration _pos = Duration.zero;

  void emitPosition(Duration value) {
    _pos = value;
    _position.add(value);
  }

  final playedSources = <ChapterAudioSource>[];
  final _index = StreamController<int>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  int _currentIndex = 0;

  void completeChapter() {
    if (_currentIndex + 1 < playedSources.length) {
      advanceQueue();
      return;
    }
    _isPlaying = false;
    _completed.add(null);
  }

  void advanceQueue() {
    if (_currentIndex + 1 >= playedSources.length) {
      completeChapter();
      return;
    }
    _currentIndex += 1;
    final source = playedSources[_currentIndex];
    playedUrl = source.url;
    playedFile = source.filePath;
    _pos = Duration.zero;
    _index.add(_currentIndex);
    _duration.add(duration);
  }

  void failPlayback() {
    _errors.add(const SocketException('offline'));
  }

  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration?> get durationStream => _duration.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<void> get completedStream => _completed.stream;
  @override
  Stream<int> get currentIndexStream => Stream<int>.multi((listener) {
    // just_audio's currentIndexStream is a BehaviorSubject: every new listener
    // immediately receives the latest index.
    listener.add(_currentIndex);
    final sub = _index.stream.listen(
      listener.add,
      onError: listener.addError,
      onDone: listener.close,
    );
    listener.onCancel = sub.cancel;
  });
  @override
  Stream<Object> get errorStream => _errors.stream;
  @override
  Duration get position => _pos;
  @override
  Duration? get duration => const Duration(seconds: 30);
  @override
  bool get playing => _isPlaying;
  @override
  int get currentIndex => _currentIndex;

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> playUrl(String url) =>
      playSources([ChapterAudioSource.url(url)]);

  @override
  Future<void> playFile(String path) =>
      playSources([ChapterAudioSource.file(path)]);

  @override
  Future<void> playSources(List<ChapterAudioSource> sources) async {
    if (sources.any((s) => s.url != null) && failUrl) {
      throw const SocketException('offline');
    }
    playedSources
      ..clear()
      ..addAll(sources);
    _currentIndex = 0;
    playedUrl = sources.first.url;
    playedFile = sources.first.filePath;
    _isPlaying = true;
    _index.add(0);
    _duration.add(duration);
  }

  @override
  Future<void> appendSource(ChapterAudioSource source) async {
    playedSources.add(source);
  }

  @override
  Future<void> pause() async {
    _isPlaying = false;
  }

  @override
  Future<void> resume() async {
    _isPlaying = true;
  }

  @override
  Future<void> seek(Duration position) async {
    _pos = position;
  }

  @override
  Future<void> stop() async {
    _isPlaying = false;
  }

  @override
  Future<void> dispose() async {
    await _position.close();
    await _duration.close();
    await _playing.close();
    await _completed.close();
    await _index.close();
    await _errors.close();
  }
}

class FakeSpeech implements SpeechEngine {
  final spoken = <String>[];
  Completer<void>? _done;

  void complete() {
    final done = _done;
    _done = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  @override
  Future<void> prepare({required double speed}) async {}

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
    _done = Completer<void>();
    await _done!.future;
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {
    complete();
  }

  @override
  void setCompletionHandler(void Function() handler) {}

  @override
  Future<void> dispose() async {}
}
