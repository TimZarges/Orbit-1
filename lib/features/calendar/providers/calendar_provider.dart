import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../activities/providers/activities_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../profile/models/athlete_training_context.dart';
import '../models/planned_workout.dart';
import '../repositories/planned_workout_repository.dart';

/// Ansichtsmodus des Kalenders.
enum CalendarViewMode {
  /// Wochenansicht (Standard, mobiler Fokus).
  week,

  /// Monatsübersicht mit Belegungsindikatoren.
  month,

  /// Listenansicht kommender Einheiten.
  list,
}

/// Provider für das [PlannedWorkoutRepository].
final plannedWorkoutRepositoryProvider =
    Provider<PlannedWorkoutRepository>((ref) {
  return PlannedWorkoutRepository();
});

/// Aktuell im Kalender ausgewähltes Datum (Standard: Heute).
final selectedCalendarDateProvider = StateProvider<DateTime>((ref) {
  ref.watch(authSessionEpochProvider);
  ref.watch(authStateChangesProvider.select((s) => s.valueOrNull?.uid));
  return DateTime.now();
});

/// Aktueller Kalender-Ansichtsmodus (Woche, Monat, Liste).
final calendarViewModeProvider = StateProvider<CalendarViewMode>((ref) {
  ref.watch(authSessionEpochProvider);
  ref.watch(authStateChangesProvider.select((s) => s.valueOrNull?.uid));
  return CalendarViewMode.week;
});

/// Liefert geplante Einheiten für einen beliebigen Datumsbereich.
/// Reagiert auf Auth-Wechsel und verhindert Cross-Account-Cache-Leaks.
final athleteWorkoutsRangeProvider = StreamProvider.autoDispose.family<
    List<PlannedWorkout>,
    ({String athleteId, String startDate, String endDate})>((ref, arg) {
  ref.watch(authSessionEpochProvider);
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  if (authUid == null || arg.athleteId.isEmpty) {
    return Stream.value(const []);
  }
  final repo = ref.watch(plannedWorkoutRepositoryProvider);
  return repo.watchWorkoutsForAthlete(
    athleteId: arg.athleteId,
    startDate: arg.startDate,
    endDate: arg.endDate,
  );
});

/// Liefert die geplanten Workouts für die aktuell ausgewählte Woche (Montag bis Sonntag).
final athleteCurrentWeekWorkoutsProvider = StreamProvider.autoDispose
    .family<List<PlannedWorkout>, String>((ref, athleteId) {
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  if (authUid == null || athleteId.isEmpty) {
    return Stream.value(const []);
  }
  final selectedDate = ref.watch(selectedCalendarDateProvider);
  final repo = ref.watch(plannedWorkoutRepositoryProvider);

  // Montag der Woche ermitteln (DateTime: Montag = 1, Sonntag = 7)
  final monday =
      selectedDate.subtract(Duration(days: selectedDate.weekday - 1));
  final sunday = monday.add(const Duration(days: 6));

  final startStr = _formatDate(monday);
  final endStr = _formatDate(sunday);

  return repo.watchWorkoutsForAthlete(
    athleteId: athleteId,
    startDate: startStr,
    endDate: endStr,
  );
});

/// Liefert die geplanten Workouts für den aktuell ausgewählten Monat (inkl. Puffer für Randtage).
final athleteCurrentMonthWorkoutsProvider = StreamProvider.autoDispose
    .family<List<PlannedWorkout>, String>((ref, athleteId) {
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  if (authUid == null || athleteId.isEmpty) {
    return Stream.value(const []);
  }
  final selectedDate = ref.watch(selectedCalendarDateProvider);
  final repo = ref.watch(plannedWorkoutRepositoryProvider);

  final firstDayOfMonth = DateTime(selectedDate.year, selectedDate.month, 1);
  final lastDayOfMonth = DateTime(selectedDate.year, selectedDate.month + 1, 0);

  // Jeweils bis zum Wochenanfang/ende erweitern für saubere Kalenderansicht
  final start =
      firstDayOfMonth.subtract(Duration(days: firstDayOfMonth.weekday - 1));
  final end = lastDayOfMonth.add(Duration(days: 7 - lastDayOfMonth.weekday));

  return repo.watchWorkoutsForAthlete(
    athleteId: athleteId,
    startDate: _formatDate(start),
    endDate: _formatDate(end),
  );
});

