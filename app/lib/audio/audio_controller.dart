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

class _QueuedHuman {
  final AudioChapterRequest request;
  final String url;
  final ChapterAudioSource source;
  const _QueuedHuman({
    required this.request,
    required this.url,
    required this.source,
  });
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
typedef ChapterPeeker = Future<AudioChapterRequest?> Function(int delta);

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
  ChapterPeeker? peekChapter;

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
  StreamSubscription<int>? _indexSub;
  StreamSubscription<Object>? _errorSub;
  int _speakIndex = 0;
  int _generation = 0;
  int _playlistIndex = 0;
  int _playlistLength = 0;
  bool _playlistArmed = false;
  bool _advancing = false;
  bool _playbackErrorFallback = false;
  bool _handlingPlaybackError = false;
  bool _disposed = false;
  AudioChapterRequest? _queuedNext;

  static const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];

  bool get isActive =>
      status == AudioStatus.playing ||
      status == AudioStatus.paused ||
      status == AudioStatus.loading;

  bool _stale(int gen) => _disposed || gen != _generation;

  String get sourceLabel {
    if (usingHuman && current != null) {
      return humanNarrationLabel(current!.versionCode, narratorId: narratorId);
    }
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
    await stop(hide: false);
    final cache = await _ensureCache();
    try {
      await cache.clear();
    } catch (_) {
      // Windows may keep the last MP3 locked until the player releases it.
    }
    cacheBytes = await cache.sizeBytes();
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
    final gen = ++_generation;
    final forceDevice = _playbackErrorFallback;
    _playbackErrorFallback = false;
    current = request;
    visible = true;
    error = null;
    note = null;
    currentVerse = startVerse ?? request.startVerse;
    status = AudioStatus.loading;
    notifyListeners();
    await _stopEngines();
    if (_stale(gen)) return;

    if (!request.englishAvailable || request.language != 'eng') {
      if (_stale(gen)) return;
      status = AudioStatus.idle;
      error = 'Audio is available for English translations. Open an English text, or use parallel view.';
      notifyListeners();
      return;
    }
    if (request.verses.isEmpty) {
      if (_stale(gen)) return;
      status = AudioStatus.idle;
      error = 'No text for this chapter in the chosen translation.';
      notifyListeners();
      return;
    }

    await configurePlaybackSession();
    if (_stale(gen)) return;
    final wantHuman =
        !forceDevice &&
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
      final played = await _playHuman(request, currentVerse ?? 1, gen);
      if (_stale(gen) || played) return;
    } else if (forceDevice) {
      note = isWebClassicVersion(request.versionCode)
          ? 'Winfred W. Henson’s recording is unavailable for this chapter. Using device voice.'
          : 'Human narration is unavailable offline for this chapter. Using device voice.';
    } else if (preference == AudioSourcePreference.human &&
        !hasHumanAudio(request.versionCode)) {
      note =
          'Human narration is available for BSB and WEB. Using device voice.';
    } else if (preference != AudioSourcePreference.device &&
        isWebClassicVersion(request.versionCode) &&
        humanChapterAudioUrl(
              versionCode: request.versionCode,
              bookCode: request.bookCode,
              chapter: request.chapter,
              narratorId: narratorId,
            ) ==
            null) {
      note = 'Winfred W. Henson’s recording covers Genesis to Revelation. Using device voice.';
    }

    if (_stale(gen)) return;
    await _playDevice(request, currentVerse ?? request.verses.first.verse, gen);
  }

  Future<bool> _playHuman(
    AudioChapterRequest request,
    int startVerse,
    int gen,
  ) async {
    final url = humanChapterAudioUrl(
      versionCode: request.versionCode,
      bookCode: request.bookCode,
      chapter: request.chapter,
      narratorId: narratorId,
    );
    if (url == null) return false;
    final cache = await _ensureCache();
    if (_stale(gen)) return false;
    File? file = await cache.existingAudio(
      versionCode: request.versionCode,
      bookCode: request.bookCode,
      chapter: request.chapter,
      narratorId: narratorId,
    );
    if (_stale(gen)) return false;
    try {
      if (_stale(gen)) return false;
      final player = _player ??= playerFactory();
      await player.setSpeed(speed);
      if (_stale(gen)) return false;
      _listenPlayer(player, gen);
      usingHuman = true;
      _timings = await _loadTimings(request, gen);
      if (_stale(gen)) return false;
      ChapterAudioSource currentSource;
      if (file != null) {
        currentSource = ChapterAudioSource.file(file.path);
      } else {
        currentSource = ChapterAudioSource.url(url);
      }
      final queued = await _nextHumanSource(request, gen);
      if (_stale(gen)) return false;
      final sources = <ChapterAudioSource>[
        currentSource,
        if (queued != null) queued.source,
      ];
      try {
        await player.playSources(sources);
        if (_stale(gen)) return false;
        if (file == null) {
          unawaited(_cacheInBackground(request, url, cache, gen));
        }
      } catch (_) {
        if (_stale(gen)) return false;
        if (file != null) rethrow;
        final dest = cache.audioFile(
          versionCode: request.versionCode,
          bookCode: request.bookCode,
          chapter: request.chapter,
          narratorId: narratorId,
        );
        await cache.downloadOnce(Uri.parse(url), dest, downloader: downloader);
        if (_stale(gen)) return false;
        file = dest;
        currentSource = ChapterAudioSource.file(dest.path);
        await player.playSources([
          currentSource,
          if (queued != null) queued.source,
        ]);
      }
      if (_stale(gen)) return false;
      _playlistIndex = 0;
      _playlistLength = sources.length;
      _playlistArmed = true;
      _queuedNext = queued?.request;
      if (queued != null && !queued.source.isFile) {
        unawaited(_cacheInBackground(queued.request, queued.url, cache, gen));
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
      if (_stale(gen)) return false;
      status = AudioStatus.playing;
      currentVerse = startVerse;
      notifyListeners();
      return true;
    } catch (_) {
      if (_stale(gen)) return false;
      usingHuman = false;
      note = isWebClassicVersion(request.versionCode)
          ? 'Winfred W. Henson’s recording is unavailable for this chapter. Using device voice.'
          : 'Human narration is unavailable offline for this chapter. Using device voice.';
      return false;
    }
  }

  Future<_QueuedHuman?> _nextHumanSource(
    AudioChapterRequest request,
    int gen,
  ) async {
    final peeker = peekChapter;
    if (peeker == null) return null;
    final next = await peeker(1);
    if (_stale(gen) || next == null || next.verses.isEmpty) return null;
    if (next.versionCode != request.versionCode) return null;
    final nextUrl = humanChapterAudioUrl(
      versionCode: next.versionCode,
      bookCode: next.bookCode,
      chapter: next.chapter,
      narratorId: narratorId,
    );
    if (nextUrl == null) return null;
    final cache = await _ensureCache();
    if (_stale(gen)) return null;
    final cached = await cache.existingAudio(
      versionCode: next.versionCode,
      bookCode: next.bookCode,
      chapter: next.chapter,
      narratorId: narratorId,
    );
    if (_stale(gen)) return null;
    return _QueuedHuman(
      request: next,
      url: nextUrl,
      source: cached != null
          ? ChapterAudioSource.file(cached.path)
          : ChapterAudioSource.url(nextUrl),
    );
  }

  Future<void> _playDevice(
    AudioChapterRequest request,
    int startVerse,
    int gen,
  ) async {
    if (_stale(gen)) return;
    usingHuman = false;
    _timings = null;
    final speech = _speech ??= speechFactory();
    await speech.prepare(speed: speed);
    if (_stale(gen)) return;
    _speakIndex = request.verses.indexWhere((v) => v.verse >= startVerse);
    if (_speakIndex < 0) _speakIndex = 0;
    currentVerse = request.verses[_speakIndex].verse;
    status = AudioStatus.playing;
    notifyListeners();
    unawaited(_speakCurrent(gen));
  }

  Future<void> _speakCurrent(int gen) async {
    final request = current;
    final speech = _speech;
    if (_stale(gen) || request == null || speech == null) return;
    if (_speakIndex < 0 || _speakIndex >= request.verses.length) {
      await _onChapterFinished(gen);
      return;
    }
    currentVerse = request.verses[_speakIndex].verse;
    notifyListeners();
    try {
      await speech.speak(request.verses[_speakIndex].text);
    } catch (e) {
      if (_stale(gen)) return;
      status = AudioStatus.idle;
      error = 'Device voice could not start: $e';
      notifyListeners();
      return;
    }
    if (_stale(gen) || status != AudioStatus.playing || usingHuman) return;
    _speakIndex += 1;
    await _speakCurrent(gen);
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
    final gen = _generation;
    status = AudioStatus.playing;
    notifyListeners();
    if (usingHuman) {
      await _player?.resume();
    } else {
      unawaited(_speakCurrent(gen));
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
    final gen = _generation;
    final next = await stepper(delta);
    if (_stale(gen) || next == null) return;
    await playRequest(
      next,
      startVerse: next.verses.isEmpty ? 1 : next.verses.first.verse,
    );
  }

  Future<void> stop({bool hide = true}) async {
    _generation++;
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

  Future<void> _onChapterFinished(int gen) async {
    if (_stale(gen) || _advancing) return;
    _advancing = true;
    try {
      await configurePlaybackSession();
      if (_stale(gen)) return;
      final stepper = stepChapter;
      if (stepper == null) {
        await stop(hide: false);
        return;
      }
      final next = await stepper(1);
      if (_stale(gen)) return;
      if (next == null || next.verses.isEmpty) {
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

  Future<void> _onQueuedChapterStarted(int gen, int index) async {
    if (_stale(gen) || _advancing) return;
    if (index <= _playlistIndex) return;
    _advancing = true;
    try {
      final stepper = stepChapter;
      AudioChapterRequest? next = _queuedNext;
      if (stepper != null) {
        next = await stepper(1) ?? next;
      }
      if (_stale(gen)) return;
      if (next == null || next.verses.isEmpty) {
        await stop(hide: false);
        return;
      }
      _playlistIndex = index;
      current = next;
      currentVerse = next.verses.first.verse;
      position = Duration.zero;
      usingHuman = true;
      status = AudioStatus.playing;
      _timings = await _loadTimings(next, gen);
      if (_stale(gen)) return;
      notifyListeners();
      await _appendFollowingChapter(next, gen);
    } finally {
      _advancing = false;
    }
  }

  Future<void> _appendFollowingChapter(
    AudioChapterRequest request,
    int gen,
  ) async {
    final player = _player;
    if (player == null || _stale(gen)) return;
    if (_playlistLength > _playlistIndex + 1) return;
    final queued = await _nextHumanSource(request, gen);
    if (_stale(gen) || queued == null) {
      _queuedNext = null;
      return;
    }
    try {
      await player.appendSource(queued.source);
      if (_stale(gen)) return;
      _playlistLength += 1;
      _queuedNext = queued.request;
      if (!queued.source.isFile) {
        final cache = await _ensureCache();
        if (_stale(gen)) return;
        unawaited(_cacheInBackground(queued.request, queued.url, cache, gen));
      }
    } catch (_) {
      _queuedNext = queued.request;
    }
  }

  Future<void> _onHumanPlaybackError(int gen) async {
    if (_stale(gen) || !usingHuman || _handlingPlaybackError) return;
    final request = current;
    if (request == null) return;
    _handlingPlaybackError = true;
    try {
      _playbackErrorFallback = true;
      await playRequest(request, startVerse: currentVerse ?? 1);
    } finally {
      _handlingPlaybackError = false;
    }
  }

  void _listenPlayer(ChapterPlayer player, int gen) {
    _posSub?.cancel();
    _durSub?.cancel();
    _doneSub?.cancel();
    _indexSub?.cancel();
    _errorSub?.cancel();
    _posSub = player.positionStream.listen((p) {
      if (_stale(gen)) return;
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
      if (_stale(gen)) return;
      duration = d ?? Duration.zero;
      notifyListeners();
    });
    _indexSub = player.currentIndexStream.listen((index) {
      if (_stale(gen) || !_playlistArmed) return;
      if (index > _playlistIndex) {
        unawaited(_onQueuedChapterStarted(gen, index));
      }
    });
    _errorSub = player.errorStream.listen((_) {
      if (_stale(gen)) return;
      unawaited(_onHumanPlaybackError(gen));
    });
    _doneSub = player.completedStream.listen((_) {
      if (_stale(gen)) return;
      unawaited(_onChapterFinished(gen));
    });
  }

  Future<ChapterTimings?> _loadTimings(
    AudioChapterRequest request,
    int gen,
  ) async {
    if (!isBsbVersion(request.versionCode)) return null;
    final cache = await _ensureCache();
    if (_stale(gen)) return null;
    final cached = cache.timingsFile(
      bookCode: request.bookCode,
      chapter: request.chapter,
      narratorId: narratorId,
    );
    if (await cached.exists()) {
      if (_stale(gen)) return null;
      return parseTimingsJson(await cached.readAsString());
    }
    for (final url in [
      bsbTimingsUrl(request.bookCode, request.chapter, narratorId),
      if (narratorId == 'souer' || narratorId == 'hays')
        bsbFallbackTimingsUrl(request.bookCode, request.chapter, narratorId),
    ]) {
      try {
        final body = await textFetcher(Uri.parse(url));
        if (_stale(gen)) return null;
        if (body == null) continue;
        final parsed = parseTimingsJson(body);
        if (parsed == null) continue;
        await cache.writeTimings(cached, body);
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
    int gen,
  ) async {
    try {
      final dest = cache.audioFile(
        versionCode: request.versionCode,
        bookCode: request.bookCode,
        chapter: request.chapter,
        narratorId: narratorId,
      );
      await cache.downloadOnce(Uri.parse(url), dest, downloader: downloader);
      if (_stale(gen)) return;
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
    await _indexSub?.cancel();
    await _errorSub?.cancel();
    _posSub = null;
    _durSub = null;
    _doneSub = null;
    _indexSub = null;
    _errorSub = null;
    _playlistIndex = 0;
    _playlistLength = 0;
    _playlistArmed = false;
    _queuedNext = null;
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
    _generation++;
    unawaited(_player?.dispose() ?? Future.value());
    unawaited(_speech?.dispose() ?? Future.value());
    super.dispose();
  }
}
