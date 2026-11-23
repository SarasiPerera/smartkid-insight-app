import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'tts_service.dart';

/// How the spoken prompt was delivered for the current question.
enum QuestionAudioMode { none, mp3, tts }

/// Plays the spoken Sinhala prompt for a question.
///
/// Order of preference:
///   1. Bundled recording  assets/audio/questions/<questionId>.mp3
///   2. Device Sinhala text-to-speech (only if a Sinhala voice is installed)
///   3. Nothing (the screen still shows the written prompt)
class QuestionAudioService {
  QuestionAudioService({TtsService? tts}) : _tts = tts {
    _player.onPlayerStateChanged.listen((state) {
      if (_mode == QuestionAudioMode.mp3) {
        isPlaying.value = state == PlayerState.playing;
      }
    });

    _player.onPlayerComplete.listen((_) {
      if (_mode == QuestionAudioMode.mp3) {
        isPlaying.value = false;
      }
    });

    _tts?.speaking.addListener(() {
      if (_mode == QuestionAudioMode.tts) {
        isPlaying.value = _tts.speaking.value;
      }
    });
  }

  final AudioPlayer _player = AudioPlayer();
  final TtsService? _tts;

  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);

  final Map<String, bool> _assetExists = {};
  QuestionAudioMode _mode = QuestionAudioMode.none;

  /// Delivery mode of the most recent prompt (stored with each response).
  QuestionAudioMode get mode => _mode;

  Future<bool> _hasAsset(String key) async {
    final cached = _assetExists[key];
    if (cached != null) return cached;

    try {
      await rootBundle.load(key);
      _assetExists[key] = true;
    } catch (_) {
      _assetExists[key] = false;
    }
    return _assetExists[key]!;
  }

  /// Plays the prompt for [questionId]. [fallbackText] is spoken with the
  /// device TTS only when no recording exists. Returns true if audio started.
  Future<bool> playQuestion(
    String questionId, {
    String? fallbackText,
  }) async {
    await _stopAll();

    final assetKey = 'assets/audio/questions/$questionId.mp3';
    if (await _hasAsset(assetKey)) {
      try {
        _mode = QuestionAudioMode.mp3;
        await _player.play(
          AssetSource('audio/questions/$questionId.mp3'),
        );
        return true;
      } catch (error, stackTrace) {
        debugPrint('Question audio failed for $questionId: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    } else {
      debugPrint('No recording for $questionId, trying device TTS.');
    }

    final text = fallbackText?.trim() ?? '';
    final tts = _tts;
    if (tts != null && text.isNotEmpty) {
      _mode = QuestionAudioMode.tts;
      final ok = await tts.speak(text);
      if (ok) return true;
    }

    _mode = QuestionAudioMode.none;
    isPlaying.value = false;
    return false;
  }

  Future<void> _stopAll() async {
    _mode = QuestionAudioMode.none;
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
    isPlaying.value = false;
  }

  Future<void> stop() => _stopAll();

  Future<void> dispose() async {
    await _player.dispose();
    isPlaying.dispose();
  }
}