/// Berechnet die Wochensummen (Soll vs. Ist) für die ausgewählte Woche.
final weekSummaryProvider =
    Provider.autoDispose.family<WeekSummary, String>((ref, athleteId) {
  final workouts =
      ref.watch(athleteCurrentWeekWorkoutsProvider(athleteId)).valueOrNull ??
          [];
  final activities = ref.watch(activitiesProvider).valueOrNull ?? [];

  final selectedDate = ref.watch(selectedCalendarDateProvider);
  final monday =
      selectedDate.subtract(Duration(days: selectedDate.weekday - 1));
  final sunday = monday.add(const Duration(days: 6));
  final startStr = _formatDate(monday);
  final endStr = _formatDate(sunday);

  // Aktivitäten der aktuellen Woche filtern
  final weekActivities = activities.where((a) {
    return a.localDate.compareTo(startStr) >= 0 &&
        a.localDate.compareTo(endStr) <= 0;
  }).toList();

  int plannedDurationSec = 0;
  double plannedDistanceM = 0;
  double plannedLoad = 0;

  for (final w in workouts) {
    plannedDurationSec += w.plannedDurationSec;
    if (w.plannedDistanceM != null) plannedDistanceM += w.plannedDistanceM!;
    if (w.plannedLoad != null) plannedLoad += w.plannedLoad!;
  }

  int actualDurationSec = 0;
  double actualDistanceM = 0;
  final Set<String> activeDays = {};

  for (final a in weekActivities) {
    actualDurationSec += a.durationSec.toInt();
    actualDistanceM += a.distanceM;
    activeDays.add(a.localDate);
  }

  return WeekSummary(
    plannedDurationSec: plannedDurationSec,
    actualDurationSec: actualDurationSec,
    plannedDistanceM: plannedDistanceM,
    actualDistanceM: actualDistanceM,
    plannedLoad: plannedLoad,
    trainingDaysCount: activeDays.length,
    completedWorkoutsCount: workouts.where((w) => w.isCompleted).length,
    totalPlannedWorkoutsCount: workouts.length,
  );
});

/// Liefert den gepflegten Planungskontext (`trainingContext`: Verfügbarkeiten,
/// Trainingsmöglichkeiten & Standort) eines Athleten reaktiv aus Firestore.
/// Reagiert auf Auth-Wechsel, sodass der Key `'me'` niemals Daten eines vorherigen Kontos leakt.
final athleteTrainingContextProvider = StreamProvider.autoDispose
    .family<AthleteTrainingContext?, String>((ref, athleteId) {
  ref.watch(authSessionEpochProvider);
  if (Firebase.apps.isEmpty) {
    return Stream.value(null);
  }
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  if (authUid == null || authUid.isEmpty) {
    return Stream.value(null);
  }
  final resolvedUid = athleteId == 'me' ? authUid : athleteId;
  if (resolvedUid.isEmpty) {
    return Stream.value(null);
  }
  return FirebaseFirestore.instance
      .collection('users')
      .doc(resolvedUid)
      .snapshots()
      .map((snap) {
    final raw = snap.data()?['trainingContext'];
    if (raw is! Map<String, dynamic> || raw.isEmpty) return null;
    return AthleteTrainingContext.fromMap(raw);
  });
});

class WeekSummary {
  final int plannedDurationSec;
  final int actualDurationSec;
  final double plannedDistanceM;
  final double actualDistanceM;
  final double plannedLoad;
  final int trainingDaysCount;
  final int completedWorkoutsCount;
  final int totalPlannedWorkoutsCount;

  const WeekSummary({
    required this.plannedDurationSec,
    required this.actualDurationSec,
    required this.plannedDistanceM,
    required this.actualDistanceM,
    required this.plannedLoad,
    required this.trainingDaysCount,
    required this.completedWorkoutsCount,
    required this.totalPlannedWorkoutsCount,
  });

  /// Verhältnis der tatsächlichen Dauer zur geplanten Dauer in Prozent (z. B. 95%).
  double get durationCompliancePercentage {
    if (plannedDurationSec == 0) return 100.0;
    return (actualDurationSec / plannedDurationSec) * 100.0;
  }
}

String _formatDate(DateTime dt) {
  return "${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
}
