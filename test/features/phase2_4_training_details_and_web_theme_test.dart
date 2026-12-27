/// Datei-Header: `test/features/phase2_4_training_details_and_web_theme_test.dart`
/// Zweck: Umfassende Unit- und Widget-Tests für SCHRITT 1 (Dev-Auto-Login-Schutz &
/// Web-Farbsystem `COLOR_SYSTEM_V1.md`) sowie SCHRITT 2 (Phase 2.4 Trainingsdetails,
/// TRIMPexp inkl. `NO_HR` & >100, GAP Minetti 2002, Sliding-Window-PRs, Inline-Rechenwege,
/// GPX-Volt-Spur und 2D-RPE-Quadrant).
/// Architektur-Einordnung: Test-Suite (`test/features/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/dev_auto_login_service.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/activities/domain/v2_activity_analytics.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_data_quality.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';
import 'package:orbit/features/coach_link/models/coach_dashboard_athlete.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/coach_link/providers/coach_global_mode_provider.dart';
import 'package:orbit/features/coach_link/widgets/coach_athletes_table.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Test-Controller für deterministische Sprache & Theme in Widget-Tests.
class _FixedSettingsController extends SettingsController {
  final AppSettings _fixed;
  _FixedSettingsController(this._fixed);

  @override
  AppSettings build() => _fixed;
}

/// Erzeugt einen realistischen 1-Hz-Lauf-Stream mit Steigung, GPS-Runde und schnellem Abschnitt.
ActivityStream _buildRunStream({
  required bool includeHr,
  required bool includeAltitude,
  required bool includeGps,
  double hrDropoutRatio = 0.0,
}) {
  final points = <ActivityStreamPoint>[];
  var cumDist = 0.0;
  for (var i = 0; i < 600; i++) {
    // Schneller 1-km-Abschnitt ab Sekunde 150 (4.5 m/s), sonst 3.4 m/s
    final speed = (i >= 150 && i < 400) ? 4.5 : 3.4;
    if (i > 0) cumDist += speed;

    final isDropout =
        hrDropoutRatio > 0 && (i % (1 / hrDropoutRatio).round() == 0);
    final hr = (!includeHr || isDropout)
        ? null
        : ((i >= 150 && i < 400) ? 176.0 : 148.0);
    final alt = includeAltitude ? 100.0 + i * 0.22 : null;
    final lat = includeGps ? 50.1109 + i * 0.00001 : null;
    final lng = includeGps ? 8.6821 + i * 0.000015 : null;

    points.add(
      ActivityStreamPoint(
        timeSec: i,
        hr: hr,
        speedMps: speed,
        altitudeM: alt,
        cadence: 176,
        lat: lat,
        lng: lng,
        distanceM: cumDist,
      ),
    );
  }
  return ActivityStream(lengthSec: 600, points: points);
}

