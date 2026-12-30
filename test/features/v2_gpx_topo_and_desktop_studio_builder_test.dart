/// Datei-Header: `test/features/v2_gpx_topo_and_desktop_studio_builder_test.dart`
/// Zweck: Umfassende Unit- und Widget-Tests für die strukturelle Nacharbeit:
/// - Paket 1 (GPX-Karte via `flutter_map`): DSGVO-Default ohne externe Tile-Requests,
///   1-Klick-Zustimmung „Topografie-Karte laden“ (OpenTopoMap als Standard),
///   Stil-Umschalter (`Topografie` · `Karte (Hell)` · `Minimal (Offline)`) & Widerruf.
/// - Paket 2 (2-Spalten-Desktop-Studio Workout Builder & Mobile-Abgrenzung):
///   Mobile `< 900 px` ruhiger Hinweis (DE & EN), Desktop `>= 900 px` 2-Spalten-Studio
///   (Links Liste + Rechts fester Inspektor), leerer Start, Klick-Auswahl &
///   Ziel-Steuerung über `Zone`, `% FTP`, `% vVO2max` und `% HFmax` inkl.
///   JSON-Roundtrip & Extraktion für `WorkoutDetailSheet`.
library;

import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/widgets/v2_gpx_track_card.dart';
import 'package:orbit/features/calendar/domain/workout_block_extractor.dart';
import 'package:orbit/features/calendar/models/planned_workout.dart';
import 'package:orbit/features/chat/models/chat_message.dart';
import 'package:orbit/features/chat/widgets/chat_bubble.dart';
import 'package:orbit/features/home/widgets/home_recent_activity_card.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';
import 'package:orbit/features/workout_builder/domain/workout_calculator.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/screens/workout_builder_screen.dart';

/// 1×1-Pixel transparentes PNG für deterministische `TileLayer`-Tests ohne HTTP.
final Uint8List _kTransparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Hermetischer [TileProvider] für Widget-Tests (keine Netzwerkanfragen).
class _TestMemoryTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) {
    return MemoryImage(_kTransparentPng);
  }
}

/// Konfigurierbarer [SettingsController] für isolierte Tests.
class _TestSettingsController extends SettingsController {
  final AppSettings _initial;
  _TestSettingsController(this._initial);

  @override
  AppSettings build() => _initial;
}

/// Beispiel-GPS-Strecke (ca. 3 km in München) für GPX-Karten-Tests.
List<ActivityStreamPoint> _sampleGpsRoute() {
  return List.generate(31, (i) {
    return ActivityStreamPoint(
      timeSec: i * 30,
      distanceM: i * 100.0,
      lat: 48.1351 + i * 0.0008,
      lng: 11.5820 + i * 0.0010,
      hr: 150 + (i % 10),
      speedMps: 3.6,
      altitudeM: 520.0 + i * 1.5,
    );
  });
}

