/// Datei-Header: `lib/features/activities/widgets/v2_gpx_track_card.dart`
/// Zweck: Hochwertige GPX-Streckenkarte auf Strava-/Komoot-/Garmin-Niveau für
/// ORBIT V2.0.0 mit gestochen scharfer Streckenlinie in Logo-Volt (`#CDFB17`)
/// samt dunklem Kontrast-Halo, Start-/Ziel-Markern, dynamischem Maßstab,
/// Nord-Kompass, Zoom/Pan (`InteractiveViewer`), synchronem 1-Hz-Scrub-Marker
/// sowie DSGVO-konformem Opt-in für externe Kartenkacheln.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`),
/// nutzt `RepaintBoundary` für flüssiges 120-Hz-Scrolling.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/activity_stream.dart';
import 'telemetry_map_widget.dart';

/// GPX-Streckenkarte im ORBIT V2.0.0 Aktivitäts-Detailbildschirm.
///
/// Was: Zeichnet die GPS-Spur aus den realen 1-Hz-Koordinaten gestochen scharf
/// in **Logo-Volt (`#CDFB17`)** mit dunkler Kontrast-Umrandung, Start- (grün)
/// und kariertem/weißem Ziel-Marker, Maßstab, Kompass (`N`), Zoom/Pan sowie
/// synchronem Live-Positions-Punkt beim Scrubbing im 1-Hz-Verlaufsdiagramm.
/// Warum: Einzige erlaubte Verwendung von Logo-Volt im Light Mode gemäß
/// `docs/design/COLOR_SYSTEM_V1.md`, DSGVO-Default ohne externe Netzwerkanfragen
/// und optionalem Kachel-Opt-in.
class V2GpxTrackCard extends StatefulWidget {
  /// 1-Hz-Datenpunkte (gefiltert nach gültigen Lat/Lng-Koordinaten).
  final List<ActivityStreamPoint> points;

  /// Gesamtdistanz in Metern zur Anzeige im Header.
  final double distanceM;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optionaler synchroner 1-Hz-Scrub-Punkt aus dem Verlaufsdiagramm.
  final ActivityStreamPoint? scrubbedPoint;

  /// Erstellt die [V2GpxTrackCard].
  const V2GpxTrackCard({
    super.key,
    required this.points,
    required this.distanceM,
    required this.languageCode,
    this.scrubbedPoint,
  });

  @override
  State<V2GpxTrackCard> createState() => _V2GpxTrackCardState();
}

/// Zustandsklasse für das DSGVO-Opt-in externer Kartenkacheln und gecachte GPS-Punkte.
class _V2GpxTrackCardState extends State<V2GpxTrackCard> {
  bool _interactiveMapEnabled = false;
  late List<ActivityStreamPoint> _gpsPoints;

  @override
  void initState() {
    super.initState();
    _gpsPoints = _extractGpsPoints(widget.points);
  }

