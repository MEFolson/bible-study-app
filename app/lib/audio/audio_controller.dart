import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/user_repository.dart';
import 'audio_cache.dart';
import 'audio_catalog.dart';
import 'audio_engine.dart';
import 'audio_timings.dart';

enum AudioStatus { idle, loading, playing, paused }

enum AudioSourcePreference { auto, human, device }

class SpokenVerse {
  final int verse;
  final String text;
  const SpokenVerse(this.verse, this.text);
}

class AudioChapterRequest {
  final String versionCode;
  final String versionName;
  final String language;
  final String bookCode;
  final String bookName;
  final int chapter;
  final int startVerse;
  final List<SpokenVerse> verses;
  final bool englishAvailable;
  const AudioChapterRequest({
    required this.versionCode,
    required this.versionName,
    required this.language,
    required this.bookCode,
    required this.bookName,
    required this.chapter,
    required this.startVerse,
    required this.verses,
    required this.englishAvailable,
  });
}

typedef ChapterLoader = Future<AudioChapterRequest?> Function();
typedef ChapterStepper = Future<AudioChapterRequest?> Function(int delta);

/// Playback state for the reader. Human MP3s are cached; device voice is the
/// offline fallback and the default for translations without a recording.
class AudioController extends ChangeNotifier {
  final UserRepository user;
  final ChapterPlayer Function() playerFactory;
  final SpeechEngine Function() speechFactory;
  final Future<AudioCache> Function() cacheFactory;
  final Future<void> Function(Uri url, File dest) downloader;
  final Future<String?> Function(Uri url) textFetcher;

  AudioController({
    required this.user,
    ChapterPlayer Function()? playerFactory,
    SpeechEngine Function()? speechFactory,
    Future<AudioCache> Function()? cacheFactory,
    Future<void> Function(Uri url, File dest)? downloader,
    Future<String?> Function(Uri url)? textFetcher,
  }) : playerFactory = playerFactory ?? JustAudioChapterPlayer.new,
       speechFactory = speechFactory ?? FlutterTtsEngine.new,
       cacheFactory = cacheFactory ?? _defaultCache,
       downloader = downloader ?? downloadToFile,
       textFetcher = textFetcher ?? downloadText;

  static Future<AudioCache> _defaultCache() async {
    final support = await getApplicationSupportDirectory();
    final cache = AudioCache(
      Directory('${support.path}${Platform.pathSeparator}audio_cache'),
    );
    await cache.ensureReady();
    return cache;
  }

  ChapterLoader? loadCurrent;
  ChapterStepper? stepChapter;

  AudioStatus status = AudioStatus.idle;
  AudioSourcePreference preference = AudioSourcePreference.auto;
  String narratorId = defaultBsbNarratorId;
  double speed = 1.0;
  bool usingHuman = false;
  bool visible = false;
  String? note;
  String? error;
  int? currentVerse;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  AudioChapterRequest? current;
  int cacheBytes = 0;

  ChapterPlayer? _player;
  SpeechEngine? _speech;
  AudioCache? _cache;
  ChapterTimings? _timings;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<void>? _doneSub;
  int _speakIndex = 0;
  bool _advancing = false;
  bool _disposed = false;