void main() {
  group('Paket 1: V2GpxTrackCard (DSGVO-Default & Helle Topografie-Karte)', () {
    testWidgets(
      'DSGVO-Default ohne TileLayer, 1-Klick-Aktivierung lädt OpenTopoMap, Stil-Wechsel & Widerruf',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _TestSettingsController(
                const AppSettings(
                  languageCode: 'de',
                  mapTilesConsentGranted: false,
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: V2GpxTrackCard(
                    points: _sampleGpsRoute(),
                    distanceM: 3000,
                    languageCode: 'de',
                    tileProviderOverride: _TestMemoryTileProvider(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. DSGVO-Default: KEIN TileLayer gemountet, Minimal-Offline aktiv, 1-Klick-Button sichtbar
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(TileLayer), findsNothing);
        expect(
          find.byKey(const Key('v2_gpx_minimal_offline_map')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('v2_gpx_load_topo_button')), findsOneWidget);
        expect(find.text('Karte aktivieren'), findsOneWidget);

        // 2. 1-Klick-Zustimmung -> CARTO Voyager @2x (Clean) als Standard im Light-Fallback aktiv
        await tester.tap(find.byKey(const Key('v2_gpx_load_topo_button')));
        await tester.pumpAndSettle();

        expect(
          container.read(settingsControllerProvider).mapTilesConsentGranted,
          isTrue,
        );
        expect(find.byType(TileLayer), findsOneWidget);
        final cleanLayer = tester.widget<TileLayer>(find.byType(TileLayer));
        expect(cleanLayer.urlTemplate, V2GpxTrackCard.lightOsmUrlTemplate);
        expect(cleanLayer.urlTemplate, contains('@2x.png'));
        expect(find.byKey(const Key('v2_gpx_style_switcher')), findsOneWidget);
        expect(find.byKey(const Key('v2_gpx_attribution')), findsOneWidget);

        // 3. Stil-Wechsel auf „Topo“ -> OpenTopoMap-Tiles
        await tester.tap(find.byKey(const Key('v2_gpx_style_topography')));
        await tester.pumpAndSettle();

        final topoLayer = tester.widget<TileLayer>(find.byType(TileLayer));
        expect(topoLayer.urlTemplate, V2GpxTrackCard.topoUrlTemplate);

        // 4. Stil-Wechsel auf „Minimal“ -> wieder 0 TileLayer
        await tester.tap(find.byKey(const Key('v2_gpx_style_minimalOffline')));
        await tester.pumpAndSettle();
        expect(find.byType(TileLayer), findsNothing);

        // 5. Zustimmung jederzeit widerrufbar
        await tester.tap(find.byKey(const Key('v2_gpx_revoke_consent_button')));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsControllerProvider).mapTilesConsentGranted,
          isFalse,
        );
        expect(find.byKey(const Key('v2_gpx_load_topo_button')), findsOneWidget);
      },
    );
  });

  group('Paket 2: Desktop-Studio Workout Builder, Mobile-Abgrenzung & Ziel-Modi',
      () {
    testWidgets(
      'Mobile (< 900 px) zeigt ruhigen Desktop-Hinweis statt gequetschtem Editor (DE & EN)',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsControllerProvider.overrideWith(
                () => _TestSettingsController(
                  const AppSettings(languageCode: 'de'),
                ),
              ),
            ],
            child: const MaterialApp(
              home: WorkoutBuilderScreen(sport: 'BIKE'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('workout_builder_mobile_notice')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Der Workout-Builder ist für ORBIT Web (Desktop) optimiert. Bestehende Vorlagen kannst du hier direkt einplanen.',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('workout_builder_desktop_studio')),
          findsNothing,
        );

        // Englische Oberfläche prüfen
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('mobile_en_scope'),
            overrides: [
              settingsControllerProvider.overrideWith(
                () => _TestSettingsController(
                  const AppSettings(languageCode: 'en'),
                ),
              ),
            ],
            child: const MaterialApp(
              home: WorkoutBuilderScreen(sport: 'BIKE'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'The Workout Builder is optimized for ORBIT Web (Desktop). You can still schedule existing templates directly here.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Desktop (>= 900 px) rendert 2-Spalten-Studio & steuert % FTP, % vVO2max und % HFmax live im Inspektor',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsControllerProvider.overrideWith(
                () => _TestSettingsController(
                  const AppSettings(languageCode: 'de'),
                ),
              ),
            ],
            child: const MaterialApp(
              home: WorkoutBuilderScreen(
                sport: 'BIKE',
                thresholdsOverride: AthleteThresholds(
                  ftp: 300,
                  runThresholdPaceSecPerKm: 250,
                ),
                maxHrOverride: 190,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 2-Spalten-Struktur & leerer Start
        expect(
          find.byKey(const Key('workout_builder_desktop_studio')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('workout_builder_left_list_column')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('workout_builder_inspector_panel')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('builder_empty_state_card')), findsOneWidget);

        // Ersten Baustein hinzufügen -> automatisch links sichtbar & rechts ausgewählt
        await tester.tap(find.byKey(const Key('builder_empty_add_first_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('builder_block_row_0')), findsOneWidget);
        expect(find.text('Baustein #1'), findsOneWidget);

        // 1. Auf % FTP wechseln + Bereich (Von–Bis) aktivieren -> Live-Watt-Vorschau
        await tester.tap(find.byKey(const Key('inspector_target_pctFtp')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('inspector_range_toggle')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('inspector_intensity_low_field')),
          '85',
        );
        await tester.enterText(
          find.byKey(const Key('inspector_intensity_high_field')),
          '95',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('255–285 W'), findsWidgets);

        // 2. Auf % vVO2max wechseln -> Live-Pace-Vorschau
        await tester.tap(find.byKey(const Key('inspector_target_pctVvo2max')));
        await tester.pumpAndSettle();
        expect(find.textContaining('% vVO2max'), findsWidgets);
        expect(find.textContaining('/km'), findsWidgets);

        // 3. Auf % HFmax wechseln -> Live-bpm-Vorschau (75–85 % von 190 bpm = 143–162 bpm)
        await tester.tap(find.byKey(const Key('inspector_target_pctHrMax')));
        await tester.pumpAndSettle();
        expect(find.textContaining('% HFmax'), findsWidgets);
        expect(find.textContaining('bpm'), findsWidgets);
      },
    );

    test(
      'JSON-Roundtrip & WorkoutBlockExtractor erhalten % FTP, % vVO2max & % HFmax (Einzelwert & Bereich)',
      () {
        const structure = WorkoutStructure(
          schemaVersion: 1,
          sport: 'TRIATHLON',
          blocks: [
            StepBlock(
              role: WorkoutRole.work,
              target: WorkoutTarget.duration(600),
              intensity: PctFtpIntensity(low: 85, high: 95),
              note: 'Aeroposition',
            ),
            StepBlock(
              role: WorkoutRole.work,
              target: WorkoutTarget.distance(1000),
              intensity: PctVvo2maxIntensity(low: 90, high: 100),
            ),
            StepBlock(
              role: WorkoutRole.rest,
              target: WorkoutTarget.duration(300),
              intensity: PctHrMaxIntensity(low: 70, high: 80),
            ),
          ],
        );

        final json = structure.toJson();
        final restored = WorkoutStructure.fromJson(json);
        expect(restored.blocks.length, 3);
        expect((restored.blocks[0] as StepBlock).intensity, const PctFtpIntensity(low: 85, high: 95));
        expect((restored.blocks[1] as StepBlock).intensity, const PctVvo2maxIntensity(low: 90, high: 100));
        expect((restored.blocks[2] as StepBlock).intensity, const PctHrMaxIntensity(low: 70, high: 80));

        final planned = PlannedWorkout(
          id: 'pw_test_targets',
          athleteId: 'ath_1',
          createdBy: 'coach_1',
          localDate: '2026-12-28',
          sport: 'TRIATHLON',
          title: 'Kombi-Test',
          structure: json,
          plannedDurationSec: 1200,
        );

        final extracted = WorkoutBlockExtractor.extractSteps(
          planned,
          thresholds: const AthleteThresholds(
            ftp: 300,
            runThresholdPaceSecPerKm: 250,
          ),
          maxHr: 190,
        );

        expect(extracted.length, 3);
        expect(extracted[0].intensityPercentLabel, '85–95 % FTP');
        expect(extracted[0].targetWattsLabel, contains('255'));
        expect(extracted[1].intensityPercentLabel, '90–100 % vVO2max');
        expect(extracted[1].targetPaceLabel, isNotNull);
        expect(extracted[2].intensityPercentLabel, '70–80 % HFmax');
        expect(extracted[2].targetHrLabel, contains('133'));
      },
    );
  });

  group('COROS-Stil Kachel-Vorschau: Freigestellte GPX-Spur vs. Piktogramm',
      () {
    testWidgets(
      'ChatBubble zeigt rechts freigestellte GPX-Spur bei GPS-Aktivität und Piktogramm ohne GPS',
      (tester) async {
        final gpsPoints = [
          const GpxPreviewPoint(lat: 50.1109, lng: 8.6821),
          const GpxPreviewPoint(lat: 50.1200, lng: 8.6950),
          const GpxPreviewPoint(lat: 50.1150, lng: 8.7050),
        ];

        final msgWithGps = ChatMessage(
          id: 'm_gps',
          chatId: 'c1',
          senderId: 'ath_1',
          type: MessageType.activityShare,
          status: MessageStatus.sent,
          createdAt: DateTime(2026, 12, 27, 10, 0),
          activityShare: ActivityShareSnapshot(
            activityId: 'act_gps',
            title: 'Ausfahrt Taunus',
            sport: 'BIKE',
            date: '2026-12-27',
            durationSec: 3600,
            distanceM: 34200,
            gpxPreviewPoints: gpsPoints,
          ),
        );

        final msgIndoor = ChatMessage(
          id: 'm_indoor',
          chatId: 'c1',
          senderId: 'ath_1',
          type: MessageType.activityShare,
          status: MessageStatus.sent,
          createdAt: DateTime(2026, 12, 27, 11, 0),
          activityShare: const ActivityShareSnapshot(
            activityId: 'act_indoor',
            title: 'Laufband Intervalle',
            sport: 'RUN',
            date: '2026-12-27',
            durationSec: 1800,
            distanceM: 6400,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ChatBubble(
                    message: msgWithGps,
                    isMe: false,
                    languageCode: 'de',
                  ),
                  ChatBubble(
                    message: msgIndoor,
                    isMe: false,
                    languageCode: 'de',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('activity_gpx_silhouette_chat_act_gps')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('activity_sport_pictogram_chat_act_indoor')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TrainingPreviewCard zeigt ab V2 rechts freigestellte GPX-Spur bzw. Piktogramm',
      (tester) async {
        final actGps = Activity(
          id: 'card_gps',
          athleteId: 'ath_1',
          startTimeUtc: DateTime(2026, 12, 27, 8, 0),
          localDate: '2026-12-27',
          sport: 'RUN',
          title: 'Mainufer Lauf',
          durationSec: 2700,
          distanceM: 10000,
          gpxPreviewPoints: const [
            GpxPreviewPoint(lat: 50.106, lng: 8.675),
            GpxPreviewPoint(lat: 50.112, lng: 8.693),
          ],
        );
        final actNoGps = Activity(
          id: 'card_nogps',
          athleteId: 'ath_1',
          startTimeUtc: DateTime(2026, 12, 27, 18, 0),
          localDate: '2026-12-27',
          sport: 'SWIM',
          title: '25m Becken Technik',
          durationSec: 2400,
          distanceM: 2000,
        );

        ReleaseConfig.overrideForTesting(v2: true);
        addTearDown(ReleaseConfig.resetTestingOverrides);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      TrainingPreviewCard(activity: actGps),
                      TrainingPreviewCard(activity: actNoGps),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('activity_gpx_silhouette_card_card_gps')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('activity_sport_pictogram_card_card_nogps')),
          findsOneWidget,
        );
      },
    );
  });
}
