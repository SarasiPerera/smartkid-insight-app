import 'dart:math';

import 'package:flutter/material.dart';

import 'models/models.dart';
import 'services/auth_service.dart';
import 'services/firestore_service.dart';
import 'services/local_store.dart';
import 'services/tts_service.dart';
import 'services/sound_effect_service.dart';
import 'theme.dart';
import 'screens/activity_menu_screen.dart';
import 'screens/activity_play_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/home_screen.dart';
import 'screens/profile_create_screen.dart';
import 'screens/rest_break_screen.dart';
import 'screens/results_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/question_audio_service.dart';
import 'dart:async';

enum AppScreen {
  home,
  welcome,
  profileCreate,
  activityMenu,
  activityPlay,
  restBreak,
  results,
  dashboard,
}

/// Screen flow ported from the web prototype's App.tsx:
/// welcome -> profile -> activity menu -> play -> (rest break after 2) -> results.
class AppShell extends StatefulWidget {
  final UserProfile user;
  final AuthService auth;
  const AppShell({super.key, required this.user, required this.auth});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final FirestoreService _fs = FirestoreService();
  final TtsService _tts = TtsService();
  final SoundEffectService _sounds = SoundEffectService();
  late final QuestionAudioService _questionAudio =
      QuestionAudioService(tts: _tts);

  bool _loading = true;
  AppScreen _screen = AppScreen.welcome;
  List<ChildProfile> _children = [];
  ChildProfile? _child;
  AssessmentSession? _session;
  final List<AssessmentResponse> _responses = [];
  ActivityType _activity = ActivityType.sinhalaLetters;

  @override
  void initState() {
    super.initState();
    _init();
  }

 
  @override
  void dispose() {
    _tts.stop();
    _sounds.dispose();
    unawaited(_questionAudio.dispose());
    super.dispose();
  }

  Future<void> _init() async {
    final kids = await LocalStore.children(widget.user.id);
    // Restore children created on another browser/device from Firestore.
    try {
      final known = kids.map((c) => c.childId).toSet();
      final remote = await _fs
          .fetchOwnChildren(widget.user.id)
          .timeout(const Duration(seconds: 5));
      kids.addAll(remote.where((c) => !known.contains(c.childId)));
    } catch (_) {
      // Offline or slow: continue with the local children only.
    }
    final currentId = await LocalStore.currentChildId();
    ChildProfile? current;
    for (final c in kids) {
      if (c.childId == currentId) current = c;
    }
    current ??= kids.isNotEmpty ? kids.first : null;
    if (!mounted) return;
    setState(() {
      _children = kids;
      _child = current;
      _screen = kids.isEmpty ? AppScreen.welcome : AppScreen.home;
      _loading = false;
    });
  }

  void _goHome() {
    // Logo tap: back to Home, but never while a child is mid-activity.
    if (_children.isEmpty || _screen == AppScreen.activityPlay) return;
    setState(() => _screen = AppScreen.home);
  }

  String _sessionId() =>
      'ses_${Random.secure().nextInt(1 << 31).toRadixString(36)}';

  
Future<void> _startSession([ChildProfile? child]) async {
  final target = child ?? _child;

  if (target == null) {
    setState(() => _screen = AppScreen.profileCreate);
    return;
  }

  // Continue this child's unfinished session (if any) instead of starting
  // over, so activities done earlier stay ticked and count towards one session.
  AssessmentSession? resumed;
  var earlier = <AssessmentResponse>[];
  try {
    resumed = await _fs
        .fetchIncompleteSession(widget.user.id, target.childId)
        .timeout(const Duration(seconds: 4));
    if (resumed != null) {
      earlier = await _fs
          .fetchResponses(resumed.sessionId)
          .timeout(const Duration(seconds: 4));
    }
  } catch (_) {
    resumed = null; // offline or slow: fall back to a new session
    earlier = <AssessmentResponse>[];
  }
  if (!mounted) return;

  final session = resumed ??
      AssessmentSession(
        sessionId: _sessionId(),
        childId: target.childId,
        ownerId: widget.user.id,
        ageBand: target.ageBand,
        completedActivities: const [],
        startTime: DateTime.now(),
      );

  setState(() {
    _child = target;
    _session = session;
    _responses
      ..clear()
      ..addAll(earlier);
    _screen = AppScreen.activityMenu;
  });

  // Create the session document before saving assessment responses.
  if (resumed == null) _fs.saveSession(session);
}


  void _onActivityComplete() {
    final s = _session;
    if (s == null) return;
    final done = {...s.completedActivities, _activity}.toList();
    final updated = s.copyWith(completedActivities: done);
    setState(() {
      _session = updated;
      // A rest break after the second finished activity (same as the web app).
      _screen = done.length == 2 ? AppScreen.restBreak : AppScreen.activityMenu;
    });
    _fs.saveSession(updated);
  }

