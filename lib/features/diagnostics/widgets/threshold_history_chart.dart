/// Datei-Header: `lib/features/diagnostics/widgets/threshold_history_chart.dart`
/// Zweck: Historisches Verlaufsdiagramm für physiologische Schwellenwerte (FTP, LTHR,
/// Lauf-Schwellenpace und Schwimm-CSS) mit Y-Achsen-Invertierung für Pace/CSS
/// (schneller = höher im Chart), `dd.mm.yy`-Datumsformatierung und strikter
/// `COLOR_SYSTEM_V1.md`-Farbtreue in Light & Dark Mode.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/diagnostics/widgets/`).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../models/threshold_entry.dart';
import '../models/threshold_proposal.dart';

/// Diagramm zur Darstellung des Schwellenwert-Verlaufs über die Zeit.
///
/// Was: Visualisiert chronologische Schwellenwerte inkl. Min-/Max-Y-Achsenbeschriftung mit Einheit.
/// Warum: Invertiert für `ThresholdType.thresholdPace` und `ThresholdType.css` die Y-Achse,
/// damit eine sportliche Leistungssteigerung (kleinere Sekundenzahl pro km bzw. 100 m)
/// intuitiv nach oben verläuft, und verzichtet im Light Mode strikt auf `AppColors.volt`.
class ThresholdHistoryChart extends StatelessWidget {
  /// Chronologische Liste aller Schwellenwert-Einträge des Athleten.
  final List<ThresholdEntry> entries;

  /// Aktuell ausgewählter Schwellenwert-Typ (`ftp`, `lthr`, `thresholdPace`, `css`).
  final ThresholdType type;

  /// Erstellt ein [ThresholdHistoryChart].
  const ThresholdHistoryChart({
    super.key,
    required this.entries,
    required this.type,
  });

  /// Gibt an, ob kleinere Zahlenwerte sportlich schneller/besser sind (Pace & CSS).
  bool get _isInvertedPace =>
      type == ThresholdType.thresholdPace || type == ThresholdType.css;

  /// Formatiert einen numerischen Schwellenwert passend zum [ThresholdType] inkl. Einheit.
  static String _formatValueWithUnit(double val, ThresholdType type) {
    switch (type) {
      case ThresholdType.ftp:
        return '${val.round()} W';
      case ThresholdType.lthr:
        return '${val.round()} bpm';
      case ThresholdType.thresholdPace:
        return '${_formatSecondsMmSs(val)} /km';
      case ThresholdType.css:
        return '${_formatSecondsMmSs(val)} /100m';
    }
  }

  /// Formatiert Sekunden in das Format `m:ss`.
  static String _formatSecondsMmSs(double seconds) {
    final totalSec = math.max(0, seconds.round());
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    // Relevante, positive Datenpunkte für den gewählten Schwellenwert extrahieren
    final validPoints = <_HistoryPoint>[];
    for (final entry in entries) {
      double? val;
      switch (type) {
        case ThresholdType.ftp:
          val = entry.ftpW;
          break;
        case ThresholdType.lthr:
          val = entry.thresholdHrBpm;
          break;
        case ThresholdType.thresholdPace:
          val = entry.runThresholdPaceSecPerKm;
          break;
        case ThresholdType.css:
          val = entry.swimCssSecPer100m;
          break;
      }

      if (val != null && val > 0) {
        validPoints.add(_HistoryPoint(date: entry.effectiveFrom, value: val));
      }
    }

    if (validPoints.isEmpty) {
      return Container(
        height: 160,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          'Noch keine historischen Daten für diesen Schwellenwert erfasst.',
          textAlign: TextAlign.center,
          style: AppTypography.label.copyWith(color: secondaryText),
        ),
      );
    }

    // Reales Minimum und Maximum ermitteln
    double minVal = validPoints.first.value;
    double maxVal = validPoints.first.value;
    for (final p in validPoints) {
      if (p.value < minVal) minVal = p.value;
      if (p.value > maxVal) maxVal = p.value;
    }

    // Sanfter Puffer oben und unten für saubere Darstellung am Rand
    final yRange = (maxVal - minVal).abs();
    final defaultPad = type == ThresholdType.css ? 4.0 : 10.0;
    final paddingY = yRange == 0 ? defaultPad : yRange * 0.2;
    final minY = math.max(1.0, minVal - paddingY);
    final maxY = maxVal + paddingY;

    // Bei Pace/CSS steht der schnellere (kleinere) Wert oben und der langsamere (größere) unten
    final isInverted = _isInvertedPace;
    final topAxisLabel =
        _formatValueWithUnit(isInverted ? minVal : maxVal, type);
    final bottomAxisLabel =
        _formatValueWithUnit(isInverted ? maxVal : minVal, type);

    // Datum strikt als dd.mm.yy formatieren
    final firstDateFormatted =
        CountryDateTimeFormatter.formatDateString(validPoints.first.date);
    final lastDateFormatted =
        CountryDateTimeFormatter.formatDateString(validPoints.last.date);

