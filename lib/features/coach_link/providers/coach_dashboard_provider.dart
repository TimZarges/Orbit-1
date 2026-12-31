/// Datei-Header: `lib/features/coach_link/providers/coach_dashboard_provider.dart`
/// Zweck: Riverpod-Provider für das Trainer-Kader-Dashboard in ORBIT V2.
/// Architektur-Einordnung: Datenhaltungs- & State-Schicht (`lib/features/coach_link/providers/`).
/// Verwendet `coachLinks` (`status == 'ACTIVE'`) als primäre Wahrheitsquelle und lädt
/// aggregierte Metriken gezielt per Einzel-`get()` aus `coachDashboard/{coachId}/athletes/{athleteId}`
/// (DSGVO- & Rules-konform ohne `list`-Query und ohne Demo-/Fake-Athleten).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/coach_dashboard_athlete.dart';
import '../models/coach_view_preference.dart';

/// Provider für die aktuellen Ansichts- und Filtereinstellungen des Trainers.
/// Reagiert auf Auth-Wechsel, damit beim Account-Wechsel keine Filter hängen bleiben.
final coachActivePreferenceProvider = StateProvider<CoachViewPreference>((ref) {
  ref.watch(authSessionEpochProvider);
  ref.watch(authStateChangesProvider.select((s) => s.valueOrNull?.uid));
  return CoachViewPreference.defaultView;
});

/// Maximale Anzahl gespeicherter Ansichts-Präferenzen im Coach-Stream.
const int kCoachPreferencesLimit = 30;

/// Maximale Anzahl gleichzeitig gestreamter Athleten im Coach-Dashboard.
const int kCoachDashboardAthletesLimit = 100;

/// Provider für gespeicherte Ansichten des Trainers aus `users/{coachId}/preferences/{viewId}`.
final coachSavedPreferencesProvider = StreamProvider.autoDispose
    .family<List<CoachViewPreference>, String>((ref, coachId) {
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  if (authUid == null || coachId.isEmpty || authUid != coachId) {
    return Stream.value(const [
      CoachViewPreference.defaultView,
      CoachViewPreference.focusAlertsView,
      CoachViewPreference.complianceView,
    ]);
  }
  final firestore = FirebaseFirestore.instance;
  return firestore
      .collection('users')
      .doc(coachId)
      .collection('preferences')
      .limit(kCoachPreferencesLimit)
      .snapshots()
      .map((snapshot) {
    if (snapshot.docs.isEmpty) {
      return const [
        CoachViewPreference.defaultView,
        CoachViewPreference.focusAlertsView,
        CoachViewPreference.complianceView,
      ];
    }
    return snapshot.docs
        .map((doc) => CoachViewPreference.fromMap(doc.id, doc.data()))
        .toList();
  });
});

/// Lädt für einen aktiven `coachLinks`-Eintrag gezielt per Einzel-`get()` die
/// aggregierten Dashboard-Daten aus `coachDashboard/{coachId}/athletes/{athleteId}`.
///
/// Warum: `firestore.rules` erlaubt auf `coachDashboard/{coachId}/athletes/{athleteId}`
/// aus Sicherheitsgründen ausschließlich Einzel-`get` mit aktivem `isActiveCoach`-Check
/// (`allow list: if false;`). Bestehende V1-Links ohne Dashboard-Dokument erhalten
/// einen sauberen Minimal-Fallback aus dem `coachLinks`-Dokument.
Future<CoachDashboardAthlete> _loadActiveDashboardAthlete(
  FirebaseFirestore firestore,
  String coachId,
  Map<String, dynamic> linkData,
) async {
  final athleteId = (linkData['athleteId'] as String? ?? '').trim();
  final permissions = linkData['permissions'] as Map<String, dynamic>? ?? {};
  final hasHealth = permissions['health'] == true;
  final fallbackName = (linkData['athleteName'] as String? ?? '').trim();

  try {
    final dashDoc = await firestore
        .collection('coachDashboard')
        .doc(coachId)
        .collection('athletes')
        .doc(athleteId)
        .get();
    if (dashDoc.exists && dashDoc.data() != null) {
      return CoachDashboardAthlete.fromFirestore(dashDoc);
    }
  } catch (_) {
    // Falls noch kein aggregiertes Dashboard-Dokument vorliegt oder temporär
    // nicht lesbar ist, wird sauber auf die Daten des aktiven coachLinks zurückgefallen.
  }

  String resolvedName = fallbackName.isNotEmpty ? fallbackName : 'Athlet';
  String? avatarUrl;
  String sport = 'TRIATHLON';

  // Bei V1-Bestandslinks ohne Dashboard-Dokument Name/Avatar/Sportart nachladen
  try {
    final userDoc = await firestore.collection('users').doc(athleteId).get();
    final uData = userDoc.data();
    if (uData != null) {
      final dn = (uData['displayName'] as String? ??
              uData['name'] as String? ??
              '')
          .trim();
      if (dn.isNotEmpty) resolvedName = dn;
      avatarUrl = uData['avatarUrl'] as String? ?? uData['photoUrl'] as String?;
      final sports = uData['primarySports'];
      if (sports is List && sports.isNotEmpty && sports.first is String) {
        sport = (sports.first as String).toUpperCase();
      }
    }
  } catch (_) {
    // Fallback bleibt bestehen
  }

  return CoachDashboardAthlete(
    athleteId: athleteId,
    coachId: coachId,
    name: resolvedName,
    avatarUrl: avatarUrl,
    sport: sport,
    formStatus: CoachAthleteFormStatus.optimal,
    ctl: 0,
    atl: 0,
    tsb: 0,
    compliance7d: 0,
    actualLoad7d: 0,
    plannedLoad7d: 0,
    hasHealthPermission: hasHealth,
    coachLinkStatus: 'ACTIVE',
  );
}

