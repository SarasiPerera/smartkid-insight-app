
import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

class QuestionAudioService {
  final AudioPlayer _player = AudioPlayer();

  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);

  QuestionAudioService() {
    _player.onPlayerStateChanged.listen((state) {
      isPlaying.value = state == PlayerState.playing;
    });

    _player.onPlayerComplete.listen((_) {
      isPlaying.value = false;
    });
  }

  /// Plays the bundled MP3 for a question.
  /// Example: assets/audio/questions/let_01.mp3
  Future<bool> playQuestion(String questionId) async {
    try {
      await _player.stop();

      await _player.play(
        AssetSource('audio/questions/$questionId.mp3'),
      );

      return true;
    } catch (error, stackTrace) {
      isPlaying.value = false;
      debugPrint('Question audio failed for $questionId: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> stop() async {
    await _player.stop();
    isPlaying.value = false;
  }

  Future<void> dispose() async {
    await _player.dispose();
    isPlaying.dispose();
  }
}
