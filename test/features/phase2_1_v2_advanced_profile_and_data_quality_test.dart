/// Datei-Header: `test/features/phase2_1_v2_advanced_profile_and_data_quality_test.dart`
/// Zweck: Automatisierte Unit- und Widget-Tests für ORBIT V2.0.0 Phase 2.1:
/// 1. „Profil Fortgeschritten“ (`AdvancedProfileData`, `AdvancedProfileValidator`,
///    `V2AdvancedProfileView`) in DE/EN, Light/Dark Mode sowie Coach-Ansicht.
/// 2. Datenqualitäts-Modell (`ActivityDataQuality`) für Bewegungszeit vs. Gesamtzeit,
///    Puls-Lücken (> 5 %), „ohne Puls“ (`NO_HR`) und Quellen (`DEVICE` vs. `CALCULATED`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/activities/models/activity_data_quality.dart';
import 'package:orbit/features/profile/models/advanced_profile_data.dart';
import 'package:orbit/features/profile/widgets/v2_advanced_profile_view.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Hilfsklasse für deterministische Sprache/Theme in isolierten Widget-Tests.
class _FixedSettingsNotifier extends SettingsController {
  final AppSettings _fixed;

  _FixedSettingsNotifier(this._fixed);

  @override
  AppSettings build() => _fixed;
}

