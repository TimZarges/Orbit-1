/// Datei-Header: `lib/features/activities/widgets/v2_gpx_track_card.dart`
/// Zweck: Interaktive GPX-Streckenkarte auf Strava-/Komoot-/Garmin-Niveau via `flutter_map`
/// für ORBIT V2.0.0:
/// - DSGVO-konformer Einstieg (Option B): Standardmäßig keinerlei externe Tile-Anfragen
///   (`Minimal (Offline)`), mit klarem 1-Klick-Button „Topografie-Karte laden“, dessen
///   Zustimmung dauerhaft im Nutzer-Setting gemerkt und jederzeit widerrufbar ist.
/// - Nach Aktivierung Standardstil: **Helle Topografie-Karte** (`OpenTopoMap` mit Höhenlinien
///   und automatischem OpenStreetMap-Fallback + korrekter Attribution) sowie kompakter
///   Stil-Umschalter direkt auf der Karte (`Topografie` · `Karte (Hell)` · `Minimal (Offline)`).
/// - Routen-Qualität: Streckenlinie in **Logo-Volt (`#CDFB17`)** mit sattem, dunklem
///   Kontrast-Halo (`#0B0E14`), Start- (grün) & Ziel-Marker (kariert/dunkel),
///   Kilometer-Markern ab sinnvollem Zoom-Level, automatischem `fitCamera`-Auto-Framing,
///   flüssigem Zoom/Pan und synchronem 1-Hz-Scrubbing aus den Telemetrie-Charts.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/providers/settings_provider.dart';
import '../domain/map_style_config.dart';
import '../models/activity_stream.dart';

/// GPX-Streckenkarte via `flutter_map` im ORBIT V2.0.0 Aktivitäts-Detailbildschirm.
///
/// Was: Stellt eine voll interaktive GPS-Streckenkarte bereit, die im DSGVO-Default
/// keinerlei externe Netzwerkanfragen sendet und nach expliziter 1-Klick-Zustimmung
/// standardmäßig eine helle Topografie-Karte (OpenTopoMap) mit Umschalter auf
/// `Karte (Hell)` und `Minimal (Offline)` lädt.
/// Warum: Verbindet kompromisslosen Datenschutz (DSGVO Art. 6/9) mit einer echten,
/// hochwertigen Outdoor-Karten-Erfahrung und synchronem 1-Hz-Scrubbing.
class V2GpxTrackCard extends ConsumerStatefulWidget {
  /// 1-Hz-Datenpunkte (gefiltert nach gültigen Lat/Lng-Koordinaten).
  final List<ActivityStreamPoint> points;

  /// Gesamtdistanz in Metern zur Anzeige im Header.
  final double distanceM;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optionaler synchroner 1-Hz-Scrub-Punkt aus dem Verlaufsdiagramm.
  final ActivityStreamPoint? scrubbedPoint;

  /// Optionaler injizierter [TileProvider] für deterministische Widget-Tests ohne HTTP.
  final TileProvider? tileProviderOverride;

  /// Optionaler injizierter MapTiler-API-Key für deterministische Tests der Dual-Provider-Logik.
  final String? mapTilerApiKeyOverride;

  /// Erstellt die [V2GpxTrackCard].
  const V2GpxTrackCard({
    super.key,
    required this.points,
    required this.distanceM,
    required this.languageCode,
    this.scrubbedPoint,
    this.tileProviderOverride,
    this.mapTilerApiKeyOverride,
  });

  /// URL-Template für den Gelände-/Höhenlinien-Fallback (OpenTopoMap).
  static const String topoUrlTemplate = MapStyleConfig.openTopoMapUrl;

  /// URL-Template für den hellen Retina-Standardstil ohne API-Key (CARTO Voyager `@2x`).
  static const String lightOsmUrlTemplate = MapStyleConfig.cartoVoyagerRetinaUrl;

