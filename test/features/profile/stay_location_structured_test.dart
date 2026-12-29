/// Datei-Header: `test/features/profile/stay_location_structured_test.dart`
/// Zweck: Verifiziert strukturierte Aufenthaltsorte (`postalCode` + ISO-3166-1
/// alpha-2 `countryCode`) in `AwayLocationEntry` & `TrainingLocationInfo`
/// einschließlich abwärtskompatibler Lesbarkeit von Freitext-Alt-Daten.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/profile/models/athlete_training_context.dart';
import 'package:orbit/features/profile/widgets/v2_training_context_card.dart';

void main() {
  group('Strukturierte Aufenthaltsorte (PLZ + ISO countryCode + Anlass)', () {
    test(
        'AwayLocationEntry Roundtrip mit postalCode, countryCode & freiwilligem Anlass',
        () {
      const entry = AwayLocationEntry(
        id: 'away_mallorca',
        city: 'Alcúdia',
        postalCode: '07400',
        countryCode: 'ES',
        contextTag: StayLocationContext.trainingCamp,
        fromDateIso: '2026-03-10',
        toDateIso: '2026-03-20',
        note: 'Frühjahrs-Trainingslager',
      );

      final map = entry.toMap();
      expect(map['postalCode'], '07400');
      expect(map['countryCode'], 'ES');
      expect(map['contextTag'], 'TRAINING_CAMP');

      final restored = AwayLocationEntry.fromMap(map);
      expect(restored.postalCode, '07400');
      expect(restored.countryCode, 'ES');
      expect(restored.contextTag, StayLocationContext.trainingCamp);
      expect(restored.contextDisplayLabel(isEn: false), 'Trainingslager');
      expect(restored.contextDisplayLabel(isEn: true), 'Training camp');
      expect(restored.displayLabel(), '07400 Alcúdia (ES)');

      const customEntry = AwayLocationEntry(
        id: 'away_other',
        city: 'Wien',
        postalCode: '1010',
        countryCode: 'AT',
        contextTag: StayLocationContext.other,
        contextCustomText: 'Familienbesuch',
        fromDateIso: '2026-05-01',
        toDateIso: '2026-05-04',
      );
      final restoredCustom = AwayLocationEntry.fromMap(customEntry.toMap());
      expect(restoredCustom.contextDisplayLabel(isEn: false), 'Familienbesuch');
    });

    test(
        'Abwärtskompatibilität: Freitext-Alt-Daten ohne postalCode/countryCode/contextTag crashen nicht',
        () {
      final legacy = AwayLocationEntry.fromMap(const {
        'id': 'legacy_1',
        'city': 'Mallorca Trainingslager',
        'fromDateIso': '2026-04-01',
        'toDateIso': '2026-04-08',
      });

      expect(legacy.city, 'Mallorca Trainingslager');
      expect(legacy.postalCode, '');
      expect(legacy.countryCode, 'DE');
      expect(legacy.contextTag, isNull);
      expect(legacy.contextDisplayLabel(isEn: false), isNull);
      expect(legacy.displayLabel(), 'Mallorca Trainingslager');
    });

    test(
        'TrainingLocationInfo normalisiert ISO countryCode und liest Alt-Daten sauber',
        () {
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

    testWidgets(
      'V2TrainingContextCard zeigt Wohnort PLZ/Land und Aufenthaltsort-Anlass im UI',
      (tester) async {
        AthleteTrainingContext latest = const AthleteTrainingContext(
          weeklyAvailability: {},
          homeLocation: TrainingLocationInfo(
            city: 'Köln',
            postalCode: '50667',
            countryCode: 'DE',
          ),
          awayLocations: [
            AwayLocationEntry(
              id: 'away_1',
              city: 'Alcúdia',
              postalCode: '07400',
              countryCode: 'ES',
              contextTag: StayLocationContext.trainingCamp,
              fromDateIso: '2026-03-10',
              toDateIso: '2026-03-20',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: V2TrainingContextCard(
                  initialContext: latest,
                  onChanged: (next) => latest = next,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('training_context_home_postal_code_field')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('training_context_home_country_dropdown')),
          findsOneWidget,
        );
        expect(find.text('07400 Alcúdia (ES)'), findsOneWidget);
        expect(find.text('Trainingslager'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('training_context_home_postal_code_field')),
          '80331',
        );
        await tester.pump();
        expect(latest.homeLocation.postalCode, '80331');
      },
    );
  });
}
