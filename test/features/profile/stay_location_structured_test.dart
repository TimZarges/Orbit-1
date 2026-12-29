/// Datei-Header: `test/features/profile/stay_location_structured_test.dart`
/// Zweck: Verifiziert strukturierte Aufenthaltsorte (`postalCode` + ISO-3166-1
/// alpha-2 `countryCode`) in `AwayLocationEntry` & `TrainingLocationInfo`
/// einschließlich abwärtskompatibler Lesbarkeit von Freitext-Alt-Daten.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/profile/models/athlete_training_context.dart';

void main() {
  group('Strukturierte Aufenthaltsorte (PLZ + ISO countryCode)', () {
    test('AwayLocationEntry Roundtrip mit postalCode & countryCode', () {
      const entry = AwayLocationEntry(
        id: 'away_mallorca',
        city: 'Alcúdia',
        postalCode: '07400',
        countryCode: 'ES',
        fromDateIso: '2026-03-10',
        toDateIso: '2026-03-20',
        note: 'Frühjahrs-Trainingslager',
      );

      final map = entry.toMap();
      expect(map['postalCode'], '07400');
      expect(map['countryCode'], 'ES');

      final restored = AwayLocationEntry.fromMap(map);
      expect(restored.postalCode, '07400');
      expect(restored.countryCode, 'ES');
      expect(restored.displayLabel(), '07400 Alcúdia (ES)');
    });

    test('Abwärtskompatibilität: Freitext-Alt-Daten ohne postalCode/countryCode crashen nicht', () {
      final legacy = AwayLocationEntry.fromMap(const {
        'id': 'legacy_1',
        'city': 'Mallorca Trainingslager',
        'fromDateIso': '2026-04-01',
        'toDateIso': '2026-04-08',
      });

      expect(legacy.city, 'Mallorca Trainingslager');
      expect(legacy.postalCode, '');
      expect(legacy.countryCode, 'DE');
      expect(legacy.displayLabel(), 'Mallorca Trainingslager');
    });

    test('TrainingLocationInfo normalisiert ISO countryCode und liest Alt-Daten sauber', () {
      final loc = TrainingLocationInfo.fromMap(const {
        'city': 'Köln',
        'postalCode': '50667',
        'countryCode': 'de',
      });
      expect(loc.countryCode, 'DE');
      expect(loc.displayLabel(), '50667 Köln (DE)');

      final legacyLoc = TrainingLocationInfo.fromMap(const {'city': 'München'});
      expect(legacyLoc.postalCode, '');
      expect(legacyLoc.countryCode, 'DE');
      expect(legacyLoc.displayLabel(), 'München');
    });
  });
}
