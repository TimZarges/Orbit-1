/// Datei-Header: `lib/features/activities/widgets/activity_gpx_or_pictogram_badge.dart`
/// Zweck: Wiederverwendbare COROS-inspirierte rechte Kachel-Vorschau für absolvierte
/// Trainingseinheiten (Chat, Heute, Kalender, Auswahl-Listen):
/// - Besitzt die Aktivität aufgezeichnete GPX-Koordinaten (`gpxPreviewPoints.length >= 2`),
///   wird eine **freigestellte GPX-Spur** (ohne Kachel-Box oder Kartenhintergrund) in
///   **Logo-Volt (`#CDFB17`)** mit dunkler Kontrast-Umrandung sowie Start-/Ziel-Punkt
///   gezeichnet (einzige erlaubte Volt-Nutzung im Light Mode gemäß `COLOR_SYSTEM_V1.md`).
/// - Besitzt die Aktivität keine GPX-Daten (Indoor, Rolle, Laufband, Becken, Kraft),
///   erscheint an exakt derselben Position ein ruhiges **Sportart-Piktogramm**.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`),
/// nutzt `RepaintBoundary` für flüssiges 120-Hz-Scrolling.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../onboarding/widgets/triathlon_combined_icon.dart';
import '../models/activity.dart';

/// Freigestellte GPX-Spur (wie bei COROS) oder Sportart-Piktogramm auf der rechten Kachelseite.
///
/// Was: Rendert bei vorhandenen GPS-Punkten eine gestochen scharfe, freigestellte
/// Routen-Silhouette mit Start-/Ziel-Markierung; ohne GPS ein passendes Sport-Piktogramm.
/// Warum: Ermöglicht sofortige visuelle Erkennung der Trainingseinheit auf einen Blick
/// in Chat-Nachrichten, Heute-Karten, Kalender-Kacheln und Auswahl-Sheets.
class ActivityGpxOrPictogramBadge extends StatelessWidget {
  /// Sportart der Aktivität (`BIKE`, `RUN`, `SWIM`, `TRIATHLON`, `STRENGTH`, `OTHER`).
  final String sport;

  /// Optionale reduzierte GPX-Vorschaupunkte (`>= 2` Punkte -> freigestellte GPX-Spur).
  final List<GpxPreviewPoint>? gpxPreviewPoints;

  /// Breite der rechten Vorschaufläche in logischen Pixeln.
  final double width;

  /// Höhe der rechten Vorschaufläche in logischen Pixeln.
  final double height;

  /// Optionaler eindeutiger Suffix für deterministische Widget-Test-Keys.
  final String? keySuffix;

  /// Erstellt ein [ActivityGpxOrPictogramBadge].
  const ActivityGpxOrPictogramBadge({
    super.key,
    required this.sport,
    required this.gpxPreviewPoints,
    this.width = 76,
    this.height = 58,
    this.keySuffix,
  });

  /// Prüft, ob eine gültige GPX-Strecke (`>= 2` Punkte) gerendert werden kann.
  bool get hasGpxTrack =>
      gpxPreviewPoints != null && gpxPreviewPoints!.length >= 2;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final suffix = keySuffix != null ? '_$keySuffix' : '';

    if (hasGpxTrack) {
      // Freigestellte GPX-Spur ohne Box-Rahmen oder Kartenhintergrund (COROS-Stil)
      return SizedBox(
        key: Key('activity_gpx_silhouette$suffix'),
        width: width,
        height: height,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(width, height),
            painter: _FreestandingGpxTrackPainter(
              points: gpxPreviewPoints!,
              trackColor: AppColors.gpxTrack,
              haloColor: isDark ? AppColors.darkBackground : AppColors.navy,
            ),
          ),
        ),
      );
    }

    // Fallback ohne GPX: Ruhiges, klar erkennbares Sportart-Piktogramm
    final sportColor = AppColors.resolveSportColor(sport, isDark: isDark);
    return Container(
      key: Key('activity_sport_pictogram$suffix'),
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: sportColor.withValues(alpha: isDark ? 0.14 : 0.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _buildSportPictogram(sport, color: sportColor),
    );
  }

  /// Liefert ein klares Sportart-Piktogramm passend zur Aktivitätsart.
  Widget _buildSportPictogram(String sport, {required Color color}) {
    switch (sport.toUpperCase()) {
      case 'TRIATHLON':
      case 'MULTISPORT':
        return TriathlonCombinedIcon(color: color, size: 30);
      case 'BIKE':
      case 'CYCLING':
        return Icon(Icons.directions_bike_rounded, color: color, size: 30);
      case 'RUN':
      case 'RUNNING':
        return Icon(Icons.directions_run_rounded, color: color, size: 30);
      case 'SWIM':
      case 'SWIMMING':
        return Icon(Icons.pool_rounded, color: color, size: 30);
      case 'STRENGTH':
      case 'GYM':
        return Icon(Icons.fitness_center_rounded, color: color, size: 28);
      default:
        return Icon(Icons.sports_rounded, color: color, size: 28);
    }
  }
}

