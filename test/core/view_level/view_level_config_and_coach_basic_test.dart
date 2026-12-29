/// Datei-Header: `test/core/view_level/view_level_config_and_coach_basic_test.dart`
/// Zweck: Unit- und Widget-Tests für Block B — zentrale `ViewLevelConfig`-Matrix
/// (Athleten-Stufen Basis/Fortgeschritten/Experte, Coach-Basis-Modus & Coach-Voll-Modus,
/// Coach-Sicht-Schutz sowie Overflow-Freiheit bei 390×844 & 1440×900 in Light & Dark).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/core/view_level/view_level_config.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/coach_link/providers/coach_global_mode_provider.dart';
import 'package:orbit/features/home/domain/home_card_resolver.dart';
import 'package:orbit/features/home/models/race_goal.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Erzeugt eine realistische Test-Aktivität mit Laps und `.FIT`-Rohdateipfad.
Activity _buildTestActivity({String? rawFilePath = 'users/ath_1/rawActivities/act_1.fit'}) {
  return Activity(
    id: 'act_1',
    athleteId: 'ath_1',
    startTimeUtc: DateTime.utc(2026, 12, 28, 8, 30),
    localDate: '2026-12-28',
    sport: 'RUN',
    title: 'Schwellenlauf',
    durationSec: 3600,
    movingTimeSec: 3550,
    elapsedTimeSec: 3600,
    distanceM: 12000,
    rawFilePath: rawFilePath,
    summary: ActivitySummary(
      avgHr: 158,
      maxHr: 176,
      avgPaceSecPerKm: 295,
      elevationGainM: 120,
    ),
    laps: [
      ActivityLapData(
        lapIndex: 1,
        durationSec: 1200,
        distanceM: 4000,
        avgHr: 150,
      ),
      ActivityLapData(
        lapIndex: 2,
        durationSec: 1200,
        distanceM: 4200,
        avgHr: 166,
      ),
    ],
  );
}

/// Erzeugt einen kompakten 1-Hz-Test-Stream mit Puls-, Geschwindigkeits- und GPS-Punkten.
ActivityStream _buildTestStream() {
  final points = List<ActivityStreamPoint>.generate(
    120,
    (i) => ActivityStreamPoint(
      timeSec: i,
      hr: 145.0 + (i % 20),
      speedMps: 3.4,
      altitudeM: 100.0 + (i * 0.2),
      lat: 50.110 + (i * 0.0001),
      lng: 8.680 + (i * 0.0001),
    ),
  );
  return ActivityStream(lengthSec: points.length, points: points);
}