  /// Schwellenwert, ab dem eine sehr lange 1-Hz-Route schonend per Douglas-Peucker
  /// vereinfacht wird (darunter bleibt die 1-Hz-Geometrie zu 100 % 1:1 erhalten).
  static const int maxExactRoutePoints = 4000;

  /// Ziel-Obergrenze nach Douglas-Peucker-Vereinfachung bei sehr langen Routen (> 4.000 Punkte).
  static const int targetSimplifiedMaxPoints = 2800;

  /// Gibt bei Routen <= 4.000 Punkten die exakte 1-Hz-Geometrie unverändert zurück.
  /// Erst bei sehr langen Aktivitäten (> 4.000 GPS-Punkte) wird eine geometrie-erhaltende
  /// Douglas-Peucker-Vereinfachung auf ~2.000–2.800 Punkte angewandt.
  static List<LatLng> simplifyRouteIfVeryLong(List<LatLng> route) {
    if (route.length <= maxExactRoutePoints) return route;
    double epsilon = 0.00001; // ~1,1 m in Breite
    List<LatLng> simplified = _douglasPeucker(route, epsilon);
    int guard = 0;
    while (simplified.length > targetSimplifiedMaxPoints && guard < 12) {
      epsilon *= 1.6;
      simplified = _douglasPeucker(route, epsilon);
      guard++;
    }
    return simplified.length >= 2 ? simplified : route;
  }

  /// Iterative Douglas-Peucker-Vereinfachung (verhindert Stack-Overflows bei 30.000+ Punkten).
  static List<LatLng> _douglasPeucker(List<LatLng> points, double epsilon) {
    final n = points.length;
    if (n <= 2) return points;

    final keep = List<bool>.filled(n, false);
    keep[0] = true;
    keep[n - 1] = true;

    final stack = <int>[0, n - 1];
    while (stack.isNotEmpty) {
      final end = stack.removeLast();
      final start = stack.removeLast();

      double maxDist = -1.0;
      int maxIdx = start;
      final a = points[start];
      final b = points[end];

      for (int i = start + 1; i < end; i++) {
        final d = _perpendicularDistanceDeg(points[i], a, b);
        if (d > maxDist) {
          maxDist = d;
          maxIdx = i;
        }
      }

      if (maxDist > epsilon && maxIdx != start && maxIdx != end) {
        keep[maxIdx] = true;
        stack.add(start);
        stack.add(maxIdx);
        stack.add(maxIdx);
        stack.add(end);
      }
    }

    final result = <LatLng>[];
    for (int i = 0; i < n; i++) {
      if (keep[i]) result.add(points[i]);
    }
    return result;
  }

  /// Berechnet den senkrechten Abstand eines Punktes [p] zur Strecke [a]-[b] in Grad.
  static double _perpendicularDistanceDeg(LatLng p, LatLng a, LatLng b) {
    final dx = b.longitude - a.longitude;
    final dy = b.latitude - a.latitude;
    final denomSq = dx * dx + dy * dy;
    if (denomSq == 0.0) {
      final px = p.longitude - a.longitude;
      final py = p.latitude - a.latitude;
      return math.sqrt(px * px + py * py);
    }
    final t = (((p.longitude - a.longitude) * dx) +
            ((p.latitude - a.latitude) * dy)) /
        denomSq;
    final clampedT = t.clamp(0.0, 1.0);
    final projLng = a.longitude + clampedT * dx;
    final projLat = a.latitude + clampedT * dy;
    final px = p.longitude - projLng;
    final py = p.latitude - projLat;
    return math.sqrt(px * px + py * py);
  }

  @override
  ConsumerState<V2GpxTrackCard> createState() => _V2GpxTrackCardState();
}

/// Datenklasse für einen vorberechneten Kilometer-Marker entlang der Route.
class _KilometerSplit {
  /// Angezeigte Kilometerzahl (z. B. `1`, `2`, `3` oder `5`, `10`, `15`).
  final int km;

  /// Geografische Position des Split-Punktes.
  final LatLng position;

