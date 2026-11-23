import '../models/models.dart';

/// Ported from the web prototype's src/lib/scoring.ts.
PerformanceLevel performanceLevel(int accuracyPercent) {
  if (accuracyPercent >= 80) return PerformanceLevel.strong;
  if (accuracyPercent >= 50) return PerformanceLevel.developing;
  return PerformanceLevel.weak;
}

/// Accuracy is based on the FIRST attempt at each item only, so a retry never
/// inflates the score. Every attempt is still stored in Firestore.
List<AssessmentResponse> firstAttempts(List<AssessmentResponse> responses) =>
    responses.where((r) => r.attemptNumber == 1).toList();

List<DomainScore> computeDomainScores(List<AssessmentResponse> responses) {
  final first = firstAttempts(responses);
  return ActivityType.values.map((type) {
    final rows = first.where((r) => r.activityType == type).toList();
    final total = rows.length;
    final correct = rows.where((r) => r.correct).length;
    final accuracy = total > 0 ? ((correct / total) * 100).round() : 0;
    final totalTime = rows.fold<int>(0, (sum, r) => sum + r.responseTimeMs);
    final avg = total > 0 ? (totalTime / total).round() : 0;
    return DomainScore(
      activityType: type,
      totalQuestions: total,
      correctCount: correct,
      accuracyPercent: accuracy,
      level: performanceLevel(accuracy),
      avgTimeMs: avg,
    );
  }).toList();
}

String formatSeconds(int ms) =>
    ms <= 0 ? '0s' : '${(ms / 1000).toStringAsFixed(1)}s';