/// Echtzeit-Stream der aktiv freigegebenen Athleten eines Trainers.
///
/// Was: Überwacht ausschließlich `coachLinks` mit `coachId == authUid` und
/// filtert streng auf `status == 'ACTIVE'`. Reichert jeden aktiven Athleten
/// gezielt per Einzel-`get()` aus `coachDashboard/{coachId}/athletes/{athleteId}` an.
/// Warum: Verhindert jegliche Demo-/Fake-Athleten im Produktionspfad und
/// garantiert 100 % Konformität mit `allow list: if false` auf `coachDashboard`.
final coachRawAthletesStreamProvider = StreamProvider.autoDispose
    .family<List<CoachDashboardAthlete>, String>((ref, coachId) {
  ref.watch(authSessionEpochProvider);
  final authUid = ref.watch(authStateChangesProvider).valueOrNull?.uid;
  if (authUid == null || coachId.isEmpty || authUid != coachId) {
    return Stream.value(const []);
  }

  final firestore = FirebaseFirestore.instance;
  return firestore
      .collection('coachLinks')
      .where('coachId', isEqualTo: coachId)
      .limit(kCoachDashboardAthletesLimit)
      .snapshots()
      .asyncMap((snapshot) async {
    final activeDocs = snapshot.docs.where((doc) {
      final data = doc.data();
      final status = (data['status'] as String? ?? '').toUpperCase();
      final athleteId = (data['athleteId'] as String? ?? '').trim();
      return status == 'ACTIVE' && athleteId.isNotEmpty;
    }).toList();

    if (activeDocs.isEmpty) {
      return const <CoachDashboardAthlete>[];
    }

    return Future.wait(
      activeDocs.map(
        (doc) => _loadActiveDashboardAthlete(firestore, coachId, doc.data()),
      ),
    );
  });
});

/// Suchfilter-String für die Tastatursuche (Cmd+K / /).
final coachAthleteSearchQueryProvider = StateProvider<String>((ref) {
  ref.watch(authSessionEpochProvider);
  ref.watch(authStateChangesProvider.select((s) => s.valueOrNull?.uid));
  return '';
});

/// Ausgewählte Athleten-IDs für Batch-Aktionen / Massenzuweisung.
final coachSelectedAthleteIdsProvider = StateProvider<Set<String>>((ref) {
  ref.watch(authSessionEpochProvider);
  ref.watch(authStateChangesProvider.select((s) => s.valueOrNull?.uid));
  return {};
});

/// Aufbereiteter Provider: Gefilterte und sortierte Athletenliste für die Tabelle / das Dashboard.
final coachFilteredAthletesProvider = Provider.autoDispose
    .family<List<CoachDashboardAthlete>, String>((ref, coachId) {
  final rawList =
      ref.watch(coachRawAthletesStreamProvider(coachId)).valueOrNull ?? [];
  final pref = ref.watch(coachActivePreferenceProvider);
  final searchQuery =
      ref.watch(coachAthleteSearchQueryProvider).toLowerCase().trim();

  return rawList.where((a) {
    // 1. Suche
    if (searchQuery.isNotEmpty) {
      final matchesName = a.name.toLowerCase().contains(searchQuery);
      final matchesSport = a.sport.toLowerCase().contains(searchQuery);
      if (!matchesName && !matchesSport) return false;
    }

    // 2. Sportart-Filter
    if (pref.filterSport != null && pref.filterSport!.isNotEmpty) {
      if (a.sport != pref.filterSport) return false;
    }

    // 3. Form-Status-Filter
    if (pref.filterFormStatus != null && pref.filterFormStatus!.isNotEmpty) {
      if (a.formStatus.name != pref.filterFormStatus) return false;
    }

    // 4. Nur Alerts
    if (pref.alertOnly && a.alert == null) {
      return false;
    }

    return true;
  }).toList()
    ..sort((a, b) {
      int cmp = 0;
      switch (pref.sortField) {
        case 'compliance7d':
          cmp = a.compliance7d.compareTo(b.compliance7d);
          break;
        case 'ctl':
          cmp = a.ctl.compareTo(b.ctl);
          break;
        case 'daysRemaining':
          final aDays = (a.raceGoal?['daysRemaining'] as num?)?.toInt() ?? 9999;
          final bDays = (b.raceGoal?['daysRemaining'] as num?)?.toInt() ?? 9999;
          cmp = aDays.compareTo(bDays);
          break;
        case 'name':
        default:
          cmp = a.name.compareTo(b.name);
          break;
      }
      return pref.sortAscending ? cmp : -cmp;
    });
});