  void _finishSession() {
    final s = _session;
    if (s != null) {
      final finished = s.copyWith(endTime: DateTime.now(), isComplete: true);
      _fs.saveSession(finished);
      _session = finished;
    }
    setState(() => _screen = AppScreen.results);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    final showNav = _screen == AppScreen.home || _screen == AppScreen.dashboard;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: 16,
        title: InkWell(borderRadius: BorderRadius.circular(12), onTap: _goHome, child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)), child: const Center(child: Text('🦉', style: TextStyle(fontSize: 23)))),
          const SizedBox(width: 10),
          Flexible(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            RichText(text: TextSpan(style: sinhalaText(17, weight: FontWeight.w900), children: const [TextSpan(text: 'SmartKid '), TextSpan(text: 'Insight', style: TextStyle(color: Color(0xFFEA580C)))])),
            Text('Sinhala Early Childhood Screening', style: sinhalaText(9.5, color: AppColors.inkSoft)),
          ])),
        ])),
        actions: [
          if (MediaQuery.sizeOf(context).width >= 620 && (_screen == AppScreen.home || _screen == AppScreen.dashboard)) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Container(padding: const EdgeInsets.symmetric(horizontal: 10), decoration: BoxDecoration(color: const Color(0xFFECFDF5), border: Border.all(color: const Color(0xFFA7F3D0)), borderRadius: BorderRadius.circular(30)), child: Row(children: [const Icon(Icons.volume_up, size: 14, color: Color(0xFF059669)), const SizedBox(width: 4), Text('Audio Active', style: sinhalaText(9.5, color: const Color(0xFF047857), weight: FontWeight.w900))]))),
          if (MediaQuery.sizeOf(context).width >= 430 && (_screen == AppScreen.home || _screen == AppScreen.dashboard)) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7), decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(30)), child: Text('${widget.user.role.name.toUpperCase()} MODE', style: sinhalaText(9, color: const Color(0xFF1D4ED8), weight: FontWeight.w900)))),
          IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: () async { await LocalStore.clearCurrentChild(); await widget.auth.signOut(); }),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(child: _body()),
      bottomNavigationBar: showNav
          ? NavigationBar(
              selectedIndex: _screen == AppScreen.dashboard ? 1 : 0,
              onDestinationSelected: (i) => setState(
                () => _screen = i == 0 ? AppScreen.home : AppScreen.dashboard,
              ),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.bar_chart_outlined),
                  selectedIcon: Icon(Icons.bar_chart),
                  label: 'Dashboard',
                ),
              ],
            )
          : null,
    );
  }

  Widget _body() {
    switch (_screen) {
      case AppScreen.welcome:
        return WelcomeScreen(
          questionAudio: _questionAudio,
          onContinue: () => setState(
            () => _screen = _children.isEmpty
                ? AppScreen.profileCreate
                : AppScreen.home,
          ),
        );
      case AppScreen.home:
        return HomeScreen(
          user: widget.user,
          children: _children,
          currentChild: _child,
          onSelectChild: (c) {
            LocalStore.setCurrentChild(c.childId);
            setState(() => _child = c);
          },
          onCreateChild: () =>
              setState(() => _screen = AppScreen.profileCreate),
          onStartSession: () => _startSession(),
          onNavigate: (screen) => setState(() {
            _screen = screen == 'dashboard'
                ? AppScreen.dashboard
                : AppScreen.welcome;
          }),
        );
      case AppScreen.profileCreate:
        return ProfileCreateScreen(
          ownerId: widget.user.id,
          onCancel: () => setState(
            () => _screen = _children.isEmpty
                ? AppScreen.welcome
                : AppScreen.home,
          ),
          onCreated: (c) async {
            await LocalStore.addChild(c);
            if (!mounted) return;
            setState(() => _children = [..._children, c]);
            _startSession(c);
          },
        );
      case AppScreen.activityMenu:
        return ActivityMenuScreen(
          child: _child!,
          session: _session!,
          onSelect: (t) => setState(() {
            _activity = t;
            _screen = AppScreen.activityPlay;
          }),
          onRestBreak: () => setState(() => _screen = AppScreen.restBreak),
          onFinish: _finishSession,
        );
      case AppScreen.activityPlay:
        return ActivityPlayScreen(
          key: ValueKey(_activity),
          activityType: _activity,
          child: _child!,
          session: _session!,
          questionAudio: _questionAudio,
          sounds: _sounds,
          onResponse: (r) {
            _responses.add(r);
            _fs.saveResponse(r);
          },
          onComplete: _onActivityComplete,
          onBack: () => setState(() => _screen = AppScreen.activityMenu),
        );
      case AppScreen.restBreak:
        return RestBreakScreen(
          onContinue: () => setState(() => _screen = AppScreen.activityMenu),
          onFinish: _finishSession,
        );
      case AppScreen.results:
        return ResultsScreen(
          child: _child!,
          responses: List.of(_responses),
          onHome: () => setState(() => _screen = AppScreen.home),
          onDashboard: () => setState(() => _screen = AppScreen.dashboard),
        );
      case AppScreen.dashboard:
        return DashboardScreen(user: widget.user, firestore: _fs);
    }
  }
}

