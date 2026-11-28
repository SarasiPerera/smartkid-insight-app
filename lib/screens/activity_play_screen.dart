import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:confetti/confetti.dart';

import '../data/activity_data.dart';
import '../models/models.dart';
import '../services/question_audio_service.dart';
import '../services/sound_effect_service.dart';
import '../theme.dart';
import '../widgets/choice_tile.dart';
import '../widgets/mascot_owl.dart';

/// One question per screen (single-action-per-screen principle).
class ActivityPlayScreen extends StatefulWidget {
  final ActivityType activityType;
  final ChildProfile child;
  final AssessmentSession session;
  final QuestionAudioService questionAudio;
  final SoundEffectService sounds;
  final ValueChanged<AssessmentResponse> onResponse;
  final VoidCallback onComplete;
  final VoidCallback onBack;

  const ActivityPlayScreen({
    super.key,
    required this.activityType,
    required this.child,
    required this.session,
    required this.questionAudio,
    required this.sounds,
    required this.onResponse,
    required this.onComplete,
    required this.onBack,
  });

  @override
  State<ActivityPlayScreen> createState() =>
      _ActivityPlayScreenState();
}

class _ActivityPlayScreenState extends State<ActivityPlayScreen> {
  late final List<QuestionItem> _questions;
  late final ConfettiController _confettiController;

  int _index = 0;
  String? _selectedId;

  TileFeedback _feedback = TileFeedback.none;
  OwlEmotion _mascot = OwlEmotion.cheerful;

  /// When the question appeared (used for the accidental-tap guard).
  late DateTime _shownAt;

  /// When response timing starts: after the spoken prompt finishes (or when
  /// the question appears if no audio played). Reset again before a retry.
  late DateTime _timerStart;

  bool _audioSeen = false;
  bool _timerReset = false;

  int _attempt = 1;
  final Set<String> _triedWrong = {};
  bool _inputLocked = false;

  static const int _tapGuardMs = 400;

  /// A retry is only meaningful with 3+ options; with 2 options the second
  /// attempt would be forced.
  int get _maxAttempts => _q.choices.length > 2 ? 2 : 1;

  QuestionItem get _q => _questions[_index];