/// CustomPainter für eine gestochen scharfe, freigestellte GPX-Silhouette im COROS-Stil.
///
/// Was: Projiziert `lat`/`lng` mit Breitengrad-Kosinus-Korrektur seitenverhältnistreu
/// in die verfügbare Zeichenfläche und zeichnet die Strecke in Logo-Volt (`#CDFB17`)
/// mit dunklem Kontrast-Halo sowie Start- (grün) und Ziel-Punkt.
/// Warum: Hoher Kontrast auf hellen wie dunklen Kacheln ohne visuellen Kartenballast.
class _FreestandingGpxTrackPainter extends CustomPainter {
  /// Geografische Vorschaupunkte (`>= 2`).
  final List<GpxPreviewPoint> points;

  /// Hauptfarbe der GPX-Spur (`AppColors.gpxTrack` / `#CDFB17`).
  final Color trackColor;

  /// Dunkle Kontrast-Umrandung für scharfe Lesbarkeit auf hellem & dunklem Grund.
  final Color haloColor;

  /// Erstellt den [_FreestandingGpxTrackPainter].
  const _FreestandingGpxTrackPainter({
    required this.points,
    required this.trackColor,
    required this.haloColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;

    double minLat = points.first.lat;
    double maxLat = points.first.lat;
    double minLng = points.first.lng;
    double maxLng = points.first.lng;

    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }

    // Längengrad-Korrektur (cos(avgLat)), damit Ost-West-Strecken nicht verzerrt werden
    final avgLatRad = ((minLat + maxLat) / 2.0) * math.pi / 180.0;
    final cosLat = math.cos(avgLatRad).abs().clamp(0.2, 1.0);

    final spanX = math.max((maxLng - minLng) * cosLat, 1e-6);
    final spanY = math.max(maxLat - minLat, 1e-6);

    const padding = 6.0;
    final drawW = math.max(4.0, size.width - padding * 2);
    final drawH = math.max(4.0, size.height - padding * 2);
    final scale = math.min(drawW / spanX, drawH / spanY);

    final usedW = spanX * scale;
    final usedH = spanY * scale;
    final offsetX = padding + (drawW - usedW) / 2.0;
    final offsetY = padding + (drawH - usedH) / 2.0;

    final path = Path();
    Offset? startPt;
    Offset? endPt;

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final x = offsetX + ((p.lng - minLng) * cosLat) * scale;
      final y = offsetY + (maxLat - p.lat) * scale;
      final pt = Offset(x, y);
      if (i == 0) {
        startPt = pt;
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      endPt = pt;
    }

    // 1. Satter dunkler Kontrast-Halo (sorgt für Schärfe auf weißen & dunklen Kacheln)
    final haloPaint = Paint()
      ..color = haloColor.withValues(alpha: 0.88)
      ..strokeWidth = 4.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, haloPaint);

    // 2. Kern-Spur in Logo-Volt (#CDFB17)
    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, trackPaint);

    // 3. Dezente Start- (grün) und Ziel-Markierung (dunkel mit weißem Ring)
    if (startPt != null) {
      canvas.drawCircle(startPt, 3.6, Paint()..color = Colors.white);
      canvas.drawCircle(startPt, 2.5, Paint()..color = const Color(0xFF16A34A));
    }
    if (endPt != null) {
      canvas.drawCircle(endPt, 3.6, Paint()..color = Colors.white);
      canvas.drawCircle(endPt, 2.4, Paint()..color = haloColor);
    }
  }

  @override
  bool shouldRepaint(covariant _FreestandingGpxTrackPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.haloColor != haloColor;
  }
}
