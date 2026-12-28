/// Datei-Header: `test/core/design/phase5b_tokens_and_responsive_test.dart`
/// Zweck: Pflicht-Widget- und Token-Tests für Phase 05B (Block 5B.1 & 5B.2).
/// Prüft die 3 verbindlichen Radien, 0 Card-Shadows, FAB-Elevation=0, Power-Farbe
/// `#A15C00` im Light Mode sowie overflow-freies Rendering bei `390×844` (Mobile)
/// und `1440×900` (Desktop) im Light- und Dark-Mode.
/// Architektur-Einordnung: Design-System-Testschicht (`test/core/design/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/design/app_spacing.dart';
import 'package:orbit/core/theme/orbit_professional_theme.dart';
import 'package:orbit/features/analysis/models/form_traffic_light.dart';
import 'package:orbit/features/analysis/widgets/form_traffic_light_card.dart';
import 'package:orbit/features/home/models/race_goal.dart';
import 'package:orbit/features/home/widgets/home_action_banner.dart';
import 'package:orbit/features/home/widgets/race_countdown_card.dart';

/// Hilfsfunktion zum Rendern zentraler V2-Widgets bei exakter Viewport-Größe
/// und ausgewähltem Theme-Modus (Light oder Dark).
Widget _buildViewportHarness({
  required Brightness brightness,
  required Size size,
}) {
  const sampleForm = FormTrafficLight(
    status: FormStatus.wellLoaded,
    ctl: 64,
    atl: 78,
    tsb: -14,
    ratio: -0.22,
    daysOfHistory: 42,
  );

  const sampleRace = RaceGoal(
    id: 'race_1',
    title: 'Ironman 70.3 Kraichgau',
    date: '2027-05-30',
    distance: 'Mitteldistanz',
    targetTime: '4:35:00',
    priority: 'A',
    sport: 'TRIATHLON',
    targetPowerWatts: 245,
  );

  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: OrbitProfessionalTheme.buildLightTheme(),
      darkTheme: OrbitProfessionalTheme.buildDarkTheme(),
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeActionBanner(
                pendingThresholdsCount: 1,
                unreadChatMessagesCount: 2,
                onThresholdsTap: () {},
                onChatTap: () {},
              ),
              const SizedBox(height: 12),
              const FormTrafficLightCard(form: sampleForm),
              const SizedBox(height: 12),
              RaceCountdownCard(raceGoal: sampleRace, onEdit: () {}),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () {},
          icon: const Icon(Icons.add),
          label: const Text('Training planen'),
        ),
      ),
    ),
  );
}

void main() {
  group('Phase 05B Design-Tokens & Kontrast-Garantien', () {
    test('Power-Kanal nutzt #A15C00 im Light Mode und #F6C453 im Dark Mode',
        () {
      expect(
        AppColors.channelPowerFor(isDark: false),
        equals(const Color(0xFFA15C00)),
      );
      expect(
        AppColors.channelPowerFor(isDark: true),
        equals(const Color(0xFFF6C453)),
      );
    });

    test('FormTrafficLight nutzt im Light Mode kein Volt (#CDFB17)', () {
      const form = FormTrafficLight(
        status: FormStatus.wellLoaded,
        ctl: 60,
        atl: 72,
        tsb: -12,
        ratio: -0.2,
        daysOfHistory: 35,
      );
      expect(form.statusColorFor(isDark: false), isNot(equals(AppColors.volt)));
      expect(form.statusColorFor(isDark: true), equals(AppColors.volt));
    });

    test('AppSpacing und Themes erzwingen 3 Radii, 0 Shadows und FAB elevation 0',
        () {
      expect(AppSpacing.radiusCard, equals(16.0));
      expect(AppSpacing.radiusControl, equals(10.0));
      expect(AppSpacing.radiusPill, equals(999.0));

      final light = OrbitProfessionalTheme.buildLightTheme();
      final dark = OrbitProfessionalTheme.buildDarkTheme();

      expect(light.cardTheme.elevation, equals(0));
      expect(dark.cardTheme.elevation, equals(0));
      expect(light.floatingActionButtonTheme.elevation, equals(0));
      expect(dark.floatingActionButtonTheme.elevation, equals(0));
    });
  });

  group('Phase 05B Responsive Overflow-Prüfung (390×844 & 1440×900)', () {
    for (final entry in <String, Size>{
      'Mobile 390×844': const Size(390, 844),
      'Desktop 1440×900': const Size(1440, 900),
    }.entries) {
      for (final brightness in Brightness.values) {
        testWidgets(
          '${entry.key} (${brightness.name}) rendert ohne RenderFlex-Overflow',
          (tester) async {
            await tester.binding.setSurfaceSize(entry.value);
            addTearDown(() => tester.binding.setSurfaceSize(null));

            await tester.pumpWidget(
              _buildViewportHarness(
                brightness: brightness,
                size: entry.value,
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('Form-Ampel'), findsOneWidget);
            expect(find.text('Ironman 70.3 Kraichgau'), findsOneWidget);
            expect(
              find.text('2 neue Nachrichten von deinem Trainer'),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