  const _KilometerSplit({required this.km, required this.position});
}

/// Zustandsklasse für `MapController`, gecachte GPS-Geometrie, Zoom-Stufe und Stile.
class _V2GpxTrackCardState extends ConsumerState<V2GpxTrackCard> {
  late final MapController _mapController;
  late List<ActivityStreamPoint> _gpsPoints;
  late List<LatLng> _latLngRoute;
  late List<_KilometerSplit> _kmSplits;
  LatLngBounds? _routeBounds;
  double _currentZoom = 13.0;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _rebuildGeometry(widget.points);
  }

  @override
  void didUpdateWidget(covariant V2GpxTrackCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pointsChanged = oldWidget.points != widget.points ||
        oldWidget.points.length != widget.points.length;
    if (pointsChanged) {
      _rebuildGeometry(widget.points);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRouteToCamera();
      });
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  /// Extrahiert gültige 1-Hz-GPS-Punkte, wendet erst ab > 4.000 Punkten eine
  /// geometrie-erhaltende Douglas-Peucker-Vereinfachung (Ziel ~2.000–3.000 Punkte)
  /// an und berechnet Bounds sowie Kilometer-Splits einmalig je Stream.
  void _rebuildGeometry(List<ActivityStreamPoint> points) {
    _gpsPoints = points
        .where(
          (p) =>
              p.lat != null &&
              p.lng != null &&
              p.lat!.isFinite &&
              p.lng!.isFinite,
        )
        .toList(growable: false);
    final rawRoute = _gpsPoints
        .map((p) => LatLng(p.lat!, p.lng!))
        .toList(growable: false);
    _latLngRoute = V2GpxTrackCard.simplifyRouteIfVeryLong(rawRoute);
    _routeBounds = _computeBounds(_latLngRoute);
    _kmSplits = _computeKilometerSplits(_gpsPoints);
  }

  /// Berechnet die Bounding-Box mit minimalem Sicherheitsabstand gegen Null-Flächen.
  LatLngBounds? _computeBounds(List<LatLng> route) {
    if (route.length < 2) return null;
    double minLat = route.first.latitude;
    double maxLat = route.first.latitude;
    double minLng = route.first.longitude;
    double maxLng = route.first.longitude;
    for (final pt in route) {
      if (pt.latitude < minLat) minLat = pt.latitude;
      if (pt.latitude > maxLat) maxLat = pt.latitude;
      if (pt.longitude < minLng) minLng = pt.longitude;
      if (pt.longitude > maxLng) maxLng = pt.longitude;
    }
    // Verhindert Degeneration bei sehr kurzen GPS-Spuren
    if ((maxLat - minLat).abs() < 0.0005) {
      minLat -= 0.0005;
      maxLat += 0.0005;
    }
    if ((maxLng - minLng).abs() < 0.0005) {
      minLng -= 0.0005;
      maxLng += 0.0005;
    }
    return LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng));
  }

  /// Berechnet exakte Kilometer-Marker entlang der Strecke (1-km-Schritte <= 25 km, sonst 5 km).
  List<_KilometerSplit> _computeKilometerSplits(
    List<ActivityStreamPoint> pts,
  ) {
    if (pts.length < 2) return const [];
    const distanceCalc = Distance();
    double cumulativeM = 0;

    // Gesamtlänge bestimmen (bevorzugt distanceM aus Stream, sonst Haversine)
    final streamTotalM = pts.last.distanceM;
    double estimatedTotalM = streamTotalM;
    if (estimatedTotalM < 100) {
      for (int i = 1; i < pts.length; i++) {
        estimatedTotalM += distanceCalc.as(
          LengthUnit.Meter,
          LatLng(pts[i - 1].lat!, pts[i - 1].lng!),
          LatLng(pts[i].lat!, pts[i].lng!),
        );
      }
    }
    if (estimatedTotalM < 1000) return const [];

    final stepKm = estimatedTotalM > 25000 ? 5 : 1;
    final stepM = stepKm * 1000.0;
    double nextThresholdM = stepM;
    int nextKm = stepKm;
    final splits = <_KilometerSplit>[];

    for (int i = 1; i < pts.length; i++) {
      final p = pts[i];
      if (streamTotalM >= 100) {
        cumulativeM = p.distanceM;
      } else {
        cumulativeM += distanceCalc.as(
          LengthUnit.Meter,
          LatLng(pts[i - 1].lat!, pts[i - 1].lng!),
          LatLng(p.lat!, p.lng!),
        );
      }
      if (cumulativeM >= nextThresholdM) {
        splits.add(
          _KilometerSplit(
            km: nextKm,
            position: LatLng(p.lat!, p.lng!),
          ),
        );
        nextKm += stepKm;
        nextThresholdM += stepM;
        if (splits.length >= 25) break;
      }
    }
    return splits;
  }

  /// Passt die Kartenkamera sauber mit angenehmem Rand-Padding auf die gesamte Strecke ein.
  void _fitRouteToCamera() {
    final bounds = _routeBounds;
    if (bounds == null) return;
    try {
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(42),
          maxZoom: 16.5,
        ),
      );
    } catch (_) {
      // MapController ist im allerersten Frame ggf. noch nicht gebunden
    }
  }

  /// Zoomt die Karte schrittweise hinein oder heraus.
  void _zoomBy(double delta) {
    try {
      final cam = _mapController.camera;
      final targetZoom = (cam.zoom + delta).clamp(3.0, 17.0);
      _mapController.move(cam.center, targetZoom);
    } catch (_) {}
  }

  /// Formatiert Geschwindigkeit (m/s) kompakt als Tempo (`mm:ss /km`).
  String? _formatSpeedAsPace(double? speedMps) {
    if (speedMps == null || speedMps <= 0.3) return null;
    final secPerKm = (1000.0 / speedMps).round();
    final min = secPerKm ~/ 60;
    final sec = secPerKm % 60;
    return '$min:${sec.toString().padLeft(2, '0')} /km';
  }

  /// Berechnet einen dynamischen Maßstabs-Text anhand von aktuellem Zoom & Breitengrad.
  String _scaleLabelForZoom(double zoom, double latDeg) {
    final metersPerPixel =
        156543.03392 * math.cos(latDeg * math.pi / 180.0) / math.pow(2, zoom);
    final rawMeters = metersPerPixel * 64.0;
    if (rawMeters >= 1000) {
      final km = rawMeters / 1000.0;
      return km >= 10 ? '${km.round()} km' : '${km.toStringAsFixed(1)} km';
    }
    final rounded = ((rawMeters / 50).round() * 50).clamp(50, 950);
    return '$rounded m';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final consentGranted = ref.watch(
      settingsControllerProvider.select((s) => s.mapTilesConsentGranted),
    );
    final preferredStyle = ref.watch(
      settingsControllerProvider.select((s) => s.preferredMapStyle),
    );

    // Effektiver Stil: Ohne DSGVO-Zustimmung zwingend Minimal (Offline) ohne externe Requests
    final effectiveStyle =
        consentGranted ? preferredStyle : MapTileStyle.minimalOffline;
    final tileSpec = MapStyleConfig.resolve(
      style: effectiveStyle,
      isDark: isDark,
      isEn: isEn,
      apiKeyOverride: widget.mapTilerApiKeyOverride,
    );
    final showExternalTiles = consentGranted && tileSpec != null;

    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    final scrub = widget.scrubbedPoint;
    final hasScrubGps = scrub != null && scrub.lat != null && scrub.lng != null;

    return Container(
      key: const Key('v2_gpx_track_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Kopfzeile: Titel, Distanz & optional Widerruf-Icon bei aktivierter Zustimmung
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn ? 'Route & Map' : 'Streckenverlauf & Karte',
                      style: AppTypography.title.copyWith(
                        fontSize: 15,
                        color: primaryText,
                      ),
                    ),
                    Text(
                      _latLngRoute.length >= 2
                          ? '${(widget.distanceM / 1000).toStringAsFixed(2)} km · ${_latLngRoute.length} GPS-${isEn ? 'points' : 'Punkte'}'
                          : (isEn
                              ? 'No GPS track recorded (Indoor / Trainer)'
                              : 'Keine GPS-Strecke aufgezeichnet (Indoor / Rolle)'),
                      style: AppTypography.label.copyWith(
                        fontSize: 11.5,
                        color: secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              if (_latLngRoute.length >= 2 && consentGranted)
                IconButton(
                  key: const Key('v2_gpx_revoke_consent_button'),
                  tooltip: isEn
                      ? 'Revoke map tile consent (switch to offline)'
                      : 'Karten-Zustimmung widerrufen (Offline-Modus)',
                  icon: Icon(
                    Icons.privacy_tip_outlined,
                    size: 18,
                    color: secondaryText,
                  ),
                  onPressed: () {
                    ref
                        .read(settingsControllerProvider.notifier)
                        .setMapTilesConsent(false);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Indoor-Leerzustand ohne GPS
          if (_latLngRoute.length < 2 || _routeBounds == null)
            Container(
              height: 140,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.subtleSurface(isDark: isDark),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.location_off_outlined,
                    size: 20,
                    color: secondaryText,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isEn
                        ? 'Indoor session without GPS coordinates'
                        : 'Indoor-Einheit ohne GPS-Koordinaten',
                    style: AppTypography.bodySmall.copyWith(
                      color: secondaryText,
                    ),
                  ),
                ],
              ),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                key: Key(
                  showExternalTiles
                      ? 'v2_gpx_flutter_map_tiles'
                      : 'v2_gpx_minimal_offline_map',
                ),
                height: 320,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: showExternalTiles
                      ? AppColors.lightBackground
                      : AppColors.darkBackground,
                  border: Border.all(color: borderColor),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Stack(
                  children: [
                    // Echte interaktive FlutterMap (mit oder ohne TileLayer je nach DSGVO-Opt-in)
                    RepaintBoundary(
                      child: FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCameraFit: CameraFit.bounds(
                            bounds: _routeBounds!,
                            padding: const EdgeInsets.all(42),
                            maxZoom: 16.5,
                          ),
                          minZoom: 3,
                          maxZoom: 18,
                          backgroundColor: showExternalTiles
                              ? tileSpec.backgroundColor
                              : AppColors.darkBackground,
                          interactionOptions: const InteractionOptions(
                            flags: InteractiveFlag.pinchZoom |
                                InteractiveFlag.drag |
                                InteractiveFlag.doubleTapZoom |
                                InteractiveFlag.scrollWheelZoom,
                          ),
                          onPositionChanged: (camera, _) {
                            if ((camera.zoom - _currentZoom).abs() >= 0.25 &&
                                mounted) {
                              setState(() => _currentZoom = camera.zoom);
                            }
                          },
                        ),
                        children: [
                          // 1. Externe Retina-@2x-Kartenkacheln NUR nach expliziter DSGVO-Zustimmung
                          if (showExternalTiles)
                            TileLayer(
                              key: Key('v2_gpx_tile_layer_${effectiveStyle.code}'),
                              urlTemplate: tileSpec.urlTemplate,
                              fallbackUrl: tileSpec.fallbackUrl,
                              retinaMode: tileSpec.retinaMode,
                              userAgentPackageName: 'app.orbit.training',
                              maxNativeZoom: tileSpec.maxNativeZoom,
                              tileProvider: widget.tileProviderOverride,
                            ),

                          // 2. Strava-Level Doppel-Polyline: Dunkler Kontrast-Halo (7.0)
                          // unter der gestochen scharfen ORBIT-Volt-Spur (#CDFB17, 3.5)
                          PolylineLayer(
                            polylines: [
                              Polyline(
                                points: _latLngRoute,
                                color: AppColors.darkBackground,
                                strokeWidth: 7.0,
                                strokeCap: StrokeCap.round,
                                strokeJoin: StrokeJoin.round,
                              ),
                              Polyline(
                                points: _latLngRoute,
                                color: AppColors.gpxTrack,
                                strokeWidth: 3.5,
                                strokeCap: StrokeCap.round,
                                strokeJoin: StrokeJoin.round,
                              ),
                            ],
                          ),

                          // 3. Start-, Ziel-, Kilometer- und synchroner 1-Hz-Scrub-Marker
                          MarkerLayer(
                            markers: [
                              // Kilometer-Marker ab sinnvollem Zoom-Level (>= 11.5)
                              if (_currentZoom >= 11.5)
                                ..._kmSplits.map(
                                  (split) => Marker(
                                    point: split.position,
                                    width: 24,
                                    height: 24,
                                    child: _KilometerBadge(km: split.km),
                                  ),
                                ),

                              // Start-Marker (grün mit weißem Ring)
                              Marker(
                                point: _latLngRoute.first,
                                width: 26,
                                height: 26,
                                child: const _StartFinishMarker(isStart: true),
                              ),

                              // Ziel-Marker (kariert/dunkel mit weißem Ring)
                              Marker(
                                point: _latLngRoute.last,
                                width: 26,
                                height: 26,
                                child: const _StartFinishMarker(isStart: false),
                              ),

                              // Synchroner Live-Positions-Punkt beim 1-Hz-Scrubbing
                              if (hasScrubGps)
                                Marker(
                                  point: LatLng(scrub.lat!, scrub.lng!),
                                  width: 28,
                                  height: 28,
                                  child: const _ScrubLiveMarker(),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Oben links: Synchrones 1-Hz-Scrub-HUD ODER kompakter Stil-Umschalter (nach Opt-in)
                    if (hasScrubGps)
                      Positioned(
                        top: 10,
                        left: 10,
                        right: 54,
                        child: Container(
                          key: const Key('v2_gpx_scrub_hud'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.darkCardSurface
                                .withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppColors.gpxTrack.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              if (scrub.distanceM > 0)
                                Text(
                                  '${(scrub.distanceM / 1000).toStringAsFixed(2)} km',
                                  style: const TextStyle(
                                    color: AppColors.gpxTrack,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11.5,
                                  ),
                                ),
                              if (_formatSpeedAsPace(scrub.speedMps)
                                  case final String paceStr)
                                Text(
                                  paceStr,
                                  style: const TextStyle(
                                    color: AppColors.darkTextPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11.5,
                                  ),
                                ),
                              if (scrub.hr != null && scrub.hr! > 0)
                                Text(
                                  '${scrub.hr!.round()} bpm',
                                  style: const TextStyle(
                                    color: AppColors.darkTextPrimary,
                                    fontSize: 11.5,
                                  ),
                                ),
                              if (scrub.altitudeM != null)
                                Text(
                                  '${scrub.altitudeM!.round()} m',
                                  style: const TextStyle(
                                    color: AppColors.darkTextSecondary,
                                    fontSize: 11.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                    else if (consentGranted)
                      Positioned(
                        top: 10,
                        left: 10,
                        child: _MapStyleSwitcher(
                          key: const Key('v2_gpx_style_switcher'),
                          selected: effectiveStyle,
                          isEn: isEn,
                          isDark: isDark,
                          apiKeyOverride: widget.mapTilerApiKeyOverride,
                          onSelect: (style) {
                            ref
                                .read(settingsControllerProvider.notifier)
                                .setPreferredMapStyle(style);
                          },
                        ),
                      ),

                    // Oben rechts: Kompass + Zoom/Zentrieren-Leiste
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Column(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.darkCardSurface
                                  .withValues(alpha: 0.88),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: const Text(
                              'N',
                              style: TextStyle(
                                color: AppColors.darkTextPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          _MapControlPill(
                            onZoomIn: () => _zoomBy(1.0),
                            onZoomOut: () => _zoomBy(-1.0),
                            onRecenter: _fitRouteToCamera,
                            isEn: isEn,
                          ),
                        ],
                      ),
                    ),

                    // Unten links: Dynamischer Maßstab
                    Positioned(
                      bottom: consentGranted ? 10 : 62,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              AppColors.darkCardSurface.withValues(alpha: 0.86),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 28,
                              height: 2,
                              color: AppColors.darkTextPrimary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _scaleLabelForZoom(
                                _currentZoom,
                                _latLngRoute.first.latitude,
                              ),
                              style: const TextStyle(
                                color: AppColors.darkTextPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Unten rechts: Dezenter „ⓘ Datenquellen“-Button öffnet sauberes Quellen-Sheet
                    if (showExternalTiles)
                      Positioned(
                        bottom: 8,
                        right: 8,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: const Key('v2_gpx_attribution'),
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _showAttributionSheet(
                              context: context,
                              sources: tileSpec.attributionSources,
                              isDark: isDark,
                              isEn: isEn,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkCardSurface
                                        .withValues(alpha: 0.90)
                                    : Colors.white.withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.16)
                                      : AppColors.lightBorder,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 14,
                                    color: isDark
                                        ? AppColors.darkTextPrimary
                                        : AppColors.navy,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isEn ? 'Map sources' : 'Datenquellen',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: isDark
                                          ? AppColors.darkTextPrimary
                                          : AppColors.navy,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    // DSGVO-Opt-in-Leiste am unteren Rand (nur solange noch keine Zustimmung erteilt wurde)
                    if (!consentGranted)
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: Container(
                          key: const Key('v2_gpx_gdpr_banner'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.darkCardSurface
                                .withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.map_outlined,
                                    size: 18,
                                    color: AppColors.darkTextPrimary,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      isEn
                                          ? 'Offline minimal view (no external map requests). Revocable anytime.'
                                          : 'Minimal-Ansicht ohne externe Datenabrufe · jederzeit widerrufbar.',
                                      style: const TextStyle(
                                        color: AppColors.darkTextSecondary,
                                        fontSize: 11.5,
                                        height: 1.25,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              FilledButton(
                                key: const Key('v2_gpx_load_topo_button'),
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      isDark ? accent : AppColors.white,
                                  foregroundColor:
                                      isDark ? onAccent : AppColors.navy,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () {
                                  ref
                                      .read(settingsControllerProvider.notifier)
                                      .setMapTilesConsent(true);
                                },
                                child: Text(
                                  isEn ? 'Enable Map' : 'Karte aktivieren',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Öffnet das ruhige Option-A+ Bottom-Sheet mit allen tatsächlich aktiven Karten-Datenquellen.
  void _showAttributionSheet({
    required BuildContext context,
    required List<String> sources,
    required bool isDark,
    required bool isEn,
  }) {
    final bg = AppColors.cardBg(isDark: isDark);
    final primary = AppColors.primaryText(isDark: isDark);
    final secondary = AppColors.secondaryText(isDark: isDark);
    final border = AppColors.cardBorderFor(isDark: isDark);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          key: const Key('v2_gpx_attribution_sheet'),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isEn ? 'Map Data Sources' : 'Datenquellen für die Karte',
                style: AppTypography.title.copyWith(
                  fontSize: 16,
                  color: primary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isEn
                    ? 'Active map tiles are loaded directly from the providers below. You can switch back to offline minimal mode at any time.'
                    : 'Die aktiven Kartenkacheln stammen direkt von den unten genannten Quellen. Du kannst jederzeit wieder auf „Minimal“ (offline) umstellen.',
                style: AppTypography.bodySmall.copyWith(
                  fontSize: 12.5,
                  color: secondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.subtleSurface(isDark: isDark),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: sources
                      .map(
                        (src) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(
                            src,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: primary,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(isEn ? 'Close' : 'Schließen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kompakter Kartenstil-Umschalter direkt auf der Karte (`Outdoor` / `Minimal` mit Key
/// bzw. `Clean` / `Topo` / `Minimal` im kostenlosen Fallback — explizit kein Satellit).
class _MapStyleSwitcher extends StatelessWidget {
  final MapTileStyle selected;
  final bool isEn;
  final bool isDark;
  final String? apiKeyOverride;
  final ValueChanged<MapTileStyle> onSelect;

  const _MapStyleSwitcher({
    super.key,
    required this.selected,
    required this.isEn,
    required this.isDark,
    this.apiKeyOverride,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final styles = MapStyleConfig.availableStyles(
      apiKeyOverride: apiKeyOverride,
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.darkCardSurface.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: styles.map((style) {
          final active = style == selected;
          final activeBg = isDark ? AppColors.gpxTrack : AppColors.white;
          return InkWell(
            key: Key('v2_gpx_style_${style.name}'),
            onTap: () => onSelect(style),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: active ? activeBg : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                MapStyleConfig.switcherLabel(
                  style,
                  isEn: isEn,
                  apiKeyOverride: apiKeyOverride,
                ),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? AppColors.navy : AppColors.darkTextPrimary,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Kompakte vertikale Steuerleiste für Zoom (+/−) und Strecke-Zentrieren.
class _MapControlPill extends StatelessWidget {
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onRecenter;
  final bool isEn;

  const _MapControlPill({
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onRecenter,
    required this.isEn,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.darkCardSurface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ControlIconButton(
            icon: Icons.add,
            tooltip: isEn ? 'Zoom in' : 'Vergrößern',
            onTap: onZoomIn,
          ),
          Container(
            width: 22,
            height: 1,
            color: Colors.white.withValues(alpha: 0.16),
          ),
          _ControlIconButton(
            icon: Icons.remove,
            tooltip: isEn ? 'Zoom out' : 'Verkleinern',
            onTap: onZoomOut,
          ),
          Container(
            width: 22,
            height: 1,
            color: Colors.white.withValues(alpha: 0.16),
          ),
          _ControlIconButton(
            icon: Icons.my_location_rounded,
            tooltip: isEn ? 'Fit route' : 'Strecke einpassen',
            onTap: onRecenter,
          ),
        ],
      ),
    );
  }
}

/// Einzelner kompakter Karten-Steuerungsbutton.
class _ControlIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _ControlIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 32,
          height: 30,
          child: Icon(icon, size: 16, color: AppColors.darkTextPrimary),
        ),
      ),
    );
  }
}

/// Kontrastreicher Start- (grün) oder Ziel-Marker (kariert/dunkel) auf der GPX-Strecke.
class _StartFinishMarker extends StatelessWidget {
  final bool isStart;

  const _StartFinishMarker({required this.isStart});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: isStart ? const Color(0xFF16A34A) : AppColors.darkBackground,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Icon(
        isStart ? Icons.play_arrow_rounded : Icons.sports_score_rounded,
        size: 14,
        color: Colors.white,
      ),
    );
  }
}

/// Kompakter Kilometer-Split-Marker (`1`, `2`, `3` …) ab sinnvollem Zoom-Level.
class _KilometerBadge extends StatelessWidget {
  final int km;

  const _KilometerBadge({required this.km});

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.darkBackground.withValues(alpha: 0.90),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 3,
          ),
        ],
      ),
      child: Text(
        '$km',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Synchroner Live-Positions-Marker für das 1-Hz-Chart-Scrubbing.
class _ScrubLiveMarker extends StatelessWidget {
  const _ScrubLiveMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.gpxTrack.withValues(alpha: 0.30),
        shape: BoxShape.circle,
      ),
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: AppColors.gpxTrack,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.darkBackground, width: 2.5),
        ),
      ),
    );
  }
}
