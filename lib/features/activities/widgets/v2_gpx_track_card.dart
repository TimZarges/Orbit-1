/// Datei-Header: `lib/features/activities/widgets/v2_gpx_track_card.dart`
/// Zweck: Kontrastreiche GPX-Streckenkarte für ORBIT V2.0.0 Phase 2.4 mit
/// Strecken-Polylinie strikt in Logo-Volt (`#CDFB17` = `AppColors.gpxTrack`)
/// auf ruhigem dunklem Hintergrund und DSGVO-konformem Opt-in für externe Kartenkacheln.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`),
/// nutzt `RepaintBoundary` für flüssiges 120-Hz-Scrolling.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/activity_stream.dart';
import 'telemetry_map_widget.dart';

/// GPX-Streckenkarte im ORBIT V2.0.0 Analyse-Cockpit.
///
/// Was: Zeichnet die GPS-Spur aus den realen 1-Hz-Koordinaten strikt in **Logo-Volt
/// (`#CDFB17`)** auf einem ruhigen, kontrastreichen Dunkel-Canvas (`#0B0E14`) ohne
/// externe Netzwerkanfragen (DSGVO-Default). Optional kann der Nutzer per Opt-in
/// externe Kartenkacheln (OpenStreetMap/Carto via [TelemetryMapWidget]) zuschalten.
/// Warum: Einzige erlaubte Verwendung von Logo-Volt im Light Mode gemäß
/// `docs/design/COLOR_SYSTEM_V1.md` sowie 100 % datenschutzfreundlich im Standard.
class V2GpxTrackCard extends StatefulWidget {
  /// 1-Hz-Datenpunkte (gefiltert nach gültigen Lat/Lng-Koordinaten).
  final List<ActivityStreamPoint> points;

  /// Gesamtdistanz in Metern zur Anzeige im Header.
  final double distanceM;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Erstellt die [V2GpxTrackCard].
  const V2GpxTrackCard({
    super.key,
    required this.points,
    required this.distanceM,
    required this.languageCode,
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final gpsPoints = _gpsPoints;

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
                      isEn ? 'GPX Route Track' : 'GPX-Streckenverlauf',
                      style: AppTypography.title.copyWith(
                        fontSize: 15,
                        color: primaryText,
                      ),
                    ),
                    Text(
                      gpsPoints.length >= 2
                          ? '${(widget.distanceM / 1000).toStringAsFixed(2)} km · ${gpsPoints.length} GPS-${isEn ? 'points' : 'Punkte'}'
                          : (isEn
                              ? 'No GPS track recorded (Indoor / Treadmill)'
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
                        : (isEn ? 'Load Map Tiles' : 'Kartenkacheln'),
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
              height: 240,
              initialTilesEnabled: true,
              initialMapStyle: TelemetryMapStyle.dark,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                key: const Key('v2_gpx_volt_canvas'),
                height: 200,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.darkBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.darkSubtleBorder),
                ),
                child: Stack(
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(double.infinity, 200),
                        painter: _VoltGpxTrackPainter(
                          gpsPoints: gpsPoints,
                          trackColor: AppColors.gpxTrack,
                        ),
                      ),
                    ),
                    // Dezente Start-/Ziel-Legende auf dem dunklen Canvas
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
                              decoration: const BoxDecoration(
                                color: AppColors.errorDark,
                                shape: BoxShape.circle,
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
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Zeichnet die normierte GPX-Strecke strikt in Logo-Volt (`#CDFB17`) auf dunklem Canvas.
class _VoltGpxTrackPainter extends CustomPainter {
  final List<ActivityStreamPoint> gpsPoints;
  final Color trackColor;

  const _VoltGpxTrackPainter({
    required this.gpsPoints,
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

    const padding = 24.0;
    final drawW = math.max(1.0, size.width - padding * 2);
    final drawH = math.max(1.0, size.height - padding * 2);
    final spanLng = math.max(1e-6, maxLng - minLng);
    final spanLat = math.max(1e-6, maxLat - minLat);

    // Seitenverhältnis wahren, damit die Strecke nicht verzerrt wird
    final scale = math.min(drawW / spanLng, drawH / spanLat);
    final offsetX = (size.width - spanLng * scale) / 2.0;
    final offsetY = (size.height - spanLat * scale) / 2.0;

    Offset project(ActivityStreamPoint pt) {
      final x = offsetX + (pt.lng! - minLng) * scale;
      final y = offsetY + (maxLat - pt.lat!) * scale;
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
    final first = project(gpsPoints.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < gpsPoints.length; i++) {
      final pt = project(gpsPoints[i]);
      path.lineTo(pt.dx, pt.dy);
    }

    // Sanfter Schein + scharfe Logo-Volt-Polylinie (#CDFB17)
    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Start- (Grün) und Ziel-Marker (Rot)
    final last = project(gpsPoints.last);
    canvas.drawCircle(first, 5.5, Paint()..color = AppColors.successDark);
    canvas.drawCircle(
      first,
      5.5,
      Paint()
        ..color = AppColors.darkBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(last, 5.5, Paint()..color = AppColors.errorDark);
    canvas.drawCircle(
      last,
      5.5,
      Paint()
        ..color = AppColors.darkBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _VoltGpxTrackPainter oldDelegate) {
    return oldDelegate.gpsPoints != gpsPoints ||
        oldDelegate.trackColor != trackColor;
  }
}
