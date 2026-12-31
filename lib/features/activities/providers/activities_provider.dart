/// Datei-Header: `lib/features/activities/providers/activities_provider.dart`
/// Zweck: Echtzeit-Stream-Provider für absolvierte Aktivitäten eines Athleten aus
/// Firestore (`activities` Collection), mit strikter Trennung zwischen Athleten-
/// und Coach-Kontext (Phase 45).
/// Architektur-Einordnung: Datenhaltungs- & Provider-Schicht
/// (`lib/features/activities/providers/`), stellt sicher, dass ein Coach im
/// Kalender niemals seine eigene UID abfragt, sondern ausschließlich den
/// ausgewählten Athleten (`v1SelectedCoachAthleteIdProvider` / `viewedAthleteIdProvider`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../../coach_link/providers/athlete_context_provider.dart';
import '../../coach_link/providers/v1_coach_connection_provider.dart';
import '../models/activity.dart';

/// Standard-Limit für den Aktivitäten-Echtzeit-Stream zur Begrenzung der Firestore-Read-Kosten.
/// Kann bei Bedarf über [activitiesStreamLimitProvider] kontrolliert paginiert werden.
const int kActivitiesStreamDefaultLimit = 120;

/// Kontrollierbares Limit für den Echtzeit-Stream der absolvierten Aktivitäten (Pagination).
/// Reagiert auf Auth-Wechsel, damit nach Logout/Account-Wechsel das Standard-Limit gilt.
final activitiesStreamLimitProvider = StateProvider<int>((ref) {
  ref.watch(authSessionEpochProvider);
  ref.watch(authStateChangesProvider.select((s) => s.valueOrNull?.uid));
  return kActivitiesStreamDefaultLimit;
});

/// Echtzeit-Stream-Provider für absolvierte Aktivitäten des aktuellen Athleten (gedeckelt).
///
/// Was: Überwacht die kanonische Collection `activities` absteigend sortiert nach
/// `startTimeUtc` mit striktem `.limit(...)` (Standard: 120 Einheiten).
/// Bei eingeloggten Coaches (`role == 'TRAINER'`) wird zwingend die über
/// [v1SelectedCoachAthleteIdProvider] bzw. explizite [viewedAthleteIdProvider]-
/// Zuweisung gewählte Athleten-ID genutzt und niemals auf die eigene Coach-UID
/// zurückgefallen.
/// Warum: Verhindert unbegrenzte Vollscans bei 300+ importierten Einheiten sowie
/// leere/falsche Aktivitätslisten im Coach-Kalender (`AGENTS.md` Regel 10).
final activitiesProvider = StreamProvider.autoDispose<List<Activity>>((ref) {
  final role = ref.watch(
    userDocumentProvider.select((asyncDoc) => asyncDoc.valueOrNull?['role']),
  );
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  final coachSelectedId = ref.watch(v1SelectedCoachAthleteIdProvider);
  final viewedId = ref.watch(viewedAthleteIdProvider);
  final streamLimit = ref.watch(activitiesStreamLimitProvider);

  // Für Coaches niemals auf die eigene Trainer-UID zurückfallen
  final bool isTrainer = role == 'TRAINER';
  final String? athleteId = isTrainer
      ? (coachSelectedId ?? (viewedId != authUid ? viewedId : null))
      : viewedId;

  if (athleteId == null || athleteId.isEmpty) {
    return Stream.value(const []);
  }

  return FirebaseFirestore.instance
      .collection('activities')
      .where('athleteId', isEqualTo: athleteId)
      .orderBy('startTimeUtc', descending: true)
      .limit(streamLimit > 0 ? streamLimit : kActivitiesStreamDefaultLimit)
      .snapshots()
      .map((snapshot) {
    return snapshot.docs.map((doc) => Activity.fromDocument(doc)).toList();
  });
});
