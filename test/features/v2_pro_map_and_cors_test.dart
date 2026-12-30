/// Datei-Header: `test/features/v2_pro_map_and_cors_test.dart`
/// Zweck: Automatisierte Unit- & Widget-Tests für V2.0.9:
/// 1. Volle 1-Hz-GPS-Geometrie auf `V2GpxTrackCard` (keine 48-Punkt-Kürzung bei geladenem Stream,
///    schonendes Douglas-Peucker erst ab > 4.000 Punkten).
/// 2. Dual-Provider-Kartenstil-Auflösung (`MapStyleConfig`) mit/ohne `MAPTILER_API_KEY`
///    in Light & Dark Mode (Retina `@2x`, kein Satellit) + `ⓘ Datenquellen`-Sheet.
/// 3. Sicherheitsprüfung für `config/storage-cors.json` (keine Wildcard `*`, explizite Whitelist).
/// Architektur-Einordnung: Automatisierte Test-Suite (`test/features/`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/core/view_level/view_level_config.dart';
import 'package:orbit/features/activities/domain/map_style_config.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';
import 'package:orbit/features/activities/widgets/v2_gpx_track_card.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Deterministischer In-Memory-TileProvider ohne echte Netzwerk-Requests für Widget-Tests.
class _SilentTestTileProvider extends TileProvider {
  static final Uint8List _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentPng);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('V2.0.9 — Volle 1-Hz-GPS-Spur & Douglas-Peucker (> 4.000 Punkte)', () {
    testWidgets(
      'V2ActivityDetailCockpitScreen reicht bei geladenem 1-Hz-Stream alle 120 GPS-Punkte an V2GpxTrackCard statt 48 Preview-Punkte durch',
      (tester) async {
        final fullStreamPoints = List<ActivityStreamPoint>.generate(
          120,
          (i) => ActivityStreamPoint(
            timeSec: i,
            hr: 145 + (i % 12).toDouble(),
            speedMps: 3.4,
            altitudeM: 110 + (i * 0.1),
            lat: 50.1100 + (i * 0.0002),
            lng: 8.6800 + (math.sin(i / 8.0) * 0.001),
            distanceM: i * 3.4,
          ),
        );

        final previewPoints = List<GpxPreviewPoint>.generate(
          48,
          (i) => GpxPreviewPoint(lat: 50.11 + i * 0.0004, lng: 8.68),
        );

        final activity = Activity(
          id: 'garmin_full_1hz_test',
          athleteId: 'athlete_1',
          startTimeUtc: DateTime.utc(2026, 12, 29, 8, 0),
          localDate: '2026-12-29',
          sport: 'RUN',
          title: 'Tempolauf',
          durationSec: 120,
          distanceM: 408,
          gpxPreviewPoints: previewPoints,
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: V2ActivityDetailCockpitScreen(
                activity: activity,
                initialStream: ActivityStream(
                  lengthSec: 120,
                  points: fullStreamPoints,
                ),
                isCoachViewOverride: false,
                viewLevelConfigOverride: ViewLevelConfig.resolve(
                  isTrainer: false,
                  athleteLevel: ExperienceLevel.expert,
                  coachMode: CoachGlobalMode.fullAnalysis,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gpxCard =
            tester.widget<V2GpxTrackCard>(find.byType(V2GpxTrackCard));
        expect(gpxCard.points.length, 120);

        // Doppel-Polyline (Halo 7.0 + Volt 3.5) nutzt die vollen 120 1-Hz-Punkte
        final polyLayer =
            tester.widget<PolylineLayer>(find.byType(PolylineLayer));
        expect(polyLayer.polylines.length, 2);
        expect(polyLayer.polylines.first.points.length, 120);
        expect(polyLayer.polylines.first.strokeWidth, 7.0);
        expect(polyLayer.polylines.last.strokeWidth, 3.5);
      },
    );

    test(
      'simplifyRouteIfVeryLong bewahrt <= 4.000 Punkte 1:1 und vereinfacht > 4.000 Punkte schonend',
      () {
        final normalRoute = List<LatLng>.generate(
          3600,
          (i) => LatLng(50.0 + i * 0.00005, 8.6 + math.sin(i / 50.0) * 0.002),
        );
        expect(
          V2GpxTrackCard.simplifyRouteIfVeryLong(normalRoute).length,
          3600,
        );

        final ultraLongRoute = List<LatLng>.generate(
          10000,
          (i) => LatLng(50.0 + i * 0.00005, 8.6 + math.sin(i / 80.0) * 0.003),
        );
        final simplified =
            V2GpxTrackCard.simplifyRouteIfVeryLong(ultraLongRoute);
        expect(simplified.length, lessThanOrEqualTo(2800));
        expect(simplified.length, greaterThanOrEqualTo(2));
        expect(simplified.first, ultraLongRoute.first);
        expect(simplified.last, ultraLongRoute.last);
      },
    );
  });

  group('V2.0.9 — MapStyleConfig Dual-Provider (Retina @2x, kein Satellit) & Attribution', () {
    test('löst MapTiler Outdoor/Dark @2x mit API-Key und CARTO Voyager/Dark Matter @2x ohne Key auf', () {
      // Mit API-Key: Light = outdoor-v2 @2x, Dark = streets-v2-dark @2x, nur 2 Modi (kein Satellit)
      final mtLight = MapStyleConfig.resolve(
        style: MapTileStyle.lightMap,
        isDark: false,
        isEn: false,
        apiKeyOverride: 'test_mt_key',
      )!;
      expect(mtLight.urlTemplate, contains('api.maptiler.com/maps/outdoor-v2'));
      expect(mtLight.urlTemplate, contains('@2x.png'));
      expect(mtLight.retinaMode, isTrue);
      expect(mtLight.attributionSources, contains('© MapTiler'));

      final mtDark = MapStyleConfig.resolve(
        style: MapTileStyle.lightMap,
        isDark: true,
        isEn: true,
        apiKeyOverride: 'test_mt_key',
      )!;
      expect(mtDark.urlTemplate, contains('streets-v2-dark'));
      expect(mtDark.retinaMode, isTrue);
      expect(
        MapStyleConfig.availableStyles(apiKeyOverride: 'test_mt_key'),
        const [MapTileStyle.lightMap, MapTileStyle.minimalOffline],
      );

      // Ohne API-Key: Light = CARTO Voyager @2x, Dark = CARTO Dark Matter @2x, Topo = OpenTopoMap
      final cartoLight = MapStyleConfig.resolve(
        style: MapTileStyle.lightMap,
        isDark: false,
        isEn: false,
        apiKeyOverride: '',
      )!;
      expect(cartoLight.urlTemplate, MapStyleConfig.cartoVoyagerRetinaUrl);
      expect(cartoLight.retinaMode, isTrue);
      expect(cartoLight.attributionSources, contains('© CARTO'));

      final cartoDark = MapStyleConfig.resolve(
        style: MapTileStyle.lightMap,
        isDark: true,
        isEn: false,
        apiKeyOverride: '',
      )!;
      expect(cartoDark.urlTemplate, MapStyleConfig.cartoDarkMatterRetinaUrl);
      expect(cartoDark.retinaMode, isTrue);

      final topo = MapStyleConfig.resolve(
        style: MapTileStyle.topography,
        isDark: false,
        isEn: false,
        apiKeyOverride: '',
      )!;
      expect(topo.urlTemplate, MapStyleConfig.openTopoMapUrl);

      // Offline-Minimal liefert immer null (0 externe Requests)
      expect(
        MapStyleConfig.resolve(
          style: MapTileStyle.minimalOffline,
          isDark: false,
          isEn: false,
          apiKeyOverride: 'test_mt_key',
        ),
        isNull,
      );
    });

    testWidgets(
      'tippen auf „ⓘ Datenquellen“ öffnet sauberes Quellen-Sheet mit aktiven Anbietern',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container
            .read(settingsControllerProvider.notifier)
            .setMapTilesConsent(true);

        final pts = [
          const ActivityStreamPoint(timeSec: 0, lat: 50.11, lng: 8.68),
          const ActivityStreamPoint(timeSec: 10, lat: 50.12, lng: 8.69),
        ];

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: V2GpxTrackCard(
                    points: pts,
                    distanceM: 1500,
                    languageCode: 'de',
                    tileProviderOverride: _SilentTestTileProvider(),
                    mapTilerApiKeyOverride: 'demo_key',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('v2_gpx_attribution')), findsOneWidget);
        await tester.tap(find.byKey(const Key('v2_gpx_attribution')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('v2_gpx_attribution_sheet')),
          findsOneWidget,
        );
        expect(find.text('Datenquellen für die Karte'), findsOneWidget);
        expect(find.text('© MapTiler'), findsOneWidget);
        expect(find.text('© OpenStreetMap-Mitwirkende'), findsOneWidget);
      },
    );
  });

  group('V2.0.9 — Storage-CORS-Konfiguration (keine Wildcard *)', () {
    test('config/storage-cors.json enthält strikte Origin-Whitelist ohne Wildcard', () {
      final file = File('config/storage-cors.json');
      expect(file.existsSync(), isTrue);

      final parsed = json.decode(file.readAsStringSync()) as List<dynamic>;
      expect(parsed, isNotEmpty);

      final firstRule = parsed.first as Map<String, dynamic>;
      final origins = (firstRule['origin'] as List<dynamic>).cast<String>();
      final methods = (firstRule['method'] as List<dynamic>).cast<String>();
      final headers =
          (firstRule['responseHeader'] as List<dynamic>).cast<String>();

      expect(origins, isNot(contains('*')));
      expect(origins, contains('https://orbit-app-mvp.web.app'));
      expect(origins, contains('https://orbit-app-mvp.firebaseapp.com'));
      expect(origins, contains('https://app.orbit.training'));
      expect(methods, containsAll(['GET', 'HEAD', 'OPTIONS']));
      expect(headers, containsAll(['Content-Type', 'Content-Encoding']));
    });
  });
}