    return Container(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Entwicklung',
                style: AppTypography.title.copyWith(
                  fontSize: 15,
                  color: primaryText,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                validPoints.length == 1
                    ? '1 Eintrag'
                    : '${validPoints.length} Einträge',
                style: AppTypography.label.copyWith(color: secondaryText),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 160,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Y-Achsen-Labels (Oben / Unten mit Einheit)
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      topAxisLabel,
                      style: AppTypography.label.copyWith(
                        fontSize: 11.5,
                        color: secondaryText,
                      ),
                    ),
                    if (validPoints.length > 1 && topAxisLabel != bottomAxisLabel)
                      Text(
                        bottomAxisLabel,
                        style: AppTypography.label.copyWith(
                          fontSize: 11.5,
                          color: secondaryText,
                        ),
                      )
                    else
                      const SizedBox(height: 12),
                  ],
                ),
                const SizedBox(width: 10),
                // Verlaufslinie
                Expanded(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(double.infinity, 160),
                      painter: _HistoryChartPainter(
                        points: validPoints,
                        minY: minY,
                        maxY: maxY,
                        isInverted: isInverted,
                        accentColor: accent,
                        pointInnerBorderColor: cardBg,
                        gridColor: borderColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Datumsanzeige in dd.mm.yy (bei nur 1 Punkt zentriert ohne Dopplung)
          if (validPoints.length == 1)
            Align(
              alignment: Alignment.center,
              child: Text(
                firstDateFormatted,
                style: AppTypography.label.copyWith(
                  fontSize: 11.5,
                  color: secondaryText,
                ),
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  firstDateFormatted,
                  style: AppTypography.label.copyWith(
                    fontSize: 11.5,
                    color: secondaryText,
                  ),
                ),
                Text(
                  lastDateFormatted,
                  style: AppTypography.label.copyWith(
                    fontSize: 11.5,
                    color: secondaryText,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Interner Datenpunkt für die historische Schwellenwert-Kurve.
class _HistoryPoint {
  /// Gültigkeitsdatum (`yyyy-MM-dd` oder ISO-String).
  final String date;

  /// Numerischer Schwellenwert in Basiseinheit (`W`, `bpm`, `s/km`, `s/100m`).
  final double value;

  /// Erstellt einen [_HistoryPoint].
  const _HistoryPoint({required this.date, required this.value});
}

/// CustomPainter für den Schwellenwert-Verlauf mit optionaler Y-Achsen-Invertierung.
class _HistoryChartPainter extends CustomPainter {
  /// Zu zeichnende historische Stützpunkte.
  final List<_HistoryPoint> points;

  /// Untere Y-Skalengrenze inkl. Puffer.
  final double minY;

  /// Obere Y-Skalengrenze inkl. Puffer.
  final double maxY;

  /// `true` bei Pace/CSS, sodass kleinere Sekundenwerte weiter oben liegen.
  final bool isInverted;

  /// Theme-konforme Akzentfarbe (`#001F47` im Light Mode, `#CDFB17` im Dark Mode).
  final Color accentColor;

  /// Kontrastfarbe für die Punkt-Umrandung (Kartenhintergrund).
  final Color pointInnerBorderColor;

  /// Dezente Hilfslinienfarbe.
  final Color gridColor;

  /// Erstellt den [_HistoryChartPainter].
  const _HistoryChartPainter({
    required this.points,
    required this.minY,
    required this.maxY,
    required this.isInverted,
    required this.accentColor,
    required this.pointInnerBorderColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 0) return;

    final linePaint = Paint()
      ..color = accentColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    final pointPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    final pointBorderPaint = Paint()
      ..color = pointInnerBorderColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    // Vier horizontale Hilfslinien zeichnen
    for (int i = 0; i <= 3; i++) {
      final y = size.height * (i / 3.0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final xStep = points.length > 1 ? size.width / (points.length - 1) : 0.0;
    final spanY = (maxY - minY) == 0 ? 1.0 : (maxY - minY);
    final path = Path();
    final pointOffsets = <Offset>[];

    for (int i = 0; i < points.length; i++) {
      final x = points.length == 1 ? size.width / 2 : i * xStep;
      final ratio = (points[i].value - minY) / spanY;
      // Bei Pace/CSS invertieren: kleinerer Sekundenwert -> normalizedY nahe 1.0 -> oben (y nahe 0)
      final normalizedY = isInverted ? (1.0 - ratio) : ratio;
      final y = size.height - (normalizedY * size.height);
      final offset = Offset(x, y.clamp(8.0, size.height - 8.0));
      pointOffsets.add(offset);

      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }

    if (pointOffsets.length > 1) {
      canvas.drawPath(path, linePaint);
    }

    // Datenpunkte hervorheben
    for (final offset in pointOffsets) {
      canvas.drawCircle(offset, 5, pointPaint);
      canvas.drawCircle(offset, 5, pointBorderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _HistoryChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.minY != minY ||
        oldDelegate.maxY != maxY ||
        oldDelegate.isInverted != isInverted ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.gridColor != gridColor;
  }
}