  static const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];

  bool get isActive =>
      status == AudioStatus.playing ||
      status == AudioStatus.paused ||
      status == AudioStatus.loading;

  String get sourceLabel {
    if (usingHuman && current != null && isBsbVersion(current!.versionCode)) {
      return narratorById(narratorId).name;
    }
    if (usingHuman) return 'Human narration';
    return 'Device voice';
  }

  void restoreSettings() {
    preference = switch (user.get('audio_source')) {
      'human' => AudioSourcePreference.human,
      'device' => AudioSourcePreference.device,
      _ => AudioSourcePreference.auto,
    };
    narratorId = user.get('audio_narrator') ?? defaultBsbNarratorId;
    if (!bsbNarrators.any((n) => n.id == narratorId)) {
      narratorId = defaultBsbNarratorId;
    }
    speed = double.tryParse(user.get('audio_speed') ?? '') ?? 1.0;
    if (!speeds.contains(speed)) speed = 1.0;
  }

  Future<void> refreshCacheSize() async {
    final cache = await _ensureCache();
    cacheBytes = await cache.sizeBytes();
    notifyListeners();
  }

  Future<void> clearCache() async {
    final cache = await _ensureCache();
    await cache.clear();
    cacheBytes = 0;
    notifyListeners();
  }

  Future<void> setPreference(AudioSourcePreference value) async {
    preference = value;
    user.set('audio_source', value.name);
    notifyListeners();
    if (isActive) await playCurrent(startVerse: currentVerse);
  }

  Future<void> setNarrator(String id) async {
    narratorId = narratorById(id).id;
    user.set('audio_narrator', narratorId);
    notifyListeners();
    if (isActive && current != null && isBsbVersion(current!.versionCode)) {
      await playCurrent(startVerse: currentVerse);
    }
  }

  Future<void> setSpeed(double value) async {
    speed = value;
    user.set('audio_speed', '$speed');
    await _player?.setSpeed(speed);
    if (!usingHuman && status == AudioStatus.playing) {
      await _speech?.prepare(speed: speed);
    }
    notifyListeners();
  }

  Future<void> playCurrent({int? startVerse}) async {
    final loader = loadCurrent;
    if (loader == null) return;
    final request = await loader();
    if (request == null) return;
    await playRequest(request, startVerse: startVerse ?? request.startVerse);
  }

  Future<void> playRequest(
    AudioChapterRequest request, {
    int? startVerse,
  }) async {
    current = request;
    visible = true;
    error = null;
    note = null;
    currentVerse = startVerse ?? request.startVerse;
    status = AudioStatus.loading;
    notifyListeners();

    if (!request.englishAvailable || request.language != 'eng') {
      status = AudioStatus.idle;
      error = 'Audio is available for English translations. Open an English text, or use parallel view.';
      notifyListeners();
      return;
    }
    if (request.verses.isEmpty) {
      status = AudioStatus.idle;
      error = 'No text for this chapter in the chosen translation.';
      notifyListeners();
      return;
    }

    await configurePlaybackSession();
    final wantHuman =
        preference != AudioSourcePreference.device &&
        hasHumanAudio(request.versionCode) &&
        humanChapterAudioUrl(
              versionCode: request.versionCode,
              bookCode: request.bookCode,
              chapter: request.chapter,
              narratorId: narratorId,
            ) !=
            null;

    if (wantHuman) {
      final played = await _playHuman(request, currentVerse ?? 1);
      if (played) return;
    } else if (preference == AudioSourcePreference.human &&
        !hasHumanAudio(request.versionCode)) {
      note =
          'Human narration is available for BSB and WEB. Using device voice.';
    }

    await _playDevice(request, currentVerse ?? request.verses.first.verse);
  }

  Future<bool> _playHuman(AudioChapterRequest request, int startVerse) async {
    final url = humanChapterAudioUrl(
      versionCode: request.versionCode,
      bookCode: request.bookCode,
      chapter: request.chapter,
      narratorId: narratorId,
    );
    if (url == null) return false;
    final cache = await _ensureCache();
    File? file = await cache.existingAudio(
      versionCode: request.versionCode,
      bookCode: request.bookCode,
      chapter: request.chapter,
      narratorId: narratorId,
    );
    try {
      await _stopEngines();
      final player = _player ??= playerFactory();
      await player.setSpeed(speed);
      _listenPlayer(player);
      usingHuman = true;
      _timings = await _loadTimings(request);
      if (file != null) {
        await player.playFile(file.path);
      } else {
        try {
          await player.playUrl(url);
          unawaited(_cacheInBackground(request, url, cache));
        } catch (_) {
          final dest = cache.audioFile(
            versionCode: request.versionCode,
            bookCode: request.bookCode,
            chapter: request.chapter,
            narratorId: narratorId,
          );
          await downloader(Uri.parse(url), dest);
          file = dest;
          await player.playFile(dest.path);
        }
      }
      if (startVerse > 1 ||
          (startVerse == 1 && request.verses.first.verse == 0)) {
        final start = _timings?.startOfVerse(startVerse, [
          for (final v in request.verses) v.verse,
        ]);
        if (start != null && start > 0) {
          await player.seek(Duration(milliseconds: (start * 1000).round()));
        }
      }
      status = AudioStatus.playing;
      currentVerse = startVerse;
      notifyListeners();
      return true;
    } catch (_) {
      usingHuman = false;
      note = 'Human narration is unavailable offline for this chapter. Using device voice.';
      return false;
    }
  }

  Future<void> _playDevice(AudioChapterRequest request, int startVerse) async {
    await _stopEngines(keepSpeech: false);
    usingHuman = false;
    _timings = null;
    final speech = _speech ??= speechFactory();
    await speech.prepare(speed: speed);
    _speakIndex = request.verses.indexWhere((v) => v.verse >= startVerse);
    if (_speakIndex < 0) _speakIndex = 0;
    currentVerse = request.verses[_speakIndex].verse;
    status = AudioStatus.playing;
    notifyListeners();
    unawaited(_speakCurrent());
  }

  Future<void> _speakCurrent() async {
    final request = current;
    final speech = _speech;
    if (request == null || speech == null) return;
    if (_speakIndex < 0 || _speakIndex >= request.verses.length) {
      await _onChapterFinished();
      return;
    }
    currentVerse = request.verses[_speakIndex].verse;
    notifyListeners();
    try {
      await speech.speak(request.verses[_speakIndex].text);
    } catch (e) {
      status = AudioStatus.idle;
      error = 'Device voice could not start: $e';
      notifyListeners();
      return;
    }
    if (_disposed || status != AudioStatus.playing || usingHuman) return;
    _speakIndex += 1;
    await _speakCurrent();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (status == AudioStatus.playing) {
      await pause();
    } else if (status == AudioStatus.paused) {
      await resume();
    } else {
      await playCurrent(startVerse: currentVerse);
    }
  }

  Future<void> pause() async {
    status = AudioStatus.paused;
    notifyListeners();
    if (usingHuman) {
      await _player?.pause();
    } else {
      await _speech?.pause();
      // Android pause is unreliable below API 26; stop keeps the verse index.
      if (!kIsWeb && Platform.isAndroid) {
        await _speech?.stop();
      }
    }
  }

  Future<void> resume() async {
    status = AudioStatus.playing;
    notifyListeners();
    if (usingHuman) {
      await _player?.resume();
    } else {
      unawaited(_speakCurrent());
    }
  }

  Future<void> seekFraction(double fraction) async {
    if (!usingHuman || duration == Duration.zero) return;
    final ms = (duration.inMilliseconds * fraction.clamp(0.0, 1.0)).round();
    await _player?.seek(Duration(milliseconds: ms));
  }

  Future<void> skipChapter(int delta) async {
    final stepper = stepChapter;
    if (stepper == null) return;
    final next = await stepper(delta);
    if (next == null) return;
    await playRequest(
      next,
      startVerse: next.verses.isEmpty ? 1 : next.verses.first.verse,
    );
  }

  Future<void> stop({bool hide = true}) async {
    await _stopEngines();
    if (_disposed) return;
    status = AudioStatus.idle;
    usingHuman = false;
    currentVerse = null;
    position = Duration.zero;
    duration = Duration.zero;
    if (hide) visible = false;
    notifyListeners();
  }

  Future<void> _onChapterFinished() async {
    if (_disposed || _advancing) return;
    _advancing = true;
    try {
      final stepper = stepChapter;
      if (stepper == null) {
        await stop(hide: false);
        return;
      }
      final next = await stepper(1);
      if (next == null) {
        await stop(hide: false);
        return;
      }
      await playRequest(
        next,
        startVerse: next.verses.isEmpty ? 1 : next.verses.first.verse,
      );
    } finally {
      _advancing = false;
    }
  }

  void _listenPlayer(ChapterPlayer player) {
    _posSub?.cancel();
    _durSub?.cancel();
    _doneSub?.cancel();
    _posSub = player.positionStream.listen((p) {
      position = p;
      final request = current;
      if (request != null && _timings != null) {
        currentVerse = _timings!.verseAt(p.inMilliseconds / 1000.0, [
          for (final v in request.verses) v.verse,
        ]);
      }
      notifyListeners();
    });
    _durSub = player.durationStream.listen((d) {
      duration = d ?? Duration.zero;
      notifyListeners();
    });
    _doneSub = player.completedStream.listen((_) {
      unawaited(_onChapterFinished());
    });
  }

  Future<ChapterTimings?> _loadTimings(AudioChapterRequest request) async {
    if (!isBsbVersion(request.versionCode)) return null;
    final cache = await _ensureCache();
    final cached = cache.timingsFile(
      bookCode: request.bookCode,
      chapter: request.chapter,
      narratorId: narratorId,
    );
    if (await cached.exists()) {
      return parseTimingsJson(await cached.readAsString());
    }
    for (final url in [
      bsbTimingsUrl(request.bookCode, request.chapter, narratorId),
      if (narratorId == 'souer' || narratorId == 'hays')
        bsbFallbackTimingsUrl(request.bookCode, request.chapter, narratorId),
    ]) {
      try {
        final body = await textFetcher(Uri.parse(url));
        if (body == null) continue;
        final parsed = parseTimingsJson(body);
        if (parsed == null) continue;
        await cached.writeAsString(body);
        return parsed;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Future<void> _cacheInBackground(
    AudioChapterRequest request,
    String url,
    AudioCache cache,
  ) async {
    try {
      final dest = cache.audioFile(
        versionCode: request.versionCode,
        bookCode: request.bookCode,
        chapter: request.chapter,
        narratorId: narratorId,
      );
      if (await dest.exists()) return;
      await downloader(Uri.parse(url), dest);
      cacheBytes = await cache.sizeBytes();
      notifyListeners();
    } catch (_) {
      // Streaming already succeeded; caching can retry next time.
    }
  }

  Future<AudioCache> _ensureCache() async {
    return _cache ??= await cacheFactory();
  }

  Future<void> _stopEngines({bool keepSpeech = true}) async {
    await _posSub?.cancel();
    await _durSub?.cancel();
    await _doneSub?.cancel();
    _posSub = null;
    _durSub = null;
    _doneSub = null;
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _speech?.stop();
    } catch (_) {}
    if (!keepSpeech) {
      // Keep the engine instance; just stop speaking.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_player?.dispose() ?? Future.value());
    unawaited(_speech?.dispose() ?? Future.value());
    super.dispose();
  }
}