  @override
  void initState() {
    super.initState();

    _confettiController = ConfettiController(
      duration: const Duration(milliseconds: 1500),
    );

    _questions = getQuestionsForActivityAndAge(
      widget.activityType,
      widget.child.ageBand,
    );

    _shownAt = DateTime.now();
    _timerStart = _shownAt;
    widget.questionAudio.isPlaying.addListener(_onQuestionAudioChanged);

    if (_questions.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _speakPrompt();
      });
    }
  }
  
  void _onQuestionAudioChanged() {
    if (!mounted) return;

    final playing = widget.questionAudio.isPlaying.value;
    if (playing) {
      _audioSeen = true;
    } else if (_audioSeen &&
        !_timerReset &&
        _feedback == TileFeedback.none) {
      // First time the prompt finished: start timing the child's response now.
      _timerStart = DateTime.now();
      _timerReset = true;
    }

    if (!playing && _mascot == OwlEmotion.speaking) {
      setState(() {
        _mascot = OwlEmotion.cheerful;
      });
    }
  }

  @override
  void dispose() {
    widget.questionAudio.isPlaying.removeListener(
      _onQuestionAudioChanged,
    );

    _confettiController.dispose();
    unawaited(widget.questionAudio.stop());

    super.dispose();
  }

  /// Creates star-shaped particles for the celebration.
  Path _drawStar(Size size) {
    const points = 5;

    final center = Offset(
      size.width / 2,
      size.height / 2,
    );

    final outerRadius =
        math.min(size.width, size.height) / 2;

    final innerRadius = outerRadius * 0.42;

    final path = Path();

    for (var i = 0; i < points * 2; i++) {
      final radius =
          i.isEven ? outerRadius : innerRadius;

      final angle =
          -math.pi / 2 + i * math.pi / points;

      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );

      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }

    path.close();
    return path;
  }

  Future<void> _speakPrompt() async {
    if (!mounted || _questions.isEmpty) return;

    setState(() {
      _mascot = OwlEmotion.speaking;
    });

    final played = await widget.questionAudio.playQuestion(
      _q.id,
      fallbackText: _q.audioLabelSinhala,
    );

    if (!mounted) return;

    if (!played) {
      setState(() {
        _mascot = OwlEmotion.cheerful;
      });
    }
  }

  String _promptDisplay(QuestionItem q) {
  if (q.activityType == ActivityType.numberRec) {
    final cut = q.promptSinhala.indexOf(' (');

    if (cut > 0) {
      return q.promptSinhala.substring(0, cut);
    }
  }

  return q.promptSinhala;
}

  void _tap(ChoiceOption choice) {
    if (_feedback != TileFeedback.none || _inputLocked) return;
    if (_triedWrong.contains(choice.id)) return;

    final now = DateTime.now();

    // Ignore accidental taps right after a question appears.
    if (_attempt == 1 &&
        now.difference(_shownAt).inMilliseconds < _tapGuardMs) {
      return;
    }

    final rt = now.difference(_timerStart).inMilliseconds;

    widget.onResponse(
      AssessmentResponse(
        sessionId: widget.session.sessionId,
        childId: widget.child.childId,
        ownerId: widget.session.ownerId,
        activityType: widget.activityType,
        itemId: _q.id,
        selectedAnswer: choice.id,
        correct: choice.isCorrect,
        responseTimeMs: rt,
        attemptNumber: _attempt,
        timestamp: now,
        audioMode: widget.questionAudio.mode.name,
        choiceOrder: _q.choices.map((c) => c.id).toList(),
      ),
    );

    // Wrong answer with an attempt left: let the child try again.
    if (!choice.isCorrect && _attempt < _maxAttempts) {
      setState(() {
        _triedWrong.add(choice.id);
        _attempt += 1;
        _inputLocked = true;
        _mascot = OwlEmotion.encouraging;
      });

      unawaited(widget.sounds.playIncorrect());

      Future.delayed(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        setState(() {
          _inputLocked = false;
          _timerStart = DateTime.now();
        });
      });
      return;
    }

    setState(() {
      _selectedId = choice.id;

      _feedback = choice.isCorrect
          ? TileFeedback.correct
          : TileFeedback.incorrect;

      _mascot = choice.isCorrect
          ? OwlEmotion.bounce
          : OwlEmotion.encouraging;
    });

    // Play the matching sound and celebrate correct answers.
    if (choice.isCorrect) {
      unawaited(widget.sounds.playCorrect());
      _confettiController.play();
    } else {
      unawaited(widget.sounds.playIncorrect());
    }

    Future.delayed(const Duration(milliseconds: 1400), () {
      if (!mounted) return;

      if (_index + 1 < _questions.length) {
        setState(() {
          _index += 1;
          _selectedId = null;
          _feedback = TileFeedback.none;
          _mascot = OwlEmotion.cheerful;
          _attempt = 1;
          _triedWrong.clear();
          _inputLocked = false;
          _audioSeen = false;
          _timerReset = false;
          _shownAt = DateTime.now();
          _timerStart = _shownAt;
        });

        _speakPrompt();
      } else {
        widget.onComplete();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_questions.isEmpty) {
      return const Center(
        child: Text('No questions available for this age group.'),
      );
    }

    final info = activityInfos[widget.activityType]!;
    final n = _q.choices.length;
    final cols = n == 3 ? 3 : 2;

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // Responsive header: prevents horizontal overflow on mobile.
              LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact =
                      constraints.maxWidth < 420;

                  final exitButton = TextButton.icon(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Exit'),
                  );

                  final title = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        info.titleSinhala,
                        textAlign: TextAlign.center,
                        style: sinhalaText(
                          15,
                          weight: FontWeight.w900,
                        ),
                      ),
                      if (_q.activityType != ActivityType.numberRec)
                        Text(
                          _promptDisplay(_q),
                          textAlign: TextAlign.center,
                          style: sinhalaText(
                            30,
                            weight: FontWeight.w900,
                          ),
                        ),
                    ],
                  );

                  final speakerButton =
                      ValueListenableBuilder<bool>(
                    valueListenable: widget.questionAudio.isPlaying,
                    builder: (context, speaking, _) {
                      return IconButton.filled(
                        onPressed: _speakPrompt,
                        tooltip: 'Read aloud',
                        style: IconButton.styleFrom(
                          backgroundColor: speaking
                              ? AppColors.primary
                              : AppColors.primarySoft,
                          foregroundColor: speaking
                              ? Colors.white
                              : AppColors.primary,
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(
                          Icons.volume_up,
                          size: 26,
                        ),
                      );
                    },
                  );

                  if (isCompact) {
                    return Column(
                      children: [
                        Row(
                          mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                          children: [
                            exitButton,
                            speakerButton,
                          ],
                        ),
                        const SizedBox(height: 6),
                        title,
                      ],
                    );
                  }

                  return Row(
                    children: [
                      exitButton,
                      Expanded(
                        child: Center(child: title),
                      ),
                      speakerButton,
                    ],
                  );
                },
              ),

              const SizedBox(height: 4),

              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: (_index + 1) / _questions.length,
                  minHeight: 10,
                  backgroundColor: AppColors.line,
                  valueColor: const AlwaysStoppedAnimation(
                    AppColors.primary,
                  ),
                ),
              ),

              const SizedBox(height: 14),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(
                    color: AppColors.primarySoft,
                    width: 3,
                  ),
                ),
                child: Column(
                  children: [
                    MascotOwl(
                      emotion: _mascot,
                      size: 72,
                    ),

                    const SizedBox(height: 6),

                    Text(
                      _q.activityType == ActivityType.numberRec
                          ? 'How many? Count the objects.'
                          : _q.promptEnglish,
                      textAlign: TextAlign.center,
                      style: sinhalaText(
                        12,
                        color: AppColors.inkSoft,
                      ),
                    ),

                    const SizedBox(height: 8),

                    if (_q.activityType == ActivityType.numberRec)
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: _promptDisplay(_q)
                            .runes
                            .map(String.fromCharCode)
                            .map((e) => Text(e, style: const TextStyle(fontSize: 54)))
                            .toList(),
                      )
                    else
                      Text(
                        _promptDisplay(_q),
                        textAlign: TextAlign.center,
                        style: sinhalaText(
                          30,
                          weight: FontWeight.w900,
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              LayoutBuilder(
                builder: (context, box) {
                  const gap = 14.0;

                  final side = (
                    (box.maxWidth - gap * (cols - 1)) / cols
                  ).clamp(kMinTap, 170.0).toDouble();

                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    alignment: WrapAlignment.center,
                    children: _q.choices.map((c) {
                      var f = TileFeedback.none;

                      if (_triedWrong.contains(c.id)) {
                        f = TileFeedback.incorrect;
                      }

                      if (_feedback != TileFeedback.none) {
                        if (c.id == _selectedId) {
                          f = _feedback;
                        } else if (c.isCorrect &&
                            _feedback ==
                                TileFeedback.incorrect) {
                          f = TileFeedback.correct;
                        }
                      }

                      return ChoiceTile(
                        option: c,
                        size: side,
                        feedback: f,
                        onTap: () => _tap(c),
                      );
                    }).toList(),
                  );
                },
              ),

              const SizedBox(height: 14),

              SizedBox(
                height: 34,
                child: Text(
                  _feedback == TileFeedback.correct
                      ? 'නියමයි! හරි! 🎉'
                      : _feedback == TileFeedback.incorrect
                          ? 'කමක් නෑ! ඊළඟ එක බලමු! 💛'
                          : _triedWrong.isNotEmpty
                              ? 'කමක් නෑ! නැවත උත්සාහ කරමු! 💛'
                              : 'අහන්න, උත්තරය තෝරන්න 🦉',
                  style: sinhalaText(
                    17,
                    weight: FontWeight.w900,
                    color: _feedback == TileFeedback.correct
                        ? AppColors.strong
                        : (_feedback == TileFeedback.incorrect ||
                                _triedWrong.isNotEmpty)
                            ? AppColors.developing
                            : AppColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),

        // Larger celebration overlay. It does not block answer taps.
        Positioned.fill(
          child: IgnorePointer(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConfettiWidget(
                confettiController: _confettiController,
                blastDirectionality:
                    BlastDirectionality.explosive,
                shouldLoop: false,

                numberOfParticles: 65,
                emissionFrequency: 0.04,
                gravity: 0.12,

                maxBlastForce: 28,
                minBlastForce: 12,

                particleDrag: 0.02,

                // Increase the actual particle dimensions.
                minimumSize: const Size(12, 12),
                maximumSize: const Size(24, 24),

                createParticlePath: _drawStar,

                colors: const [
                  Color(0xFFFF5252),
                  Color(0xFFFFC107),
                  Color(0xFF4CAF50),
                  Color(0xFF2196F3),
                  Color(0xFFE040FB),
                  Color(0xFFFF80AB),
                  Color(0xFF00BCD4),
                  Color(0xFFFF9800),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}