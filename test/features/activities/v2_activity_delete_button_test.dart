/// Datei-Header: `test/features/activities/v2_activity_delete_button_test.dart`
/// Zweck: Widget-Tests für Commit 2 (v2.0.16):
/// 1. „Einheit löschen“-Button im V2-Detail-Cockpit ist für den Eigentümer-Athleten sichtbar
///    und öffnet den ruhigen Bestätigungsdialog.
/// 2. Für einen Coach (`isCoachViewOverride: true`) ist der Löschen-Button strikt ausgeblendet.
/// Architektur-Einordnung: Automatisierter Widget-Test (`test/features/activities/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';

void main() {
  final sampleActivity = Activity(
    id: 'act_del_1',
    athleteId: 'ath_owner_1',
    sport: 'RUN',
    title: 'Lockerer Dauerlauf',
    startTimeUtc: DateTime.utc(2026, 12, 31, 10, 0),
    durationSec: 1800,
    distanceM: 5000,
    localDate: '2026-12-31',
  );

  group('Commit 2 — V2-Detail-Cockpit Owner-Only Löschen', () {
    testWidgets(
      'Eigentümer-Athlet sieht Einheit-löschen-Button und Bestätigungsdialog',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: V2ActivityDetailCockpitScreen(
                activity: sampleActivity,
                initialStream: const ActivityStream(lengthSec: 0, points: []),
                isCoachViewOverride: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final deleteBtn = find.byKey(const Key('v2_activity_delete_button'));
        await tester.scrollUntilVisible(
          deleteBtn,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(deleteBtn, findsOneWidget);

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        expect(find.text('Einheit dauerhaft löschen?'), findsOneWidget);
        expect(
          find.byKey(const Key('v2_activity_delete_confirm_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Coach (isCoachViewOverride: true) sieht KEINEN Löschen-Button',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: V2ActivityDetailCockpitScreen(
                activity: sampleActivity,
                initialStream: const ActivityStream(lengthSec: 0, points: []),
                isCoachViewOverride: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('v2_activity_delete_button')),
          findsNothing,
        );
      },
    );
  });
}
