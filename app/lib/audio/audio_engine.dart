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

abstract class ChapterPlayer {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;
  Duration get position;
  Duration? get duration;
  bool get playing;
  Future<void> setSpeed(double speed);
  Future<void> playUrl(String url);
  Future<void> playFile(String path);
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);
  Future<void> stop();
  Future<void> dispose();
}

class JustAudioChapterPlayer implements ChapterPlayer {
  final AudioPlayer _player = AudioPlayer();
  final _completed = StreamController<void>.broadcast();
  StreamSubscription<PlayerState>? _sub;

  JustAudioChapterPlayer() {
    _sub = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _completed.add(null);
      }
    });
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
  Duration get position => _player.position;
  @override
  Duration? get duration => _player.duration;
  @override
  bool get playing => _player.playing;

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> playUrl(String url) async {
    await _player.setUrl(url);
    // just_audio's play() completes only when playback pauses, stops, or ends
    // on iOS and Android. Waiting here would leave the controller in loading.
    unawaited(_player.play().catchError((_) {}));
  }

  @override
  Future<void> playFile(String path) async {
    await _player.setFilePath(path);
    unawaited(_player.play().catchError((_) {}));
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() async {
    unawaited(_player.play().catchError((_) {}));
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    await _completed.close();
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
