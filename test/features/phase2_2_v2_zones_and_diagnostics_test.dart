/// Datei-Header: `test/features/phase2_2_v2_zones_and_diagnostics_test.dart`
/// Zweck: Automatisierte Unit- und Widget-Tests für ORBIT V2.0.0 Phase 2.2
/// (Leistungsdiagnostik & Zonen berechnen/einstellen):
/// - Herzfrequenzzonen (LTHR vs. %HFmax-Fallback + 10s-Max-Plausibilität)
/// - Lauf-Tempozonen (Daniels-VDOT inkl. >18-Monate-Warnung & Schwellentempo)
/// - Rad-Leistungszonen (Coggan Z1–Z7) & 3-Zonen-Modell (LIT / MIT / HIT)
/// - UI-Tests (DE/EN, Light/Dark, manuelle Zonen-Anpassung & Coach-Bearbeitung).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/diagnostics/domain/zone_calculator.dart';
import 'package:orbit/features/diagnostics/models/training_zones_config.dart';
import 'package:orbit/features/diagnostics/screens/v2_zones_diagnostics_screen.dart';
import 'package:orbit/features/profile/models/advanced_profile_data.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Hilfs-Controller für deterministische Sprache und Theme in Widget-Tests.
class _FixedSettingsController extends SettingsController {
  final AppSettings _fixed;

  _FixedSettingsController(this._fixed);

  @override
  AppSettings build() => _fixed;
}