void main() {
  group('ViewLevelConfig — Zentrale Sichtbarkeits- & Coach-Sicht-Schutz-Matrix', () {
    test('Athlet Basis blendet komplexe Formeln, Laps, PMC & 1-Hz-Charts aus', () {
      final cfg = ViewLevelConfig.resolve(
        isTrainer: false,
        athleteLevel: ExperienceLevel.beginner,
        coachMode: CoachGlobalMode.fullAnalysis,
      );

      expect(cfg.isTrainer, isFalse);
      expect(cfg.isCoachBasicDownloadMode, isFalse);
      expect(cfg.termLevel, ExperienceLevel.beginner);
      expect(cfg.showDailySummaryAndForm, isTrue);
      expect(cfg.showCoarseZoneBar, isTrue);
      expect(cfg.showGpxPreview, isTrue);
      expect(cfg.showPlanningAndChat, isTrue);
      expect(cfg.showLoadAndTrends, isFalse);
      expect(cfg.showLapBlocks, isFalse);
      expect(cfg.showFormulaBreakdowns, isFalse);
      expect(cfg.showOneHzCharts, isFalse);
      expect(cfg.showPmcDetailAndMmp, isFalse);
      expect(cfg.showThresholdAndDiagnostics, isFalse);
    });

    test('Athlet Fortgeschritten zeigt Belastung, Laps, Zonen & Schwellen, aber noch keine 1-Hz-/PMC-Details', () {
      final cfg = ViewLevelConfig.resolve(
        isTrainer: false,
        athleteLevel: ExperienceLevel.advanced,
        coachMode: CoachGlobalMode.simpleDownload,
      );

      expect(cfg.termLevel, ExperienceLevel.advanced);
      expect(cfg.showLoadAndTrends, isTrue);
      expect(cfg.showLapBlocks, isTrue);
      expect(cfg.showZoneDistributionDetailed, isTrue);
      expect(cfg.showFormulaBreakdowns, isTrue);
      expect(cfg.showThresholdAndDiagnostics, isTrue);
      expect(cfg.showOneHzCharts, isFalse);
      expect(cfg.showPmcDetailAndMmp, isFalse);
    });

    test('Athlet Experte aktiviert volle 1-Hz- & PMC-Datentiefe', () {
      final cfg = ViewLevelConfig.resolve(
        isTrainer: false,
        athleteLevel: ExperienceLevel.expert,
        coachMode: CoachGlobalMode.simpleDownload,
      );

      expect(cfg.termLevel, ExperienceLevel.expert);
      expect(cfg.showOneHzCharts, isTrue);
      expect(cfg.showPmcDetailAndMmp, isTrue);
      expect(cfg.showLapBlocks, isTrue);
      expect(cfg.showFormulaBreakdowns, isTrue);
    });

    test('Coach-Sicht-Schutz: Athlet=Basis beschneidet Coach=Vollanalyse niemals', () {
      final cfg = ViewLevelConfig.resolve(
        isTrainer: true,
        athleteLevel: ExperienceLevel.beginner,
        coachMode: CoachGlobalMode.fullAnalysis,
      );

      expect(cfg.isTrainer, isTrue);
      expect(cfg.isCoachBasicDownloadMode, isFalse);
      expect(cfg.termLevel, ExperienceLevel.expert);
      expect(cfg.showOneHzCharts, isTrue);
      expect(cfg.showPmcDetailAndMmp, isTrue);
      expect(cfg.showFitDownloadProminent, isTrue);
      expect(cfg.showPlanningAndChat, isTrue);
    });

    test('Coach-Basis-Modus: Volle Planung & Chat, prominenter .FIT-Download, keine 1-Hz-/PMC-Charts', () {
      final cfg = ViewLevelConfig.resolve(
        isTrainer: true,
        athleteLevel: ExperienceLevel.expert,
        coachMode: CoachGlobalMode.simpleDownload,
      );

      expect(cfg.isTrainer, isTrue);
      expect(cfg.isCoachBasicDownloadMode, isTrue);
      expect(cfg.showPlanningAndChat, isTrue);
      expect(cfg.showFitDownloadProminent, isTrue);
      expect(cfg.showOneHzCharts, isFalse);
      expect(cfg.showPmcDetailAndMmp, isFalse);
      expect(cfg.showFormulaBreakdowns, isFalse);
      expect(cfg.showLapBlocks, isFalse);
    });

    test('Single Source of Truth: settings.coachMode synchronisiert coachGlobalModeProvider bidirektional ohne Widerspruch', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(coachGlobalModeProvider), CoachGlobalMode.fullAnalysis);

      container
          .read(settingsControllerProvider.notifier)
          .setCoachMode(CoachGlobalMode.simpleDownload);
      expect(
        container.read(settingsControllerProvider).coachMode,
        CoachGlobalMode.simpleDownload,
      );
      expect(
        container.read(coachGlobalModeProvider),
        CoachGlobalMode.simpleDownload,
      );

      container
          .read(settingsControllerProvider.notifier)
          .setCoachMode(CoachGlobalMode.fullAnalysis);
      expect(
        container.read(coachGlobalModeProvider),
        CoachGlobalMode.fullAnalysis,
      );
    });

    test('Renn-Countdown: ohne Rennen kein Platzhalter, mit aktivem Rennen sichtbar', () {
      const resolver = HomeCardResolver();
      final withoutRace = resolver.resolveVisibleCards(
        const HomeCardContext(
          isBrandNewUser: false,
          hasRecentActivity: true,
        ),
      );
      expect(withoutRace.contains(HomeCardType.raceCountdown), isFalse);

      final futureDate = DateTime.now().add(const Duration(days: 30));
      final dateStr =
          '${futureDate.year.toString().padLeft(4, '0')}-${futureDate.month.toString().padLeft(2, '0')}-${futureDate.day.toString().padLeft(2, '0')}';
      final withRace = resolver.resolveVisibleCards(
        HomeCardContext(
          isBrandNewUser: false,
          hasRecentActivity: true,
          raceGoal: RaceGoal(
            id: 'r1',
            title: 'Frankfurt Marathon',
            date: dateStr,
            sport: 'RUN',
            priority: 'A',
          ),
        ),
      );
      expect(withRace.contains(HomeCardType.raceCountdown), isTrue);
    });
  });

  group('V2ActivityDetailCockpitScreen — Coach-Basis-Modus, Athlet-Basis & Responsive Overflow', () {
    testWidgets('Coach-Basis-Modus zeigt Download-Button statt 1-Hz-Charts (390x844 Light & 1440x900 Dark)', (tester) async {
      final coachBasicCfg = ViewLevelConfig.resolve(
        isTrainer: true,
        athleteLevel: ExperienceLevel.expert,
        coachMode: CoachGlobalMode.simpleDownload,
      );

      for (final scenario in const [
        (size: Size(390, 844), dark: false),
        (size: Size(1440, 900), dark: true),
      ]) {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.dark ? ThemeMode.dark : ThemeMode.light,
              home: V2ActivityDetailCockpitScreen(
                activity: _buildTestActivity(),
                initialStream: _buildTestStream(),
                isCoachViewOverride: true,
                viewLevelConfigOverride: coachBasicCfg,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('coach_basic_download_card')), findsOneWidget);
        expect(find.byKey(const Key('coach_basic_fit_download_btn')), findsOneWidget);
        expect(find.byKey(const Key('v2_one_hz_charts_card')), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Coach-Basis-Modus zeigt ruhigen Hinweis wenn keine .FIT-Rohdatei vorhanden ist', (tester) async {
      final coachBasicCfg = ViewLevelConfig.resolve(
        isTrainer: true,
        athleteLevel: ExperienceLevel.advanced,
        coachMode: CoachGlobalMode.simpleDownload,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: V2ActivityDetailCockpitScreen(
              activity: _buildTestActivity(rawFilePath: null),
              initialStream: _buildTestStream(),
              isCoachViewOverride: true,
              viewLevelConfigOverride: coachBasicCfg,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('coach_basic_no_raw_file_hint')), findsOneWidget);
      expect(find.byKey(const Key('coach_basic_fit_download_btn')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Athlet Basis zeigt ruhige Basiswerte ohne Formelwand oder 1-Hz-Charts', (tester) async {
      final athleteBasicCfg = ViewLevelConfig.resolve(
        isTrainer: false,
        athleteLevel: ExperienceLevel.beginner,
        coachMode: CoachGlobalMode.fullAnalysis,
      );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: V2ActivityDetailCockpitScreen(
              activity: _buildTestActivity(),
              initialStream: _buildTestStream(),
              isCoachViewOverride: false,
              viewLevelConfigOverride: athleteBasicCfg,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('athlete_basic_metrics_card')), findsOneWidget);
      expect(find.byKey(const Key('v2_one_hz_charts_card')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