  @override
  void didUpdateWidget(covariant V2GpxTrackCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      _gpsPoints = _extractGpsPoints(widget.points);
    }
  }

  /// Filtert gültige GPS-Koordinaten einmalig bei Datenänderung (schont `RepaintBoundary`).
  List<ActivityStreamPoint> _extractGpsPoints(
    List<ActivityStreamPoint> points,
  ) {
    return points
        .where((p) => p.lat != null && p.lng != null)
        .toList(growable: false);
  }

  /// Formatiert Geschwindigkeit (m/s) kompakt als Tempo (`mm:ss/km`).
  String? _formatSpeedAsPace(double? speedMps) {
    if (speedMps == null || speedMps <= 0.3) return null;
    final secPerKm = (1000.0 / speedMps).round();
    final min = secPerKm ~/ 60;
    final sec = secPerKm % 60;
    return '$min:${sec.toString().padLeft(2, '0')} /km';
  }

  /// Schätzt eine saubere Maßstabs-Beschriftung anhand der GPS-Ausdehnung.
  String _computeScaleLabel(List<ActivityStreamPoint> pts) {
    if (pts.length < 2) return '500 m';
    double minLat = pts.first.lat!;
    double maxLat = pts.first.lat!;
    double minLng = pts.first.lng!;
    double maxLng = pts.first.lng!;
    for (final p in pts) {
      if (p.lat! < minLat) minLat = p.lat!;
      if (p.lat! > maxLat) maxLat = p.lat!;
      if (p.lng! < minLng) minLng = p.lng!;
      if (p.lng! > maxLng) maxLng = p.lng!;
    }
    final avgLatRad = ((minLat + maxLat) / 2.0) * math.pi / 180.0;
    final spanM = math.max(
      (maxLat - minLat) * 111320.0,
      (maxLng - minLng) * 111320.0 * math.cos(avgLatRad),
    );
    final quarterM = spanM / 4.0;
    if (quarterM >= 1000) {
      return '${(quarterM / 1000).toStringAsFixed(1)} km';
    }
    final rounded = ((quarterM / 50).round() * 50).clamp(50, 950);
    return '$rounded m';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final gpsPoints = _gpsPoints;
    final scrub = widget.scrubbedPoint;

    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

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
                      gpsPoints.length >= 2
                          ? '${(widget.distanceM / 1000).toStringAsFixed(2)} km · ${gpsPoints.length} GPS-${isEn ? 'points' : 'Punkte'}'
                          : (isEn
                              ? 'No GPS track recorded (Indoor / Trainer)'
                              : 'Keine GPS-Strecke aufgezeichnet (Indoor / Rolle)'),
                      style: AppTypography.label.copyWith(
                        fontSize: 11,
                        color: secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              if (gpsPoints.length >= 2)
                TextButton.icon(
                  key: const Key('v2_gpx_toggle_tiles_button'),
                  onPressed: () => setState(
                    () => _interactiveMapEnabled = !_interactiveMapEnabled,
                  ),
                  icon: Icon(
                    _interactiveMapEnabled
                        ? Icons.map_rounded
                        : Icons.layers_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _interactiveMapEnabled
                        ? (isEn ? 'Offline Canvas' : 'Offline-Spur')
                        : (isEn ? 'Map Tiles' : 'Kartenkacheln'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (gpsPoints.length < 2)
            Container(
              height: 140,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.subtleSurface(isDark: isDark),
                borderRadius: BorderRadius.circular(12),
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
          else if (_interactiveMapEnabled)
            TelemetryMapWidget(
              points: gpsPoints,
              height: 260,
              initialTilesEnabled: true,
              initialMapStyle: TelemetryMapStyle.dark,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                key: const Key('v2_gpx_volt_canvas'),
                height: 230,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.darkBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.darkSubtleBorder),
                ),
                child: Stack(
                  children: [
                    // Zoom- & verschiebbare Vektor-Strecke (Strava/Komoot-Feeling)
                    InteractiveViewer(
                      minScale: 1.0,
                      maxScale: 5.0,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: const Size(double.infinity, 230),
                          painter: _VoltGpxTrackPainter(
                            gpsPoints: gpsPoints,
                            scrubbedPoint: scrub,
                            trackColor: AppColors.gpxTrack,
                          ),
                        ),
                      ),
                    ),

                    // Synchrones Scrub-Telemetrie-HUD oben links beim Fahren über das 1-Hz-Diagramm
                    if (scrub != null)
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
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.gpxTrack.withValues(alpha: 0.6),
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
                                    fontSize: 11,
                                  ),
                                ),
                              if (_formatSpeedAsPace(scrub.speedMps)
                                  case final String paceStr)
                                Text(
                                  paceStr,
                                  style: const TextStyle(
                                    color: AppColors.darkTextPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                  ),
                                ),
                              if (scrub.hr != null && scrub.hr! > 0)
                                Text(
                                  '${scrub.hr!.round()} bpm',
                                  style: const TextStyle(
                                    color: AppColors.darkTextPrimary,
                                    fontSize: 11,
                                  ),
                                ),
                              if (scrub.altitudeM != null)
                                Text(
                                  '${scrub.altitudeM!.round()} m',
                                  style: const TextStyle(
                                    color: AppColors.darkTextSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

                    // Nord-Kompass oben rechts
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color:
                              AppColors.darkCardSurface.withValues(alpha: 0.88),
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.darkSubtleBorder),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.navigation,
                              size: 11,
                              color: AppColors.gpxTrack,
                            ),
                            Text(
                              'N',
                              style: TextStyle(
                                color: AppColors.darkTextPrimary,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Start-/Ziel-Legende unten links
                    Positioned(
                      bottom: 10,
                      left: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              AppColors.darkCardSurface.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.darkSubtleBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppColors.successDark,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Text(
                              'Start',
                              style: TextStyle(
                                color: AppColors.darkTextPrimary,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.darkBackground,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isEn ? 'Finish' : 'Ziel',
                              style: const TextStyle(
                                color: AppColors.darkTextPrimary,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Maßstabsbalken unten rechts
                    Positioned(
                      bottom: 10,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              AppColors.darkCardSurface.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.darkSubtleBorder),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _computeScaleLabel(gpsPoints),
                              style: const TextStyle(
                                color: AppColors.darkTextSecondary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              width: 48,
                              height: 2.5,
                              color: AppColors.darkTextPrimary,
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
}

/// Zeichnet die normierte GPX-Strecke strikt in Logo-Volt (`#CDFB17`) mit dunklem
/// Kontrast-Halo, Start-/Ziel-Markern und optionalem Live-Scrub-Positions-Punkt.
class _VoltGpxTrackPainter extends CustomPainter {
  final List<ActivityStreamPoint> gpsPoints;
  final ActivityStreamPoint? scrubbedPoint;
  final Color trackColor;

  const _VoltGpxTrackPainter({
    required this.gpsPoints,
    this.scrubbedPoint,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (gpsPoints.length < 2) return;

    double minLat = gpsPoints.first.lat!;
    double maxLat = gpsPoints.first.lat!;
    double minLng = gpsPoints.first.lng!;
    double maxLng = gpsPoints.first.lng!;

    for (final pt in gpsPoints) {
      final lat = pt.lat!;
      final lng = pt.lng!;
      if (lat < minLat) minLat = lat;
      if (lat > maxLat) maxLat = lat;
      if (lng < minLng) minLng = lng;
      if (lng > maxLng) maxLng = lng;
    }

    const padding = 28.0;
    final drawW = math.max(1.0, size.width - padding * 2);
    final drawH = math.max(1.0, size.height - padding * 2);
    final spanLng = math.max(1e-6, maxLng - minLng);
    final spanLat = math.max(1e-6, maxLat - minLat);

    // Seitenverhältnis wahren, damit die Strecke nicht verzerrt wird
    final scale = math.min(drawW / spanLng, drawH / spanLat);
    final offsetX = (size.width - spanLng * scale) / 2.0;
    final offsetY = (size.height - spanLat * scale) / 2.0;

    Offset project(double lat, double lng) {
      final x = offsetX + (lng - minLng) * scale;
      final y = offsetY + (maxLat - lat) * scale;
      return Offset(x, y);
    }

    // Subtiles Koordinaten-Gitter auf dem dunklen Hintergrund
    final gridPaint = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 1.0;
    for (var i = 1; i < 4; i++) {
      final y = size.height * (i / 4.0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      final x = size.width * (i / 4.0);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    final path = Path();
    final first = project(gpsPoints.first.lat!, gpsPoints.first.lng!);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < gpsPoints.length; i++) {
      final pt = project(gpsPoints[i].lat!, gpsPoints[i].lng!);
      path.lineTo(pt.dx, pt.dy);
    }

    // 1. Dunkler Kontrast-Halo (Casing) für maximale Schärfe
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.darkBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // 2. Dezenter Volt-Glow
    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // 3. Scharfe Logo-Volt-Polylinie (#CDFB17)
    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Start- (Grün) und Ziel-Marker (Weiß mit dunklem Ring)
    final last = project(gpsPoints.last.lat!, gpsPoints.last.lng!);
    canvas.drawCircle(first, 6.0, Paint()..color = AppColors.successDark);
    canvas.drawCircle(
      first,
      6.0,
      Paint()
        ..color = AppColors.darkBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    canvas.drawCircle(last, 6.0, Paint()..color = AppColors.white);
    canvas.drawCircle(
      last,
      6.0,
      Paint()
        ..color = AppColors.darkBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Synchroner Live-Scrub-Positions-Punkt aus dem 1-Hz-Diagramm
    if (scrubbedPoint?.lat != null && scrubbedPoint?.lng != null) {
      final pos = project(scrubbedPoint!.lat!, scrubbedPoint!.lng!);
      canvas.drawCircle(
        pos,
        11.0,
        Paint()..color = trackColor.withValues(alpha: 0.32),
      );
      canvas.drawCircle(pos, 6.0, Paint()..color = AppColors.white);
      canvas.drawCircle(
        pos,
        6.0,
        Paint()
          ..color = AppColors.navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VoltGpxTrackPainter oldDelegate) {
    return oldDelegate.gpsPoints != gpsPoints ||
        oldDelegate.scrubbedPoint != scrubbedPoint ||
        oldDelegate.trackColor != trackColor;
  }
}
