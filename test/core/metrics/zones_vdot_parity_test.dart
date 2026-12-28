/// Datei-Header: `test/core/metrics/zones_vdot_parity_test.dart`
/// Zweck: Paritäts-Tests (Phase 03 Block 3.1) zwischen Client-Dart und Server-TypeScript
/// anhand der gemeinsamen Testvektor-Datei `testvectors/zones_vdot.json` (kanonische
/// HF-Zonentabelle, lückenlose Daniels-VDOT-Bänder, 1-km-Ausschluss).
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/metrics/training_zones_model.dart';
import 'package:orbit/features/diagnostics/domain/zone_calculator.dart';
import 'package:orbit/features/diagnostics/models/training_zones_config.dart';
import 'package:orbit/features/profile/models/advanced_profile_data.dart';

void main() {
  group('Block 3.1 — Kanonische HF-Zonen & VDOT-Parität (testvectors/zones_vdot.json)', () {
    late Map<String, dynamic> tv;

    setUpAll(() {
      final file = File('testvectors/zones_vdot.json');
      tv = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    });

    test('LTHR- und %HFmax-Zonen in OrbitZoneCalculator & training_zones_model entsprechen exakt den Server-Testvektoren', () {
      final lthrCase = tv['hrLthrCase'] as Map<String, dynamic>;
      final lthrRes = OrbitZoneCalculator.calculateHeartRateZones(
        lthrBpm: lthrCase['lthrBpm'] as int,
        profileMaxHrBpm: lthrCase['profileMaxHrBpm'] as int,
      );
      final expectedLthr = lthrCase['expectedZones'] as List<dynamic>;
      expect(lthrRes.zones.length, expectedLthr.length);
      for (int i = 0; i < expectedLthr.length; i++) {
        final exp = expectedLthr[i] as Map<String, dynamic>;
        expect(lthrRes.zones[i].minValue, exp['minValue']);
        expect(lthrRes.zones[i].maxValue, exp['maxValue']);
        expect(lthrRes.zones[i].minPercent, exp['minPercent']);
        expect(lthrRes.zones[i].maxPercent, exp['maxPercent']);
      }

      // Auch `training_zones_model.dart` nutzt jetzt exakt die kanonischen LTHR-Grenzen
      expect(heartRateZones[0].maxPercent, 0.85);
      expect(heartRateZones[1].maxPercent, 0.90);
      expect(heartRateZones[2].maxPercent, 0.95);
      expect(heartRateZones[3].maxPercent, 1.00);

      final maxCase = tv['hrMaxFallbackCase'] as Map<String, dynamic>;
      final maxRes = OrbitZoneCalculator.calculateHeartRateZones(
        profileMaxHrBpm: maxCase['profileMaxHrBpm'] as int,
      );
      final expectedMax = maxCase['expectedZones'] as List<dynamic>;
      for (int i = 0; i < expectedMax.length; i++) {
        final exp = expectedMax[i] as Map<String, dynamic>;
        expect(maxRes.zones[i].minValue, exp['minValue']);
        expect(maxRes.zones[i].maxValue, exp['maxValue']);
      }
    });

    test('VDOT-Tempobänder sind nahtlos ohne 88–95 % / 100–105 %-Lücken und schließen 1km aus', () {
      final vdotCase = tv['vdot10k40minCase'] as Map<String, dynamic>;
      final res = OrbitZoneCalculator.calculateRunPaceZones(
        personalBests: {
          PrDistance.d10km: PersonalBestEntry(
            distance: PrDistance.d10km,
            timeSec: vdotCase['timeSec'] as int,
            achievedAt: DateTime.parse(vdotCase['achievedAt'] as String),
          ),
        },
        referenceDate: DateTime.parse(vdotCase['referenceDateIso'] as String),
      );

      expect(res.vdot, vdotCase['expectedVdot']);
      final expectedPcts = vdotCase['expectedPercents'] as List<dynamic>;
      for (int i = 0; i < expectedPcts.length; i++) {
        final exp = expectedPcts[i] as Map<String, dynamic>;
        expect(res.zones[i].code, exp['code']);
        expect(res.zones[i].minPercent, exp['minPercent']);
        expect(res.zones[i].maxPercent, exp['maxPercent']);
        if (i > 0) {
          expect(res.zones[i].minPercent, res.zones[i - 1].maxPercent);
          expect(res.zones[i].maxValue, res.zones[i - 1].minValue);
        }
      }

      // 1km-Sonderfall allein darf keinen überschätzten VDOT erzeugen
      final only1k = OrbitZoneCalculator.calculateRunPaceZones(
        personalBests: {
          PrDistance.d1km: PersonalBestEntry(
            distance: PrDistance.d1km,
            timeSec: 180,
            achievedAt: DateTime.parse('2026-10-01'),
          ),
        },
        referenceDate: DateTime.parse('2026-11-27T12:00:00Z'),
      );
      expect(only1k.source, RunPaceZoneSource.unavailable);
      expect(only1k.zones, isEmpty);
    });
  });
}
