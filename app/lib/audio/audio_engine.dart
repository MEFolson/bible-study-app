import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

/// Platform audio session for spoken-word playback, including iOS lock-screen
/// continuation when UIBackgroundModes includes audio.
Future<void> configurePlaybackSession() async {
  if (kIsWeb) return;
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
  } catch (_) {
    // Tests and platforms without the plugin keep going.
  }
}

/// One chapter in a human-narration playlist: a remote MP3 or a cached file.
class ChapterAudioSource {
  final String? url;
  final String? filePath;
  const ChapterAudioSource.url(this.url) : filePath = null;
  const ChapterAudioSource.file(this.filePath) : url = null;

  bool get isFile => filePath != null;
}

abstract class ChapterPlayer {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;
  Stream<int> get currentIndexStream;
  Stream<Object> get errorStream;
  Duration get position;
  Duration? get duration;
  bool get playing;
  int get currentIndex;
  Future<void> setSpeed(double speed);
  Future<void> playUrl(String url);
  Future<void> playFile(String path);

  /// Load the current chapter and, when available, the next chapter so native
  /// playback can continue after the current MP3 ends, including on a locked
  /// iPhone screen.
  Future<void> playSources(List<ChapterAudioSource> sources);
  Future<void> appendSource(ChapterAudioSource source);
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);
  Future<void> stop();
  Future<void> dispose();
}

class JustAudioChapterPlayer implements ChapterPlayer {
  final AudioPlayer _player = AudioPlayer();
  final _completed = StreamController<void>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  StreamSubscription<PlayerState>? _sub;
  StreamSubscription<PlayerException>? _playerErrorSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  Object? _lastError;
  DateTime? _lastErrorAt;

  JustAudioChapterPlayer() {
    _sub = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _completed.add(null);
      }
    });
    // just_audio 0.10 reports player failures on errorStream. Those events are
    // derived from playbackEventStream error codes, not from stream onError.
    _playerErrorSub = _player.errorStream.listen(_emitError);
    _eventSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace _) {
        _emitError(e);
      },
    );
  }

  void _emitError(Object error) {
    if (_errors.isClosed) return;
    final now = DateTime.now();
    if (_lastError != null &&
        _lastErrorAt != null &&
        now.difference(_lastErrorAt!) < const Duration(milliseconds: 250) &&
        _lastError.toString() == error.toString()) {
      return;
    }
    _lastError = error;
    _lastErrorAt = now;
    _errors.add(error);
  }

  void _play() {
    unawaited(
      _player.play().catchError((Object e) {
        _emitError(e);
      }),
    );
  }

  AudioSource _audioSource(ChapterAudioSource source) {
    final path = source.filePath;
    if (path != null) return AudioSource.file(path);
    return AudioSource.uri(Uri.parse(source.url!));
  }

  @override
  Stream<Duration> get positionStream => _player.positionStream;
  @override
  Stream<Duration?> get durationStream => _player.durationStream;
  @override
  Stream<bool> get playingStream => _player.playingStream;
  @override
  Stream<void> get completedStream => _completed.stream;
  @override
  Stream<int> get currentIndexStream =>
      _player.currentIndexStream.map((index) => index ?? 0);
  @override
  Stream<Object> get errorStream => _errors.stream;
  @override
  Duration get position => _player.position;
  @override
  Duration? get duration => _player.duration;
  @override
  bool get playing => _player.playing;
  @override
  int get currentIndex => _player.currentIndex ?? 0;

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> playUrl(String url) =>
      playSources([ChapterAudioSource.url(url)]);

  @override
  Future<void> playFile(String path) =>
      playSources([ChapterAudioSource.file(path)]);

  @override
  Future<void> playSources(List<ChapterAudioSource> sources) async {
    if (sources.isEmpty) {
      throw ArgumentError('sources must not be empty');
    }
    await _player.setAudioSources([
      for (final source in sources) _audioSource(source),
    ]);
    // just_audio's play() completes only when playback pauses, stops, or ends
    // on iOS and Android. Waiting here would leave the controller in loading.
    _play();
  }

  @override
  Future<void> appendSource(ChapterAudioSource source) {
    return _player.addAudioSource(_audioSource(source));
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() async {
    _play();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    await _playerErrorSub?.cancel();
    await _eventSub?.cancel();
    await _completed.close();
    await _errors.close();
    await _player.dispose();
  }
}

abstract class SpeechEngine {
  Future<void> prepare({required double speed});
  Future<void> speak(String text);
  Future<void> pause();
  Future<void> stop();
  void setCompletionHandler(void Function() handler);
  Future<void> dispose();
}

class FlutterTtsEngine implements SpeechEngine {
  final FlutterTts _tts = FlutterTts();
  void Function()? _onComplete;

  @override
  Future<void> prepare({required double speed}) async {
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(_ttsRate(speed));
    await _tts.awaitSpeakCompletion(true);
    if (!kIsWeb && Platform.isIOS) {
      await _tts.setSharedInstance(true);
      await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
        IosTextToSpeechAudioCategoryOptions.allowBluetooth,
        IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
      ], IosTextToSpeechAudioMode.spokenAudio);
    }
    _tts.setCompletionHandler(() => _onComplete?.call());
  }

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> pause() => _tts.pause();

  @override
  Future<void> stop() => _tts.stop();

  @override
  void setCompletionHandler(void Function() handler) {
    _onComplete = handler;
  }

  @override
  Future<void> dispose() => _tts.stop();

  double _ttsRate(double speed) {
    if (!kIsWeb && Platform.isIOS) {
      return (0.5 * speed).clamp(0.1, 1.0);
    }
    return speed.clamp(0.1, 2.0);
  }
}