/// Baut eine Test-App im gewünschten Theme (Light/Dark) und Sprachmodus (DE/EN).
Widget _buildTestApp({
  required Widget child,
  required String lang,
  required ThemeMode themeMode,
}) {
  return ProviderScope(
    overrides: [
      settingsControllerProvider.overrideWith(
        () => _FixedSettingsNotifier(
          AppSettings(
            languageCode: lang,
            themeMode: themeMode,
            countryCode: 'DE',
          ),
        ),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: child,
    ),
  );
}

void main() {
  group('AdvancedProfileData & Validator (Phase 2.1)', () {
    test('liest V1-Altpfade und V2-Felder abwärtskompatibel aus Firestore', () {
      final legacyAndV2Doc = <String, dynamic>{
        'profile': {
          'restingHrBpm': 47,
          'maxHrBpm': 191,
        },
        'thresholds': {
          'maxHrSource': 'MEASURED_10S',
          'lthrBpm': 171,
          'lthrMeasuredAt': '2026-10-15',
          'runThresholdPaceSecPerKm': 255,
          'runThresholdMeasuredAt': '2026-10-10',
          'swimCssSecPer100m': 95,
          'ftpW': 290,
          'ftpMeasuredAt': '2026-10-12',
        },
        'personalBests': {
          '5km': {
            'timeSec': 1185,
            'achievedAt': '2026-09-20',
            'source': 'DEVICE',
          },
          'halfMarathon': {
            'timeSec': 5130,
            'achievedAt': '2026-10-05',
            'source': 'CALCULATED',
          },
        },
      };

      final parsed = AdvancedProfileData.fromUserDoc(legacyAndV2Doc);

      expect(parsed.restingHrBpm, 47);
      expect(parsed.maxHrBpm, 191);
      expect(parsed.maxHrSource, MaxHrSource.measured10s);
      expect(parsed.lthrBpm, 171);
      expect(parsed.lthrMeasuredAt, DateTime(2026, 10, 15));
      expect(parsed.runThresholdPaceSecPerKm, 255);
      expect(parsed.swimThresholdPaceSecPer100m, 95);
      expect(parsed.ftpWatts, 290);
      expect(parsed.personalBests[PrDistance.d5km]?.timeSec, 1185);
      expect(
        parsed.personalBests[PrDistance.d5km]?.source,
        MetricDataSource.device,
      );
      expect(parsed.personalBests[PrDistance.halfMarathon]?.timeSec, 5130);
      expect(
        parsed.personalBests[PrDistance.halfMarathon]?.source,
        MetricDataSource.calculated,
      );
    });

    test('alle Felder sind optional (Datenminimierung) und sauber validiert', () {
      // Leere Eingaben sind zulässig
      expect(AdvancedProfileValidator.validateRestingHr('', isEn: false), isNull);
      expect(AdvancedProfileValidator.validateMaxHr('', isEn: false), isNull);
      expect(AdvancedProfileValidator.validateLthr('', isEn: false), isNull);
      expect(AdvancedProfileValidator.validateFtpWatts('', isEn: false), isNull);
      expect(
        AdvancedProfileValidator.validateRunThresholdPace('', isEn: false),
        isNull,
      );
      expect(
        AdvancedProfileValidator.validateSwimThresholdPace('', isEn: false),
        isNull,
      );

      // Ungültige Grenzwerte & Kreuzprüfungen schlagen fehl
      expect(
        AdvancedProfileValidator.validateRestingHr('15', isEn: false),
        isNotNull,
      );
      expect(
        AdvancedProfileValidator.validateMaxHr(
          '105',
          restingHrRaw: '110',
          isEn: false,
        ),
        isNotNull,
      );
      expect(
        AdvancedProfileValidator.validateLthr(
          '195',
          maxHrRaw: '190',
          isEn: true,
        ),
        contains('cannot exceed'),
      );
      expect(
        AdvancedProfileValidator.validateFtpWatts('900', isEn: true),
        isNotNull,
      );
      expect(
        AdvancedProfileValidator.validateRunThresholdPace('99:99', isEn: false),
        isNotNull,
      );
      expect(
        AdvancedProfileValidator.validateSwimThresholdPace('0:10', isEn: true),
        isNotNull,
      );

      // Gültige Formatierung & Parsing von Pace und PR-Dauer
      expect(AdvancedProfileValidator.parsePaceToSeconds('4:15'), 255);
      expect(AdvancedProfileValidator.formatPace(255), '4:15');
      expect(AdvancedProfileValidator.parseDurationToSeconds('1:25:30'), 5130);
      expect(AdvancedProfileValidator.formatDuration(5130), '1:25:30');
    });
  });

  group('ActivityDataQuality Model (Phase 2.1)', () {
    test('parst Bewegungszeit vs. Gesamtzeit, Puls-Lücken > 5 % und Quellen', () {
      final dq = ActivityDataQuality.fromMap({
        'movingTimeSec': 3400,
        'elapsedTimeSec': 3600,
        'pausedTimeSec': 200,
        'totalSamples': 100,
        'validHrSamples': 90,
        'missingHrSamples': 10,
        'hrMissingPercent': 10.0,
        'hasHeartRate': true,
        'hasHrDropoutWarning': true,
        'hrStatus': 'DROPOUT_WARNING',
        'metricSources': {
          'avgHr': 'DEVICE',
          'orbitLoad': 'CALCULATED',
        },
      });

      expect(dq.movingTimeSec, 3400);
      expect(dq.elapsedTimeSec, 3600);
      expect(dq.pausedTimeSec, 200);
      expect(dq.hrMissingPercent, 10.0);
      expect(dq.hasHrDropoutWarning, isTrue);
      expect(dq.hrStatus, ActivityHrStatus.dropoutWarning);
      expect(dq.isWithoutHeartRate, isFalse);
      expect(dq.sourceFor('avgHr'), 'DEVICE');
      expect(dq.sourceFor('orbitLoad'), 'CALCULATED');
    });

    test('markiert Einheiten ohne Puls eindeutig als NO_HR', () {
      final dq = ActivityDataQuality.fromMap({
        'movingTimeSec': 1800,
        'elapsedTimeSec': 1800,
        'totalSamples': 1800,
        'validHrSamples': 0,
        'missingHrSamples': 1800,
        'hrMissingPercent': 100.0,
        'hasHeartRate': false,
        'hasHrDropoutWarning': false,
        'hrStatus': 'NO_HR',
      });

      expect(dq.isWithoutHeartRate, isTrue);
      expect(dq.hrStatus, ActivityHrStatus.noHr);
      expect(dq.hasHrDropoutWarning, isFalse);
    });
  });

  group('V2AdvancedProfileView Widget-Tests (DE/EN, Light/Dark, Coach)', () {
    testWidgets('rendert DE im Light Mode (Navy-Akzent), validiert und speichert',
        (tester) async {
      Map<String, dynamic>? savedPayload;

      await tester.pumpWidget(
        _buildTestApp(
          lang: 'de',
          themeMode: ThemeMode.light,
          child: V2AdvancedProfileView(
            initialUserDocOverride: const {},
            onSaveOverride: (payload) async {
              savedPayload = payload;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Deutsche Überschriften & Clean Professional Light Mode prüfen
      expect(find.text('Profil & Einstellungen'), findsOneWidget);
      expect(find.byKey(const Key('v2_profile_level_selector')), findsOneWidget);
      expect(find.text('Herzfrequenz-Basis'), findsOneWidget);
      // Im Einsteiger-Niveau sind Experten-Sektionen verborgen -> auf Experte umschalten
      expect(find.text('Persönliche Bestleistungen (PRs)'), findsNothing);
      await tester.ensureVisible(find.text('Experte'));
      await tester.tap(find.text('Experte'));
      await tester.pumpAndSettle();
      expect(find.text('Schwellenwerte & Messdaten'), findsOneWidget);
      expect(find.text('Persönliche Bestleistungen (PRs)'), findsOneWidget);

      // Speichern-Button nutzt im Light Mode Logo-Navy (#001F47), kein Volt
      final saveBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('v2_profile_save_button')),
      );
      final bgColor = saveBtn.style?.backgroundColor?.resolve({});
      expect(bgColor, AppColors.navy);

      // Ungültigen Ruhepuls eingeben -> Validierungsfehler
      await tester.enterText(
        find.byKey(const Key('v2_profile_resting_hr_field')),
        '10',
      );
      await tester.ensureVisible(
        find.byKey(const Key('v2_profile_save_button')),
      );
      await tester.tap(find.byKey(const Key('v2_profile_save_button')));
      await tester.pumpAndSettle();
      expect(savedPayload, isNull);
      expect(find.textContaining('25–120 bpm'), findsOneWidget);

      // Gültige Werte eingeben, Quelle 10-Sek.-Reihe wählen und speichern
      await tester.enterText(
        find.byKey(const Key('v2_profile_resting_hr_field')),
        '48',
      );
      await tester.enterText(
        find.byKey(const Key('v2_profile_max_hr_field')),
        '192',
      );
      await tester.ensureVisible(
        find.byKey(const Key('v2_profile_max_hr_source_10s')),
      );
      await tester.tap(find.byKey(const Key('v2_profile_max_hr_source_10s')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('v2_profile_lthr_field')),
        '172',
      );
      await tester.enterText(
        find.byKey(const Key('v2_profile_run_pace_field')),
        '4:10',
      );
      await tester.enterText(
        find.byKey(const Key('v2_profile_swim_pace_field')),
        '1:32',
      );
      await tester.enterText(
        find.byKey(const Key('v2_profile_ftp_field')),
        '295',
      );

      await tester.ensureVisible(
        find.byKey(const Key('v2_profile_save_button')),
      );
      await tester.tap(find.byKey(const Key('v2_profile_save_button')));
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      final thresholds = savedPayload!['thresholds'] as Map<String, dynamic>;
      expect(thresholds['restingHrBpm'], 48);
      expect(thresholds['maxHrBpm'], 192);
      expect(thresholds['maxHrSource'], 'MEASURED_10S');
      expect(thresholds['lthrBpm'], 172);
      expect(thresholds['runThresholdPaceSecPerKm'], 250);
      expect(thresholds['swimThresholdPaceSecPer100m'], 92);
      expect(thresholds['ftpWatts'], 295);
    });

    testWidgets('rendert EN im Dark Mode (Volt-Akzent) und unterstützt PR-Dialog',
        (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          lang: 'en',
          themeMode: ThemeMode.dark,
          child: const V2AdvancedProfileView(
            initialUserDocOverride: {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Profile & Settings'), findsOneWidget);
      expect(find.text('Heart Rate Baseline'), findsOneWidget);
      await tester.ensureVisible(find.text('Expert'));
      await tester.tap(find.text('Expert'));
      await tester.pumpAndSettle();
      expect(find.text('Personal Bests (PRs)'), findsOneWidget);
      expect(find.text('Half Marathon'), findsOneWidget);

      // Speichern-Button nutzt im Dark Mode Logo-Volt (#CDFB17)
      final saveBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('v2_profile_save_button')),
      );
      final bgColor = saveBtn.style?.backgroundColor?.resolve({});
      expect(bgColor, AppColors.volt);

      // PR-Zeile für 5km öffnen und Bestzeit eintragen
      await tester.ensureVisible(
        find.byKey(const Key('v2_profile_pr_row_5km')),
      );
      await tester.tap(find.byKey(const Key('v2_profile_pr_row_5km')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('v2_pr_dialog_time_field')),
        '19:30',
      );
      await tester.tap(find.byKey(const Key('v2_pr_dialog_save_button')));
      await tester.pumpAndSettle();

      expect(find.text('19:30'), findsOneWidget);
      expect(find.textContaining('Device'), findsOneWidget);
    });

    testWidgets('Coach-Ansicht (readOnly: true) blendet Speichern-Button aus',
        (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          lang: 'de',
          themeMode: ThemeMode.light,
          child: const V2AdvancedProfileView(
            targetAthleteId: 'ath_1',
            targetAthleteName: 'Anna Beispiel',
            readOnly: true,
            initialUserDocOverride: {
              'thresholds': {
                'restingHrBpm': 52,
                'maxHrBpm': 188,
                'ftpWatts': 240,
              },
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Anna Beispiel • Profil'), findsOneWidget);
      expect(find.byKey(const Key('v2_profile_save_button')), findsNothing);
      expect(find.text('52'), findsOneWidget);
      expect(find.text('240'), findsOneWidget);
    });
  });
}