void main() {
  group('SCHRITT 1: DevAutoLoginService Sicherheits-Schranken', () {
    test('sperrt automatischen Login strikt in Produktion und ohne Emulator', () {
      expect(
        DevAutoLoginService.shouldAttemptAutoLogin(
          isDebugMode: false,
          useFirebaseEmulator: true,
          email: 'athlet.dev@orbit-test.local',
          password: 'secret',
          hasCurrentUser: false,
          alreadyAttempted: false,
        ),
        isFalse,
      );
      expect(
        DevAutoLoginService.shouldAttemptAutoLogin(
          isDebugMode: true,
          useFirebaseEmulator: false,
          email: 'athlet.dev@orbit-test.local',
          password: 'secret',
          hasCurrentUser: false,
          alreadyAttempted: false,
        ),
        isFalse,
      );
    });

    test('erlaubt Login nur einmalig bei Kaltstart, leerer Session & Zugangsdaten', () {
      expect(
        DevAutoLoginService.shouldAttemptAutoLogin(
          isDebugMode: true,
          useFirebaseEmulator: true,
          email: 'coach.dev@orbit-test.local',
          password: 'secret',
          hasCurrentUser: false,
          alreadyAttempted: false,
        ),
        isTrue,
      );
      // Nach manuellem Ausloggen (alreadyAttempted == true) nicht erneut einloggen
      expect(
        DevAutoLoginService.shouldAttemptAutoLogin(
          isDebugMode: true,
          useFirebaseEmulator: true,
          email: 'coach.dev@orbit-test.local',
          password: 'secret',
          hasCurrentUser: false,
          alreadyAttempted: true,
        ),
        isFalse,
      );
      // Ohne --dart-define Zugangsdaten niemals starten
      expect(
        DevAutoLoginService.shouldAttemptAutoLogin(
          isDebugMode: true,
          useFirebaseEmulator: true,
          email: '',
          password: '',
          hasCurrentUser: false,
          alreadyAttempted: false,
        ),
        isFalse,
      );
    });
  });

  group('SCHRITT 1: Web-Farbsystem (COLOR_SYSTEM_V1.md) in Light & Dark Mode', () {
    const demoAthlete = CoachDashboardAthlete(
      athleteId: 'ath_1',
      coachId: 'coach_1',
      name: 'Lukas Testathlet',
      sport: 'TRIATHLON',
      formStatus: CoachAthleteFormStatus.optimal,
      ctl: 64,
      atl: 58,
      tsb: 6,
      compliance7d: 92,
      actualLoad7d: 420,
      plannedLoad7d: 455,
      latestActivity: {
        'title': 'Tempolauf',
        'durationSec': 2700,
        'distanceM': 10500,
        'avgHr': 164,
      },
    );

    testWidgets('CoachAthletesTable nutzt im Light Mode Navy statt Volt & kein techGrey',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachGlobalModeProvider
                .overrideWith((ref) => CoachGlobalMode.simpleDownload),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: CoachAthletesTable(
                athletes: const [demoAthlete],
                onAthleteOpen: (_, __) {},
                onCreateProposal: (_) {},
              ),
            ),
          ),
        ),
      );

      final table = tester.widget<DataTable>(find.byType(DataTable));
      final headingColor = table.headingRowColor?.resolve(<WidgetState>{});
      // Muss die helle Subtilfläche (#EEF2F7) nutzen und NIEMALS Slate (#64748B)
      expect(headingColor, AppColors.lightSecondarySurface);

      final downloadBtn =
          tester.widget<ElevatedButton>(find.byType(ElevatedButton).first);
      final bg = downloadBtn.style?.backgroundColor?.resolve(<WidgetState>{});
      // Light Mode Primär-Akzent ist strikt Logo-Navy (#001F47), NIEMALS Volt (#CDFB17)
      expect(bg, AppColors.navy);
      expect(bg, isNot(AppColors.volt));
    });

    testWidgets('CoachAthletesTable nutzt im Dark Mode dunkle Karten & Logo-Volt Akzent',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachGlobalModeProvider
                .overrideWith((ref) => CoachGlobalMode.simpleDownload),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: CoachAthletesTable(
                athletes: const [demoAthlete],
                onAthleteOpen: (_, __) {},
                onCreateProposal: (_) {},
              ),
            ),
          ),
        ),
      );

      final table = tester.widget<DataTable>(find.byType(DataTable));
      final headingColor = table.headingRowColor?.resolve(<WidgetState>{});
      expect(headingColor, AppColors.darkSubtleSurface);

      final downloadBtn =
          tester.widget<ElevatedButton>(find.byType(ElevatedButton).first);
      final bg = downloadBtn.style?.backgroundColor?.resolve(<WidgetState>{});
      expect(bg, AppColors.volt);
    });
  });

  group('SCHRITT 2: Phase 2.4 Analytics (TRIMPexp, GAP Minetti 2002, Sliding PRs)', () {
    test('TRIMPexp berechnet 1-Hz-Werte ungedeckelt (> 100) und liefert bei NO_HR strikt null',
        () {
      final noHrRes = V2ActivityAnalytics.calculateTrimpExpFrom1Hz(
        heartRateStream: [null, null, 0, null],
        restingHrBpm: 50,
        maxHrBpm: 190,
      );
      expect(noHrRes.hrStatus, TrimpHrStatus.noHr);
      expect(noHrRes.rawTrimp, isNull);
      expect(noHrRes.normalizedLoad, isNull);

      final hardRes = V2ActivityAnalytics.calculateTrimpExpFrom1Hz(
        heartRateStream: List<double>.filled(3600, 178),
        restingHrBpm: 50,
        maxHrBpm: 190,
        gender: TrimpGender.male,
        personalAnchorOverride: 95,
      );
      expect(hardRes.hrStatus, TrimpHrStatus.complete);
      expect(hardRes.normalizedLoad, greaterThan(150));
    });

    test('GAP nach Minetti 2002 fehlt sauber ohne Höhen-Stream und beschleunigt Bergauflauf',
        () {
      final noAlt = V2ActivityAnalytics.calculateGapMinetti2002(
        speedStreamMps: List<double>.filled(300, 3.4),
        altitudeStreamM: List<double?>.filled(300, null),
      );
      expect(noAlt, isNull);

      final uphill = V2ActivityAnalytics.calculateGapMinetti2002(
        speedStreamMps: List<double>.filled(300, 3.0),
        altitudeStreamM: List<double>.generate(300, (i) => 100 + i * 0.24),
      );
      expect(uphill, isNotNull);
      expect(uphill!.avgGapSecPerKm, lessThan(uphill.avgRawPaceSecPerKm));
    });

    test('Sliding-Window-PR-Erkennung nutzt Elapsed Time und vergleicht gegen Geräte-PRs',
        () {
      final stream = _buildRunStream(
        includeHr: true,
        includeAltitude: true,
        includeGps: true,
      );
      final prs = V2ActivityAnalytics.detectSlidingWindowPrs(
        points: stream.points,
        deviceRecordsSec: const {'400m': 93.0, '1km': 230.0},
      );

      final pr400 = prs.firstWhere((p) => p.key == '400m');
      final pr1k = prs.firstWhere((p) => p.key == '1km');
      expect(pr400.elapsedTimeSec, closeTo(88.9, 1.0));
      expect(pr400.isFasterThanDevice, isTrue);
      expect(pr1k.elapsedTimeSec, closeTo(222.2, 1.5));
      expect(pr1k.isFasterThanDevice, isTrue);
    });
  });

  group('SCHRITT 2: Phase 2.4 Cockpit Widget-Tests (Inline-Rechenweg, NO_HR, GPX, 2D-RPE)',
      () {
    testWidgets(
      'Inline-Rechenweg klappt ohne Popup auf, GPX-Canvas sichtbar und Athlet speichert 2D-RPE',
      (tester) async {
        ActivityRpe2d? savedRpe;
        final stream = _buildRunStream(
          includeHr: true,
          includeAltitude: true,
          includeGps: true,
        );
        final act = Activity(
          id: 'act_run_1',
          athleteId: 'ath_1',
          startTimeUtc: DateTime.utc(2026, 11, 26, 7, 30),
          localDate: '2026-11-26',
          sport: 'RUN',
          title: 'Tempolauf mit Steigung',
          durationSec: 600,
          movingTimeSec: 600,
          elapsedTimeSec: 640,
          distanceM: 2290,
          summary: ActivitySummary(
            avgHr: 160,
            maxHr: 178,
            avgPaceSecPerKm: 262,
            elevationGainM: 132,
          ),
          dataQuality: const ActivityDataQuality(
            movingTimeSec: 600,
            elapsedTimeSec: 640,
            pausedTimeSec: 40,
            totalSamples: 600,
            validHrSamples: 600,
            missingHrSamples: 0,
            hrMissingPercent: 0,
            hasHeartRate: true,
            hasHrDropoutWarning: false,
            hrStatus: ActivityHrStatus.complete,
            metricSources: {'avgHr': 'DEVICE'},
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsControllerProvider.overrideWith(
                () => _FixedSettingsController(const AppSettings(languageCode: 'de')),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: V2ActivityDetailCockpitScreen(
                activity: act,
                initialStream: stream,
                restingHrOverride: 48,
                maxHrOverride: 192,
                lthrOverride: 172,
                genderOverride: TrimpGender.male,
                personalTrimpAnchorOverride: 40,
                deviceRecordsOverride: const {'400m': 94, '1km': 235},
                isCoachViewOverride: false,
                onSaveRpe2dOverride: (val) async => savedRpe = val,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Inline-Rechenweg ist anfangs eingeklappt
        expect(find.byKey(const Key('v2_metric_breakdown_trimp')), findsNothing);

        // Tipp auf TRIMPexp klappt Rechenweg inline auf (KEIN Dialog/Modal)
        await tester.tap(find.byKey(const Key('v2_metric_toggle_trimp')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('v2_metric_breakdown_trimp')),
          findsOneWidget,
        );
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.textContaining('TRIMPexp ='), findsOneWidget);

        // GPX-Spur (#CDFB17) im DSGVO-Default (Minimal-Offline-Karte ohne externe Tiles) vorhanden
        expect(
          find.byKey(const Key('v2_gpx_minimal_offline_map')),
          findsOneWidget,
        );

        // 2D-RPE Quadrant: speichern als Athlet
        final saveBtn = find.byKey(const Key('v2_rpe_save_button'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(savedRpe, isNotNull);
        expect(savedRpe!.effort, inInclusiveRange(1, 10));
        expect(savedRpe!.feeling, inInclusiveRange(1, 10));
      },
    );

    testWidgets(
      'NO_HR und fehlende Höhe zeigen ehrlich „ohne Puls“ (nie 0) & Coach sieht 2D-RPE read-only',
      (tester) async {
        final stream = _buildRunStream(
          includeHr: false,
          includeAltitude: false,
          includeGps: false,
        );
        final act = Activity(
          id: 'act_no_hr',
          athleteId: 'ath_1',
          startTimeUtc: DateTime.utc(2026, 11, 20, 18, 0),
          localDate: '2026-11-20',
          sport: 'RUN',
          title: 'Laufband ohne Pulsgurt',
          durationSec: 600,
          movingTimeSec: 600,
          elapsedTimeSec: 620,
          distanceM: 2290,
          summary: ActivitySummary(avgPaceSecPerKm: 262),
          dataQuality: const ActivityDataQuality(
            movingTimeSec: 600,
            elapsedTimeSec: 620,
            pausedTimeSec: 20,
            totalSamples: 600,
            validHrSamples: 0,
            missingHrSamples: 600,
            hrMissingPercent: 100,
            hasHeartRate: false,
            hasHrDropoutWarning: false,
            hrStatus: ActivityHrStatus.noHr,
          ),
          rpe2d: const ActivityRpe2d(effort: 7, feeling: 6),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsControllerProvider.overrideWith(
                () => _FixedSettingsController(const AppSettings(languageCode: 'de')),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: V2ActivityDetailCockpitScreen(
                activity: act,
                initialStream: stream,
                isCoachViewOverride: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // NO_HR-Banner und „ohne Puls“ statt Belastung 0
        expect(find.byKey(const Key('v2_no_hr_banner')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('v2_metric_value_trimp')))
              .data,
          'ohne Puls',
        );
        // GAP darf ohne Höhe nicht berechnet werden
        expect(find.textContaining('Ohne Höhe kein GAP'), findsOneWidget);
        // Coach-Leseansicht: kein Speichern-Button für 2D-RPE
        expect(find.byKey(const Key('v2_rpe_save_button')), findsNothing);
        expect(find.text('7 / 10'), findsOneWidget);
      },
    );
  });
}
