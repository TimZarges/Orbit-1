/// Datei-Header: `test/features/integrations/garmin_v1_v2_compat_test.dart`
/// Zweck: Unit- und Widget-Tests für Commit 3 (Garmin V1→V2-Kompatibilität):
/// 1. Fehlende `authVersion` bei verbundenen V1-Konten wird als `OAUTH1_LEGACY` erkannt.
/// 2. `GarminConnectionScreen` zeigt für `OAUTH1_LEGACY` Status „Verbunden“ plus den
///    ruhigen 1-Klick-Upgrade-Hinweis auf OAuth 2.0.
/// Architektur-Einordnung: Automatisierter Test (`test/features/integrations/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/integrations/models/garmin_status.dart';
import 'package:orbit/features/integrations/providers/garmin_provider.dart';
import 'package:orbit/features/integrations/screens/garmin_connection_screen.dart';

void main() {
  group('Commit 3 — Garmin V1→V2 Kompatibilität (OAUTH1_LEGACY)', () {
    test(
      'GarminStatus.fromMap klassifiziert verbundenes V1-Dokument ohne authVersion als OAUTH1_LEGACY',
      () {
        final v1Status = GarminStatus.fromMap(const {
          'state': 'CONNECTED',
          'garminUserId': 'garmin_v1_user',
        });
        expect(v1Status.state, GarminConnectionState.connected);
        expect(v1Status.authVersion, 'OAUTH1_LEGACY');

        final v2Status = GarminStatus.fromMap(const {
          'state': 'CONNECTED',
          'authVersion': 'OAUTH2',
        });
        expect(v2Status.authVersion, 'OAUTH2');
      },
    );

    testWidgets(
      'GarminConnectionScreen zeigt bei OAUTH1_LEGACY Status Verbunden und Upgrade-Karte',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              garminStatusStreamProvider.overrideWith(
                (ref) => Stream.value(
                  const GarminStatus(
                    state: GarminConnectionState.connected,
                    authVersion: 'OAUTH1_LEGACY',
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: GarminConnectionScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Verbunden'), findsOneWidget);
        expect(
          find.byKey(const Key('garmin_legacy_oauth1_upgrade_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('garmin_legacy_oauth1_upgrade_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'GarminConnectionScreen bietet 7 (Standard), 14, 30 und 90 Tage History-Fill-Zeitfenster',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              garminStatusStreamProvider.overrideWith(
                (ref) => Stream.value(
                  const GarminStatus(
                    state: GarminConnectionState.connected,
                    authVersion: 'OAUTH2',
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: GarminConnectionScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('garmin_window_7d')), findsOneWidget);
        expect(find.byKey(const Key('garmin_window_14d')), findsOneWidget);
        expect(find.byKey(const Key('garmin_window_30d')), findsOneWidget);
        expect(find.byKey(const Key('garmin_window_90d')), findsOneWidget);
        // Standard-Auswahl ist 7 Tage
        expect(find.text('Jetzt synchronisieren (7 Tage)'), findsOneWidget);

        // Wechsel auf 30 Tage aktualisiert den Button-Text
        await tester.tap(find.byKey(const Key('garmin_window_30d')));
        await tester.pumpAndSettle();
        expect(find.text('Jetzt synchronisieren (30 Tage)'), findsOneWidget);
      },
    );
  });
}