/// Baut eine isolierte Test-App im gewünschten Theme (Light/Dark) und Sprachmodus.
Widget _buildApp({
  required Widget child,
  required String lang,
  required ThemeMode themeMode,
}) {
  return ProviderScope(
    overrides: [
      settingsControllerProvider.overrideWith(
        () => _FixedSettingsController(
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
  group('OrbitZoneCalculator Unit-Tests (Phase 2.2)', () {
    test('HF-Zonen Anker 1 (LTHR bevorzugt) berechnet exakt Z1–Z5', () {
      final res = OrbitZoneCalculator.calculateHeartRateZones(
        lthrBpm: 170,
        profileMaxHrBpm: 192,
        measured10sMaxHrBpm: 188,
      );

      expect(res.anchorSource, HrZoneAnchorSource.measuredThreshold);
      expect(res.anchorValueBpm, 170);
      expect(res.zones, hasLength(5));
      // Z1 < 85% (145) -> 0..144; Z2 85-89% -> 145..152; Z3 90-94% -> 153..161;
      // Z4 95-99% -> 162..169; Z5 >= 100% -> 170..192
      expect(res.zones[0].maxValue, 144);
      expect(res.zones[1].minValue, 145);
      expect(res.zones[1].maxValue, 152);
      expect(res.zones[2].minValue, 153);
      expect(res.zones[2].maxValue, 161);
      expect(res.zones[3].minValue, 162);
      expect(res.zones[3].maxValue, 169);
      expect(res.zones[4].minValue, 170);
      expect(res.zones[4].maxValue, 192);
    });

    test('HF-Zonen Anker 2 (%HFmax Fallback ohne LTHR, kein 220-Alter)', () {
      final fromProfile = OrbitZoneCalculator.calculateHeartRateZones(
        profileMaxHrBpm: 190,
      );
      expect(fromProfile.anchorSource, HrZoneAnchorSource.derivedMaxHrProfile);
      expect(fromProfile.zones, hasLength(5));
      expect(fromProfile.zones[0].minValue, 95); // 50%
      expect(fromProfile.zones[4].minValue, 171); // 90%

      final from10s = OrbitZoneCalculator.calculateHeartRateZones(
        measured10sMaxHrBpm: 186,
        maxHrSource: MaxHrSource.measured10s,
      );
      expect(
        from10s.anchorSource,
        HrZoneAnchorSource.derivedMaxHr10sLowerBound,
      );
      expect(from10s.anchorValueBpm, 186);

      // Ohne LTHR und ohne HFmax -> ehrlich UNAVAILABLE (kein blindes 220 - Alter)
      final empty = OrbitZoneCalculator.calculateHeartRateZones();
      expect(empty.anchorSource, HrZoneAnchorSource.unavailable);
      expect(empty.zones, isEmpty);
    });

    test('Plausibilitätsabgleich Profil-HFmax vs. 10s-Maximum weist Differenz aus',
        () {
      final higher = OrbitZoneCalculator.evaluateMaxHrPlausibility(
        profileMaxHrBpm: 185,
        measured10sMaxHrBpm: 191,
      );
      expect(higher.status, MaxHrPlausibilityStatus.measuredHigherThanProfile);
      expect(higher.diffBpm, 6);
      expect(higher.diffPercent, 3.2);

      final below = OrbitZoneCalculator.evaluateMaxHrPlausibility(
        profileMaxHrBpm: 200,
        measured10sMaxHrBpm: 185,
      );
      expect(below.status, MaxHrPlausibilityStatus.significantlyBelowProfile);
      expect(below.diffBpm, -15);
      expect(below.diffPercent, -7.5);

      final ok = OrbitZoneCalculator.evaluateMaxHrPlausibility(
        profileMaxHrBpm: 192,
        measured10sMaxHrBpm: 188,
      );
      expect(ok.status, MaxHrPlausibilityStatus.plausible);
      expect(ok.diffBpm, -4);
    });

    test('Lauf-Tempozonen (VDOT) prüfen 18-Monate-Aktualität und Schwellentempo',
        () {
      final refDate = DateTime(2026, 11, 27);

      // Aktuelle 10km-PR (<= 18 Monate)
      final fresh = OrbitZoneCalculator.calculateRunPaceZones(
        personalBests: {
          PrDistance.d10km: PersonalBestEntry(
            distance: PrDistance.d10km,
            timeSec: 2400, // 40:00
            achievedAt: DateTime(2026, 8, 1),
          ),
        },
        referenceDate: refDate,
      );
      expect(fresh.source, RunPaceZoneSource.vdotCurrent);
      expect(fresh.isBestOutdated, isFalse);
      expect(fresh.vdot, greaterThan(50.0));
      expect(fresh.zones, hasLength(5));
      // Schwelle (T) langsamer als Intervall (I), Locker (E) langsamer als Schwelle (T)
      expect(fresh.zones[0].minValue, greaterThan(fresh.zones[2].minValue));
      expect(fresh.zones[2].minValue, greaterThan(fresh.zones[3].minValue));

      // Veraltete PR (> 18 Monate) ohne Schwellentempo -> Warnung!
      final outdated = OrbitZoneCalculator.calculateRunPaceZones(
        personalBests: {
          PrDistance.d10km: PersonalBestEntry(
            distance: PrDistance.d10km,
            timeSec: 2400,
            achievedAt: DateTime(2024, 1, 1),
          ),
        },
        referenceDate: refDate,
      );
      expect(outdated.source, RunPaceZoneSource.vdotOutdatedWarning);
      expect(outdated.isBestOutdated, isTrue);
      expect(outdated.bestAgeDays, greaterThan(548));

      // Fallback auf Schwellentempo, wenn PR > 18 Monate aber Schwellentempo vorhanden
      final thresholdFallback = OrbitZoneCalculator.calculateRunPaceZones(
        personalBests: {
          PrDistance.halfMarathon: PersonalBestEntry(
            distance: PrDistance.halfMarathon,
            timeSec: 5400,
            achievedAt: DateTime(2023, 5, 1),
          ),
        },
        thresholdPaceSecPerKm: 250,
        referenceDate: refDate,
      );
      expect(thresholdFallback.source, RunPaceZoneSource.thresholdPace);
      expect(thresholdFallback.isBestOutdated, isTrue);
      expect(thresholdFallback.zones, hasLength(5));
    });

    test('Rad-FTP Z1–Z7 (Coggan) und 3-Zonen-Modell (LIT / MIT / HIT)', () {
      final hr = OrbitZoneCalculator.calculateHeartRateZones(
        lthrBpm: 170,
        profileMaxHrBpm: 192,
      );
      final run = OrbitZoneCalculator.calculateRunPaceZones(
        personalBests: const {},
        thresholdPaceSecPerKm: 250,
      );
      final pwr = OrbitZoneCalculator.calculatePowerZonesCoggan(
        ftpWatts: 300,
        ftpMeasuredAt: DateTime(2026, 10, 20),
      );

      expect(pwr.available, isTrue);
      expect(pwr.zones, hasLength(7));
      expect(pwr.zones[0].maxValue, 165); // 55% von 300 W
      expect(pwr.zones[1].maxValue, 225); // 75% von 300 W
      expect(pwr.zones[3].maxValue, 315); // 105% von 300 W
      expect(pwr.zones[6].maxValue, isNull); // Z7 offen

      final threeZone = OrbitZoneCalculator.deriveThreeZoneModel(
        hrZones: hr.zones,
        runPaceZones: run.zones,
        powerZones: pwr.zones,
      );
      expect(threeZone.map((e) => e.code).toList(), ['LIT', 'MIT', 'HIT']);
      expect(threeZone[0].powerRangeW?.max, 225); // LIT <= Z2 (75% FTP)
      expect(threeZone[1].powerRangeW?.min, 226); // MIT Z3-Z4
      expect(threeZone[2].powerRangeW?.min, 316); // HIT Z5-Z7
      expect(threeZone[2].hrRangeBpm?.min, 170); // HIT >= LTHR
    });
  });

  group('V2ZonesDiagnosticsScreen Widget-Tests (DE/EN, Light/Dark, Coach)', () {
    testWidgets(
      'DE Light Mode: zeigt LTHR-Badge, Plausibilität, erlaubt manuelle Anpassung & Speichern',
      (tester) async {
        Map<String, dynamic>? savedPayload;

        await tester.pumpWidget(
          _buildApp(
            lang: 'de',
            themeMode: ThemeMode.light,
            child: V2ZonesDiagnosticsScreen(
              athleteId: 'ath_1',
              actorRoleOverride: 'TRAINER',
              athleteName: 'Lukas Testathlet',
              referenceDateOverride: DateTime(2026, 11, 27),
              initialUserDocOverride: const {
                'thresholds': {
                  'lthrBpm': 172,
                  'lthrMeasuredAt': '2026-10-18',
                  'maxHrBpm': 192,
                  'measured10sMaxHrBpm': 188,
                  'ftpWatts': 290,
                  'ftpMeasuredAt': '2026-10-20',
                },
                'personalBests': {
                  '10km': {
                    'timeSec': 2415,
                    'achievedAt': '2026-08-22',
                    'source': 'DEVICE',
                  },
                },
              },
              onSaveOverride: (payload) async {
                savedPayload = payload;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Coach-Titel & Light Mode Logo-Navy (#001F47) prüfen
        expect(
          find.text('Lukas Testathlet • Leistungsdiagnostik & Zonen'),
          findsOneWidget,
        );
        expect(find.text('Gemessen (Schwelle)'), findsOneWidget);
        expect(find.byKey(const Key('v2_hr_plausibility_card')), findsOneWidget);

        final saveBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('v2_zones_save_button')),
        );
        expect(saveBtn.style?.backgroundColor?.resolve({}), AppColors.navy);

        // Zone Z2 manuell anpassen -> Hinweis „Manuell angepasst“ erscheint
        await tester.tap(find.byKey(const Key('v2_edit_zone_bpm_Z2')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('v2_manual_zone_min_field')),
          '148',
        );
        await tester.tap(find.byKey(const Key('v2_manual_zone_apply_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('v2_zones_manual_badge')), findsOneWidget);
        expect(find.textContaining('Manuell angepasst'), findsOneWidget);

        // Speichern -> Payload trägt manuelle Anpassung + Coach-Rolle
        await tester.tap(find.byKey(const Key('v2_zones_save_button')));
        await tester.pumpAndSettle();

        expect(savedPayload, isNotNull);
        expect(savedPayload!['isManuallyAdjusted'], isTrue);
        expect(savedPayload!['updatedByRole'], 'TRAINER');
        expect(savedPayload!['manuallyAdjustedAt'], '2026-11-27');
      },
    );

    testWidgets(
      'EN Dark Mode: zeigt %HFmax-Fallback, VDOT-Warnung (>18 Mon.), FTP & LIT/MIT/HIT',
      (tester) async {
        await tester.pumpWidget(
          _buildApp(
            lang: 'en',
            themeMode: ThemeMode.dark,
            child: V2ZonesDiagnosticsScreen(
              athleteId: 'ath_2',
              referenceDateOverride: DateTime(2026, 11, 27),
              initialUserDocOverride: const {
                'thresholds': {
                  'maxHrBpm': 190,
                  'ftpWatts': 280,
                },
                'personalBests': {
                  '5km': {
                    'timeSec': 1200,
                    'achievedAt': '2024-01-10',
                    'source': 'DEVICE',
                  },
                },
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dark Mode Akzent = Volt (#CDFB17)
        final saveBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('v2_zones_save_button')),
        );
        expect(saveBtn.style?.backgroundColor?.resolve({}), AppColors.volt);
        expect(find.text('Derived (% HRmax)'), findsOneWidget);

        // Tab 2: Run Pace -> Warnung bei Bestleistung > 18 Monate
        await tester.tap(find.byKey(const Key('v2_zones_tab_run')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('v2_run_vdot_outdated_warning')),
          findsOneWidget,
        );

        // Tab 3: Power (FTP Z1–Z7)
        await tester.tap(find.byKey(const Key('v2_zones_tab_power')));
        await tester.pumpAndSettle();
        expect(find.text('FTP 280 W'), findsOneWidget);
        expect(find.byKey(const Key('v2_power_zone_Z4')), findsOneWidget);

        // Tab 4: LIT / MIT / HIT
        await tester.tap(find.byKey(const Key('v2_zones_tab_3zone')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('v2_3zone_LIT')), findsOneWidget);
        expect(find.byKey(const Key('v2_3zone_MIT')), findsOneWidget);
        expect(find.byKey(const Key('v2_3zone_HIT')), findsOneWidget);
      },
    );
  });
}
