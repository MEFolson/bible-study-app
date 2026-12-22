import 'dart:async';
import 'dart:io';

import 'package:bible_study/audio/audio_cache.dart';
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

  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration?> get durationStream => _duration.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<void> get completedStream => _completed.stream;
  @override
  Duration get position => _pos;
  @override
  Duration? get duration => const Duration(seconds: 30);
  @override
  bool get playing => _isPlaying;

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> playUrl(String url) async {
    if (failUrl) throw const SocketException('offline');
    playedUrl = url;
    _isPlaying = true;
    _duration.add(duration);
  }

  @override
  Future<void> playFile(String path) async {
    playedFile = path;
    _isPlaying = true;
    _duration.add(duration);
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
