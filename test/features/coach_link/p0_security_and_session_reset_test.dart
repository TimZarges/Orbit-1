/// Datei-Header: `test/features/coach_link/p0_security_and_session_reset_test.dart`
/// Zweck: Regression-Tests für Commit 1 (P0 Security):
/// 1. Leerer Coach-Kader enthält 0 Demo-/Fake-Athleten.
/// 2. Account-Wechsel / Sitzungs-Epoche setzt alle benutzergebundenen
///    Coach- und Kalender-Provider restlos zurück (kein Cross-Account-Leak).
/// Architektur-Einordnung: Automatisierter Unit-Test (`test/features/coach_link/`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/calendar/providers/calendar_provider.dart';
import 'package:orbit/features/coach_link/providers/athlete_context_provider.dart';
import 'package:orbit/features/coach_link/providers/coach_dashboard_provider.dart';
import 'package:orbit/features/coach_link/providers/v1_coach_connection_provider.dart';

void main() {
  group('P0 Security: Kein Demo-Leak & sauberer Session-Reset', () {
    test('Unangemeldeter oder leerer Coach-Kader liefert 0 Demo-Athleten', () {
      final container = ProviderContainer(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      addTearDown(container.dispose);

      final athletes = container.read(coachFilteredAthletesProvider('coach_1'));
      expect(athletes, isEmpty);
    });

    test(
      'Erhöhung von authSessionEpochProvider resettet alle Coach- & Kalender-States',
      () {
        final container = ProviderContainer(
          overrides: [
            authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
          ],
        );
        addTearDown(container.dispose);

        // Zustand von Account A simulieren
        container.read(v1SelectedCoachAthleteIdProvider.notifier).state =
            'athlete_account_a';
        container.read(v1CoachTabIndexProvider.notifier).state = 2;
        container.read(coachSelectedAthleteIdsProvider.notifier).state = {
          'athlete_account_a',
        };
        container.read(coachAthleteSearchQueryProvider.notifier).state =
            'Geheim';
        container.read(viewedAthleteIdProvider.notifier).state =
            'athlete_account_a';
        container.read(calendarViewModeProvider.notifier).state =
            CalendarViewMode.month;
        container.read(activitiesStreamLimitProvider.notifier).state = 300;

        // Logout / Account-Wechsel simuliert durch Epochen-Increment
        container.read(authSessionEpochProvider.notifier).state++;

        // Alle benutzergebundenen States müssen sauber zurückgesetzt sein
        expect(container.read(v1SelectedCoachAthleteIdProvider), isNull);
        expect(container.read(v1CoachTabIndexProvider), 0);
        expect(container.read(coachSelectedAthleteIdsProvider), isEmpty);
        expect(container.read(coachAthleteSearchQueryProvider), isEmpty);
        expect(container.read(viewedAthleteIdProvider), isNull);
        expect(
          container.read(calendarViewModeProvider),
          CalendarViewMode.week,
        );
        expect(
          container.read(activitiesStreamLimitProvider),
          kActivitiesStreamDefaultLimit,
        );
      },
    );
  });
}
