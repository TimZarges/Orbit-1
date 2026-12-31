/// Datei-Header: `lib/features/home/providers/home_dashboard_provider.dart`
/// Zweck: Gebündelter Riverpod-Provider für das Home-Dashboard („Heute“).
/// Architektur-Einordnung: Datenhaltungs- & Provider-Schicht (`lib/features/home/providers/`).
/// Isoliert jede Firestore-Teil-Abfrage defensiv (kein Fake-Demo-Fallback bei Teilfehlern)
/// und reagiert via `.autoDispose` + `authSessionEpochProvider` sauber auf Account-Wechsel.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../activities/models/activity.dart';
import '../../analysis/domain/form_calculator.dart';
import '../../analysis/models/daily_aggregate.dart';
import '../../analysis/models/form_traffic_light.dart';
import '../../auth/providers/auth_provider.dart';
import '../../calendar/models/planned_workout.dart';
import '../../health/models/daily_metrics.dart';
import '../models/home_dashboard_data.dart';
import '../models/race_goal.dart';

/// Gebündelter Provider für das Home-Dashboard („Heute“).
/// Führt maximal 5 isolierte Firestore-Reads durch, verhindert Cross-Account-Leaks
/// via `.autoDispose` + [authSessionEpochProvider] und liefert niemals erfundene
/// Demo-Daten bei einem Teilfehler.
final homeDashboardProvider = FutureProvider.autoDispose
    .family<HomeDashboardData, String>((ref, athleteId) async {
  ref.watch(authSessionEpochProvider);
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  final now = DateTime.now();
  final todayStr =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

  if (Firebase.apps.isEmpty || authUid == null || athleteId.isEmpty) {
    return HomeDashboardData(
      todayLocalDate: todayStr,
      isBrandNewUser: true,
    );
  }

  final firestore = FirebaseFirestore.instance;

  // 1. Tagesaggregat laden (defensiv isoliert)
  DailyAggregate? todayAgg;
  bool aggExists = false;
  try {
    final aggDoc = await firestore
        .collection('users')
        .doc(athleteId)
        .collection('aggregates')
        .doc(todayStr)
        .get();
    aggExists = aggDoc.exists;
    if (aggDoc.exists) {
      todayAgg = DailyAggregate.fromDocument(aggDoc);
    }
  } catch (_) {
    // Teilfehler darf andere echte Daten nicht verdecken
  }

  // 1b. Tages-Gesundheitsdaten & Scores laden
  DailyMetrics? todayDaily;
  try {
    final dailyDoc = await firestore
        .collection('users')
        .doc(athleteId)
        .collection('dailyMetrics')
        .doc(todayStr)
        .get();
    if (dailyDoc.exists) {
      todayDaily = DailyMetrics.fromFirestore(dailyDoc);
    }
  } catch (_) {}

  // 2. Heutiges geplantes Workout laden
  PlannedWorkout? todayPlan;
  try {
    final planSnap = await firestore
        .collection('plannedWorkouts')
        .where('athleteId', isEqualTo: athleteId)
        .where('localDate', isEqualTo: todayStr)
        .limit(1)
        .get();
    if (planSnap.docs.isNotEmpty) {
      todayPlan = PlannedWorkout.fromDocument(planSnap.docs.first);
    }
  } catch (_) {}

  // 3. Letzte Aktivität laden
  Activity? latestAct;
  try {
    final actSnap = await firestore
        .collection('activities')
        .where('athleteId', isEqualTo: athleteId)
        .orderBy('startTimeUtc', descending: true)
        .limit(1)
        .get();
    if (actSnap.docs.isNotEmpty) {
      latestAct = Activity.fromFirestore(actSnap.docs.first);
    }
  } catch (_) {}

  // 4. Offene Schwellenwert-Vorschläge zählen
  int pendingPropsCount = 0;
  try {
    final propSnap = await firestore
        .collection('users')
        .doc(athleteId)
        .collection('thresholdProposals')
        .where('status', isEqualTo: 'PENDING')
        .get();
    pendingPropsCount = propSnap.docs.length;
  } catch (_) {}

  // 5. User-Doc für RaceGoal & Demo-Flag laden
  bool isDemo = false;
  RaceGoal? raceGoal;
  try {
    final userDoc = await firestore.collection('users').doc(athleteId).get();
    final userData = userDoc.data() ?? {};
    isDemo = userData['demo']?['enabled'] == true;
    if (userData['profile']?['raceGoal'] != null) {
      raceGoal = RaceGoal.fromMap(
        Map<String, dynamic>.from(userData['profile']['raceGoal'] as Map),
      );
    }
  } catch (_) {}

  // Form-Ampel berechnen, falls echte Aggregate vorliegen
  FormTrafficLight? formLight;
  if (todayAgg != null && (todayAgg.ctl > 0 || todayAgg.atl > 0)) {
    formLight = const FormCalculator().calculate(
      ctl: todayAgg.ctl,
      atl: todayAgg.atl,
      daysOfHistory: 28,
    );
  }

  final isBrandNew = !aggExists && todayPlan == null && latestAct == null;

  return HomeDashboardData(
    todayLocalDate: todayStr,
    todayAggregate: todayAgg,
    todayPlannedWorkout: todayPlan,
    latestActivity: latestAct,
    todayDailyMetrics: todayDaily,
    pendingThresholdProposalsCount: pendingPropsCount,
    formTrafficLight: formLight,
    raceGoal: raceGoal,
    isDemo: isDemo,
    isBrandNewUser: isBrandNew,
  );
});
