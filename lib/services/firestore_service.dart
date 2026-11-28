import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/models.dart';

/// Same layout the web prototype already uses, so both clients share one dataset:
///   sessions/{sessionId}                    session summary
///   sessions/{sessionId}/responses/{autoId} one FR1.3 record per tap
///
/// Offline behaviour (FR4.4): on Android and iOS, Cloud Firestore keeps a local
/// cache and queues writes while the device is offline, then syncs them when the
/// connection returns. For that reason writes below are NOT awaited in the
/// play screen: an awaited write would hang until the server acknowledges it.
class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> _write(Future<dynamic> pending) async {
    try {
      await pending;
    } catch (e) {
      debugPrint('Firestore write failed: $e');
    }
  }

  void saveResponse(AssessmentResponse r) {
    _write(
      _db
          .collection('sessions')
          .doc(r.sessionId)
          .collection('responses')
          .add(r.toFirestore()),
    );
  }

  void saveSession(AssessmentSession s) {
    _write(
      _db.collection('sessions').doc(s.sessionId).set({
        'childId': s.childId,
        'ownerId': s.ownerId,
        'ageBand': s.ageBand.key,
        'completedActivities': s.completedActivities.map((a) => a.key).toList(),
        'startTime': s.startTime.toIso8601String(),
        'endTime': s.endTime?.toIso8601String(),
        'isComplete': s.isComplete,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// Parents and teachers only see sessions they created (query must match
  /// the security rules); only the researcher sees all sessions.
  Future<List<Map<String, dynamic>>> fetchSessions(UserProfile user) async {
    final col = _db.collection('sessions');
    final snap = user.role == UserRole.researcher
        ? await col.get()
        : await col.where('ownerId', isEqualTo: user.id).get();
    return snap.docs.map((d) => {'sessionId': d.id, ...d.data()}).toList();
  }

  /// Rebuilds the signed-in account's child list from its own sessions, so
  /// children appear again on a new browser/device. Nicknames are never
  /// uploaded (approved proposal), so restored children get a default name.
  Future<List<ChildProfile>> fetchOwnChildren(String ownerId) async {
    final snap = await _db
        .collection('sessions')
        .where('ownerId', isEqualTo: ownerId)
        .get();
    final byId = <String, ChildProfile>{};
    for (final d in snap.docs) {
      final m = d.data();
      final id = m['childId'];
      if (id is! String || byId.containsKey(id)) continue;
      byId[id] = ChildProfile(
        childId: id,
        nickname: 'Little learner',
        ageBand: AgeBand.fromKey('${m['ageBand'] ?? ''}'),
        avatarIndex: id.codeUnits.fold<int>(0, (a, b) => a + b) % 6,
        ownerId: ownerId,
        createdAt: '${m['startTime'] ?? ''}',
      );
    }
    return byId.values.toList();
  }

  /// The child's most recent unfinished session (isComplete != true), so
  /// "Start Screening" can continue it instead of starting a new one.
  Future<AssessmentSession?> fetchIncompleteSession(
    String ownerId,
    String childId,
  ) async {
    final snap = await _db
        .collection('sessions')
        .where('ownerId', isEqualTo: ownerId)
        .get();
    Map<String, dynamic>? best;
    String? bestId;
    DateTime bestStart = DateTime(2000);
    for (final d in snap.docs) {
      final m = d.data();
      if (m['childId'] != childId || m['isComplete'] == true) continue;
      final start = DateTime.tryParse('${m['startTime'] ?? ''}');
      if (start == null) continue;
      if (best == null || start.isAfter(bestStart)) {
        best = m;
        bestId = d.id;
        bestStart = start;
      }
    }
    if (best == null || bestId == null) return null;
    final done = ((best['completedActivities'] as List?) ?? const [])
        .map((e) => ActivityType.fromKey('$e'))
        .toList();
    return AssessmentSession(
      sessionId: bestId,
      childId: childId,
      ownerId: ownerId,
      ageBand: AgeBand.fromKey('${best['ageBand'] ?? ''}'),
      completedActivities: done,
      startTime: bestStart,
    );
  }

  Future<List<AssessmentResponse>> fetchResponses(String sessionId) async {
    final snap = await _db
        .collection('sessions')
        .doc(sessionId)
        .collection('responses')
        .get();
    return snap.docs
        .map((d) => AssessmentResponse.fromFirestore(d.data()))
        .toList();
  }
}
