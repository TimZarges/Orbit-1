/// Datei-Header: `test/features/v2_lap_blocks_thresholds_test.dart`
/// Zweck: Widget-Tests für Block 3.4 (Phase 03) — stellt sicher, dass `V2LapBlocksCard`
/// mit realen Schwellenwerten (`ftpWatts`, `lthrBpm`, `thresholdPaceSecPerKm`) echte Zonen-Labels
/// rendert und ohne Schwellenwerte Runden strikt neutral (ohne geratene Z1–Z5-Farben/-Labels) anzeigt.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/widgets/v2_lap_blocks_card.dart';

void main() {
  final sampleRunLaps = <ActivityLapData>[
    ActivityLapData(
      lapIndex: 1,
      durationSec: 600,
      distanceM: 2000,
      avgPaceSecPerKm: 300,
      avgHr: 145,
    ),
    ActivityLapData(
      lapIndex: 2,
      durationSec: 600,
      distanceM: 2500,
      avgPaceSecPerKm: 240,
      avgHr: 168,
    ),
  ];

  group('Block 3.4 — V2LapBlocksCard Schwellenwerte vs. neutrale Darstellung', () {
    testWidgets('zeigt mit gesetzter LTHR echte kanonische Zonen-Labels (Z2 & Z4)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: V2LapBlocksCard(
                laps: sampleRunLaps,
                sport: 'RUN',
                lthrBpm: 170,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 145 / 170 = 85.3 % -> Z2; 168 / 170 = 98.8 % -> Z4
      expect(find.text('Z2'), findsOneWidget);
      expect(find.text('Z4'), findsOneWidget);
    });

    testWidgets('zeigt ohne Schwellenwerte keinerlei geratene Z1–Z5-Zonenlabels', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: V2LapBlocksCard(
                laps: sampleRunLaps,
                sport: 'RUN',
                // Bewusst alle Schwellenwerte null -> keine künstliche Min-Max-Pace-Zonenfärbung
                ftpWatts: null,
                lthrBpm: null,
                maxHrBpm: null,
                thresholdPaceSecPerKm: null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Runden-Indizes L1 & L2 sind sichtbar, aber KEINE gefakten Z1–Z5-Labels
      expect(find.text('L1'), findsOneWidget);
      expect(find.text('L2'), findsOneWidget);
      expect(find.text('Z1'), findsNothing);
      expect(find.text('Z2'), findsNothing);
      expect(find.text('Z3'), findsNothing);
      expect(find.text('Z4'), findsNothing);
      expect(find.text('Z5'), findsNothing);
    });
  });
}
