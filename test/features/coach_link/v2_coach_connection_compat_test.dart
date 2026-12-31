/// Datei-Header: `test/features/coach_link/v2_coach_connection_compat_test.dart`
/// Zweck: Widget-Tests für Commit 2 (Athlet ↔ Trainer V1→V2-Kompatibilität):
/// 1. Einladungscode-Dialog erfordert explizite DSGVO-Einwilligung vor dem Absenden.
/// 2. CoachAthletesTable zeigt den Trennen-Button (`onDisconnectAthlete`) in beiden Modi.
/// Architektur-Einordnung: Automatisierter Widget-Test (`test/features/coach_link/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/auth/providers/user_provider.dart';
import 'package:orbit/features/coach_link/models/coach_dashboard_athlete.dart';
import 'package:orbit/features/coach_link/screens/athlete_coach_tab_screen.dart';
import 'package:orbit/features/coach_link/widgets/coach_athletes_table.dart';

void main() {
  group('Commit 2 — V1→V2 Coach-Verbindung & DSGVO-Checkbox', () {
    testWidgets(
      'Einladungscode-Dialog sperrt Verknüpfen ohne DSGVO-Checkbox und aktiviert nach Zustimmung',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              releaseConfigProvider.overrideWithValue(
                const ReleaseScopeState(isV2Enabled: true),
              ),
              authStateChangesProvider.overrideWith(
                (ref) => Stream.value(null),
              ),
              userDocumentProvider.overrideWith(
                (ref) => Stream.value(const <String, dynamic>{
                  'role': 'ATHLETE',
                }),
              ),
            ],
            child: const MaterialApp(home: AthleteCoachTabScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Dialog öffnen
        await tester.tap(find.text('Einladungscode eingeben'));
        await tester.pumpAndSettle();

        // Verknüpfen-Button muss ohne DSGVO-Checkbox deaktiviert sein
        final connectButtonFinder = find.widgetWithText(
          ElevatedButton,
          'Verknüpfen',
        );
        expect(connectButtonFinder, findsOneWidget);
        expect(
          tester.widget<ElevatedButton>(connectButtonFinder).onPressed,
          isNull,
        );

        // DSGVO-Checkbox aktivieren -> Button wird aktiv
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        expect(
          tester.widget<ElevatedButton>(connectButtonFinder).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets(
      'CoachAthletesTable verdrahtet Trennen-Callback (onDisconnectAthlete)',
      (tester) async {
        tester.view.physicalSize = const Size(1800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CoachDashboardAthlete? disconnected;
        const sample = CoachDashboardAthlete(
          athleteId: 'ath_1',
          coachId: 'coach_1',
          name: 'Alex Muster',
          sport: 'RUN',
          formStatus: CoachAthleteFormStatus.optimal,
          ctl: 50,
          atl: 48,
          tsb: 2,
          compliance7d: 90,
          actualLoad7d: 270,
          plannedLoad7d: 300,
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: CoachAthletesTable(
                  athletes: const [sample],
                  onAthleteOpen: (_, __) {},
                  onCreateProposal: (_) {},
                  onDisconnectAthlete: (a) => disconnected = a,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final disconnectBtn = find.byIcon(Icons.link_off);
        expect(disconnectBtn, findsOneWidget);
        await tester.tap(disconnectBtn);
        await tester.pumpAndSettle();
        expect(disconnected?.athleteId, 'ath_1');
      },
    );
  });
}
