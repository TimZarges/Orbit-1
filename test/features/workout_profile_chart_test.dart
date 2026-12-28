/// Datei-Header: `test/features/workout_profile_chart_test.dart`
/// Zweck: Widget-Tests für `WorkoutProfileChart` (Phase 05A Block 5A.3).
/// Verifiziert fehlerfreies Rendering im Light- und Dark-Mode bei breiten
/// Blöcken, sehr schmalen Mikro-Intervallen (Auto-Hide ohne Rechteck-Artefakte),
/// Rampen-Segmenten, leerem Zustand sowie Klick-Auswahl auf Balken.
/// Architektur-Einordnung: Widget-Testschicht (`test/features/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/theme/orbit_professional_theme.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/widgets/workout_profile_chart.dart';

/// Hilfsfunktion zum Einbetten des [WorkoutProfileChart] in ein vollständiges
/// ORBIT-Theme (Light oder Dark) mit definierter Viewport-Breite.
Widget _buildThemedChart({
  required WorkoutStructure? structure,
  required Brightness brightness,
  double width = 360,
  double height = 130,
  int? selectedBlockIndex,
  ValueChanged<int>? onBlockSelected,
}) {
  return MaterialApp(
    theme: OrbitProfessionalTheme.buildLightTheme(),
    darkTheme: OrbitProfessionalTheme.buildDarkTheme(),
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: WorkoutProfileChart(
            structure: structure,
            height: height,
            selectedBlockIndex: selectedBlockIndex,
            onBlockSelected: onBlockSelected,
          ),
        ),
      ),
    ),
  );
}

/// Erzeugt ein repräsentatives Workout mit Warmup-Rampe, breitem Schwellenblock
/// und Cooldown zur Prüfung breiter Balken und Rampen.
WorkoutStructure _wideBlocksStructure() {
  return const WorkoutStructure(
    sport: 'BIKE',
    blocks: [
      StepBlock(
        role: WorkoutRole.warmup,
        target: WorkoutTarget.duration(600),
        intensity: PctFtpIntensity(low: 50, high: 75),
      ),
      StepBlock(
        role: WorkoutRole.work,
        target: WorkoutTarget.duration(1200),
        intensity: PctFtpIntensity(low: 95, high: 100),
      ),
      StepBlock(
        role: WorkoutRole.cooldown,
        target: WorkoutTarget.duration(600),
        intensity: PctFtpIntensity(low: 45, high: 65),
      ),
    ],
  );
}

/// Erzeugt ein hochfrequentes Intervall-Workout (20× 30s/30s = 40 schmale Balken),
/// bei dem Balken-Labels automatisch ausgeblendet werden müssen.
WorkoutStructure _narrowMicroIntervalsStructure() {
  return const WorkoutStructure(
    sport: 'BIKE',
    blocks: [
      StepBlock(
        role: WorkoutRole.warmup,
        target: WorkoutTarget.duration(300),
        intensity: ZoneIntensity(low: 1, high: 2),
      ),
      RepeatBlock(
        count: 20,
        blocks: [
          StepBlock(
            role: WorkoutRole.work,
            target: WorkoutTarget.duration(30),
            intensity: PctFtpIntensity(low: 120, high: 130),
          ),
          StepBlock(
            role: WorkoutRole.rest,
            target: WorkoutTarget.duration(30),
            intensity: PctFtpIntensity(low: 50, high: 55),
          ),
        ],
      ),
      StepBlock(
        role: WorkoutRole.cooldown,
        target: WorkoutTarget.duration(300),
        intensity: ZoneIntensity(low: 1, high: 1),
      ),
    ],
  );
}

void main() {
  group('WorkoutProfileChart (Phase 05A)', () {
    testWidgets('zeigt ruhigen Leerzustand bei fehlenden Blöcken',
        (tester) async {
      await tester.pumpWidget(
        _buildThemedChart(
          structure: const WorkoutStructure(sport: 'RUN', blocks: []),
          brightness: Brightness.light,
        ),
      );

      expect(
        find.byKey(const Key('workout_profile_chart_empty')),
        findsOneWidget,
      );
      expect(find.text('Keine Trainingsblöcke vorhanden'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rendert breite Balken und Rampen im Light Mode ohne Fehler',
        (tester) async {
      await tester.pumpWidget(
        _buildThemedChart(
          structure: _wideBlocksStructure(),
          brightness: Brightness.light,
          width: 480,
          selectedBlockIndex: 1,
        ),
      );

      expect(
        find.byKey(const Key('workout_profile_chart_container')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('rendert breite Balken und Rampen im Dark Mode ohne Fehler',
        (tester) async {
      await tester.pumpWidget(
        _buildThemedChart(
          structure: _wideBlocksStructure(),
          brightness: Brightness.dark,
          width: 480,
          selectedBlockIndex: 0,
        ),
      );

      expect(
        find.byKey(const Key('workout_profile_chart_container')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'rendert 40+ schmale Mikro-Intervalle in Light & Dark ohne Overflow oder Artefakte',
      (tester) async {
        // Light Mode mit sehr schmaler Mobile-Breite (280 px)
        await tester.pumpWidget(
          _buildThemedChart(
            structure: _narrowMicroIntervalsStructure(),
            brightness: Brightness.light,
            width: 280,
            height: 110,
          ),
        );
        expect(
          find.byKey(const Key('workout_profile_chart_container')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Dark Mode mit kompakter Mini-Karten-Höhe (72 px)
        await tester.pumpWidget(
          _buildThemedChart(
            structure: _narrowMicroIntervalsStructure(),
            brightness: Brightness.dark,
            width: 280,
            height: 72,
          ),
        );
        expect(
          find.byKey(const Key('workout_profile_chart_container')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('meldet korrekten Block-Index bei Tipp auf das Profil-Chart',
        (tester) async {
      int? tappedIndex;
      await tester.pumpWidget(
        _buildThemedChart(
          structure: _wideBlocksStructure(),
          brightness: Brightness.dark,
          width: 400,
          onBlockSelected: (index) => tappedIndex = index,
        ),
      );

      final container = find.byKey(const Key('workout_profile_chart_container'));
      final center = tester.getCenter(container);
      await tester.tapAt(center);
      await tester.pump();

      // Die Mitte liegt im mittleren 1200s-Schwellenblock (Index 1).
      expect(tappedIndex, equals(1));
      expect(tester.takeException(), isNull);
    });
  });
}
