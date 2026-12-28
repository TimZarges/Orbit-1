/// Datei-Header: `lib/features/analysis/widgets/weekly_load_trend_chart.dart`
/// Zweck: 8-Wochen-Belastungstrend als performantes Balkendiagramm mit Durchschnittslinie
/// und strikter `COLOR_SYSTEM_V1.md`-Unterstützung für Light & Dark Mode.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../domain/aggregates_calculator.dart';

/// 8-Wochen-Belastungstrend als performantes Balkendiagramm.
///
/// Was: Stellt die wöchentliche Trainingsbelastung (ORBIT Load) der letzten 8 Wochen
/// samt Mittelwert-Linie und Klartext-Zusammenfassung dar.
/// Warum: Nutzt dynamische `isDark`-Tokens (`AppColors.cardBg`, `AppColors.subtleSurface`,
/// `AppColors.primaryAccent`) statt hartcodierter Light-Farben.
class WeeklyLoadTrendChart extends StatelessWidget {
  /// Wöchentliche Belastungspunkte der letzten 8 Kalenderwochen.
  final List<WeeklyLoadTrendPoint> points;

  /// Verständliche Textzusammenfassung der Belastungsentwicklung.
  final String trendDescription;

  /// Erstellt den [WeeklyLoadTrendChart].
  const WeeklyLoadTrendChart({
    super.key,
    required this.points,
    required this.trendDescription,
  });

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    final maxLoad = points.map((p) => p.totalLoad).fold(0.0, max);
    final avgLoad =
        points.fold(0.0, (sum, p) => sum + p.totalLoad) / points.length;

    return Semantics(
      container: true,
      label:
          '8-Wochen-Belastungstrend: $trendDescription. Durchschnittliche Wochenbelastung: ${avgLoad.round()} Load.',
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Kopfzeile
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.show_chart, size: 20, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      '8-Wochen-Trend',
                      style: AppTypography.title.copyWith(color: primaryText),
                    ),
                  ],
                ),
                Text(
                  'Ø ${avgLoad.round()} Load',
                  style: AppTypography.label.copyWith(
                    color: secondaryText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Balkendiagramm gekapselt in RepaintBoundary
            SizedBox(
              height: 140,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, 140),
                      painter: _WeeklyTrendPainter(
                        points: points,
                        maxLoad: maxLoad > 0 ? maxLoad * 1.15 : 100.0,
                        avgLoad: avgLoad,
                        activeBarColor: accent,
                        inactiveBarColor:
                            accent.withValues(alpha: isDark ? 0.45 : 0.62),
                        primaryTextColor: primaryText,
                        secondaryTextColor: secondaryText,
                        avgLineColor: secondaryText.withValues(alpha: 0.55),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // Zugängliche Textzusammenfassung auf subtiler Sekundärfläche
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Icon(Icons.trending_up, size: 16, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trendDescription,
                      style: AppTypography.label.copyWith(
                        color: primaryText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CustomPainter für die 8 Wochenbalken samt gestrichelter Durchschnittslinie.
class _WeeklyTrendPainter extends CustomPainter {
  /// Wöchentliche Belastungsdaten.
  final List<WeeklyLoadTrendPoint> points;

  /// Obere Y-Skalierungsgrenze.
  final double maxLoad;

  /// Durchschnittlicher Wochen-Load.
  final double avgLoad;

  /// Akzentfarbe für die aktuelle Woche (`#001F47` Light / `#CDFB17` Dark).
  final Color activeBarColor;

  /// Abgestufte Balkenfarbe für vergangene Wochen.
  final Color inactiveBarColor;

  /// Primäre Textfarbe für Hervorhebungen.
  final Color primaryTextColor;

  /// Sekundäre Textfarbe für Achsenbeschriftungen.
  final Color secondaryTextColor;

  /// Farbe der gestrichelten Durchschnittslinie.
  final Color avgLineColor;

  /// Erstellt den [_WeeklyTrendPainter].
  _WeeklyTrendPainter({
    required this.points,
    required this.maxLoad,
    required this.avgLoad,
    required this.activeBarColor,
    required this.inactiveBarColor,
    required this.primaryTextColor,
    required this.secondaryTextColor,
    required this.avgLineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 24) return;

    final n = points.length;
    final chartHeight = size.height - 24; // Platz für Kalenderwochen unten
    final barWidth = (size.width / n) * 0.55;
    final step = size.width / n;

    final barPaint = Paint()
      ..color = inactiveBarColor
      ..style = PaintingStyle.fill;

    final activeBarPaint = Paint()
      ..color = activeBarColor
      ..style = PaintingStyle.fill;

    // Gestrichelte Durchschnittslinie zeichnen
    if (avgLoad > 0 && maxLoad > 0) {
      final avgY = chartHeight - (avgLoad / maxLoad) * chartHeight;
      final linePaint = Paint()
        ..color = avgLineColor
        ..strokeWidth = 1.0
        ..style = PaintingStyle.stroke;

      double x = 0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, avgY),
          Offset(min(x + 4, size.width), avgY),
          linePaint,
        );
        x += 8;
      }
    }

    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );

    for (int i = 0; i < n; i++) {
      final point = points[i];
      final isLast = i == n - 1;
      final xCenter = (i + 0.5) * step;
      final barHeight =
          maxLoad > 0 ? (point.totalLoad / maxLoad) * chartHeight : 0.0;
      final topY = chartHeight - barHeight;

      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(xCenter - (barWidth / 2), topY, barWidth, barHeight),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );

      canvas.drawRRect(rect, isLast ? activeBarPaint : barPaint);

      // Zahlenwert über dem Balken
      if (point.totalLoad > 0) {
        textPainter.text = TextSpan(
          text: point.totalLoad.round().toString(),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isLast ? FontWeight.bold : FontWeight.normal,
            color: isLast ? primaryTextColor : secondaryTextColor,
          ),
        );
        textPainter.layout();
        textPainter.paint(
          canvas,
          Offset(
            xCenter - (textPainter.width / 2),
            max(0.0, topY - textPainter.height - 2),
          ),
        );
      }

      // Kalenderwochen-Label unter dem Balken
      textPainter.text = TextSpan(
        text: isLast ? 'Aktuell' : 'W${point.weekNumber}',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: isLast ? FontWeight.bold : FontWeight.normal,
          color: isLast ? primaryTextColor : secondaryTextColor,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(xCenter - (textPainter.width / 2), chartHeight + 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyTrendPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.maxLoad != maxLoad ||
        oldDelegate.avgLoad != avgLoad ||
        oldDelegate.activeBarColor != activeBarColor ||
        oldDelegate.primaryTextColor != primaryTextColor;
  }
}
