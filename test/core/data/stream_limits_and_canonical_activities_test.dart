/// Datei-Header: `test/core/data/stream_limits_and_canonical_activities_test.dart`
/// Zweck: Unit-Tests für Block 2.3 (Phase 02) — stellt sicher, dass alle
/// zentralen Firestore-Stream- und Query-Limits in Repositories und Providern
/// strikt begrenzt sind und kontrollierte Pagination unterstützen.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/analysis/repositories/analysis_repository.dart';
import 'package:orbit/features/coach_link/providers/coach_dashboard_provider.dart';
import 'package:orbit/features/coach_link/providers/v1_coach_connection_provider.dart';
import 'package:orbit/features/diagnostics/repositories/diagnostics_repository.dart';
import 'package:orbit/features/races/repositories/race_repository.dart';

void main() {
  group('Block 2.3 — Gedeckelte Firestore-Stream- & Query-Limits', () {
    test('alle zentralen Stream- und Repository-Limits sind strikt positiv gedeckelt', () {
      expect(kActivitiesStreamDefaultLimit, greaterThan(0));
      expect(kActivitiesStreamDefaultLimit, lessThanOrEqualTo(200));

      expect(AnalysisRepository.maxAggregatesLimit, 366);
      expect(AnalysisRepository.maxPlannedWorkoutsLimit, 200);

      expect(DiagnosticsRepository.maxPendingProposalsLimit, 50);
      expect(DiagnosticsRepository.maxThresholdHistoryLimit, 100);

      expect(RaceRepository.maxRacesLimit, 50);

      expect(kCoachPreferencesLimit, 30);
      expect(kCoachDashboardAthletesLimit, 100);
      expect(kCoachLinksStreamLimit, 50);
      expect(kCoachInvitesStreamLimit, 50);
    });

    test('activitiesStreamLimitProvider startet bei Standard-Limit und erlaubt Pagination', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(activitiesStreamLimitProvider),
        kActivitiesStreamDefaultLimit,
      );

      container.read(activitiesStreamLimitProvider.notifier).state = 240;
      expect(container.read(activitiesStreamLimitProvider), 240);
    });
  });
}
