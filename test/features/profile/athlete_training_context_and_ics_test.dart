/// Datei-Header: `test/features/profile/athlete_training_context_and_ics_test.dart`
/// Zweck: Unit- und Widget-Tests für Athleten-Verfügbarkeiten, Trainingsmöglichkeiten,
/// Wohnort & alternativen Standort sowie Google-Kalender-Export & DSGVO-sparsamen `.ics`-Import.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/calendar/models/planned_workout.dart';
import 'package:orbit/features/calendar/services/calendar_ics_service.dart';
import 'package:orbit/features/profile/models/athlete_training_context.dart';
import 'package:orbit/features/profile/widgets/v2_training_context_card.dart';

void main() {
  group('AthleteTrainingContext (Verfügbarkeit, Möglichkeiten & Standort)', () {
    test('serialisiert und deserialisiert komplett inkl. Alternativ-Ort', () {
      final ctx = AthleteTrainingContext.defaults().copyWith(
        facilities: const [
          TrainingFacility.indoorTrainer,
          TrainingFacility.pool25m,
          TrainingFacility.runningTrack,
        ],
        equipmentNotes: 'Powermeter am Rennrad',
        homeLocation: const TrainingLocationInfo(
          city: 'München',
          lat: 48.1351,
          lng: 11.5820,
        ),
        alternativeLocation: const TrainingLocationInfo(
          city: 'Mallorca',
          fromDateIso: '2027-03-01',
          toDateIso: '2027-03-14',
        ),
        useAlternativeLocation: true,
      );

      final restored = AthleteTrainingContext.fromMap(ctx.toMap());
      expect(restored.facilities, ctx.facilities);
      expect(restored.equipmentNotes, 'Powermeter am Rennrad');
      expect(restored.homeLocation.city, 'München');
      expect(restored.useAlternativeLocation, isTrue);
      // Wenn nicht Zuhause: nur der Ortsname; Zuhause: "Zuhause, <Ort>"
      expect(restored.activeLocationLabel(isEn: false), 'Mallorca');
      expect(
        restored
            .copyWith(useAlternativeLocation: false)
            .activeLocationLabel(isEn: false),
        'Zuhause, München',
      );
      expect(restored.isAlternativeLocationOnDay(DateTime(2027, 3, 5)), isTrue);
      expect(restored.isAlternativeLocationOnDay(DateTime(2027, 3, 20)), isFalse);
      expect(restored.totalWeeklyAvailableMinutes, 720);
    });
  });

  group('CalendarIcsService (Google Kalender Export & lokaler .ics-Import)', () {
    final sampleWorkout = PlannedWorkout(
      id: 'pw_r14',
      athleteId: 'ath_1',
      createdBy: 'coach_1',
      localDate: '2027-01-12',
      sport: 'BIKE',
      title: 'R 14',
      templateCode: 'R 14',
      description: 'Kraftausdauer am Berg',
      plannedDurationSec: 4500,
      createdAt: DateTime(2027, 1, 1),
      updatedAt: DateTime(2027, 1, 1),
    );

    test('erzeugt gültige RFC-5545 .ics-Datei und Google-Kalender-URL', () {
      final ics = CalendarIcsService.buildIcsForWorkouts([sampleWorkout]);
      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('BEGIN:VEVENT'));
      expect(ics, contains('DTSTART;VALUE=DATE:20270112'));
      expect(ics, contains('DTEND;VALUE=DATE:20270113'));
      expect(ics, contains('ORBIT [R 14]'));
      expect(ics, contains('END:VCALENDAR'));

      final url = CalendarIcsService.buildGoogleCalendarUrl(sampleWorkout);
      expect(url.host, 'calendar.google.com');
      expect(url.path, '/calendar/render');
      expect(url.queryParameters['action'], 'TEMPLATE');
      expect(url.queryParameters['dates'], '20270112/20270113');
      expect(url.queryParameters['text'], contains('R 14'));
    });

    test('parst .ics-Belegtzeiten lokal ohne private Termin-Titel zu speichern', () {
      const icsInput = 'BEGIN:VCALENDAR\r\n'
          'VERSION:2.0\r\n'
          'BEGIN:VEVENT\r\n'
          'SUMMARY:Geheimes Arztgespräch Privat\r\n'
          'DTSTART:20270111T090000\r\n'
          'DTEND:20270111T170000\r\n'
          'END:VEVENT\r\n'
          'END:VCALENDAR\r\n';

      final parsed = CalendarIcsService.parseBusySlotsFromIcs(icsInput);
      expect(parsed.parsedEventsCount, 1);
      // 11.01.2027 ist ein Montag (weekday == 1)
      expect(parsed.busyWindowsByWeekday[1], contains('09:00–17:00'));
      // Privater Termin-Titel darf nirgends im Ergebnis auftauchen (DSGVO)
      expect(parsed.busyWindowsByWeekday.toString(), isNot(contains('Arzt')));
    });
  });

  testWidgets('V2TrainingContextCard rendert Felder & toggelt Trainingsmöglichkeiten',
      (tester) async {
    AthleteTrainingContext? latest;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: V2TrainingContextCard(
              initialContext: AthleteTrainingContext.defaults(),
              onChanged: (next) => latest = next,
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('v2_training_context_card')), findsOneWidget);
    expect(
      find.byKey(const Key('training_context_home_city_field')),
      findsOneWidget,
    );
    // Kalender-Import-Button ist für V2.0.0 hinter FeatureFlags.enableCalendarTransfer ausgeblendet
    expect(
      find.byKey(const Key('training_context_import_ics_button')),
      findsNothing,
    );

    await tester.ensureVisible(
      find.byKey(const Key('facility_chip_INDOOR_TRAINER')),
    );
    await tester.tap(find.byKey(const Key('facility_chip_INDOOR_TRAINER')));
    await tester.pumpAndSettle();

    expect(latest, isNotNull);
    expect(latest!.facilities, contains(TrainingFacility.indoorTrainer));
  });
}
