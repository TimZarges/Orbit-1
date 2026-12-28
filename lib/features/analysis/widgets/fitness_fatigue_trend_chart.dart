/// Datei-Header: `lib/features/analysis/widgets/fitness_fatigue_trend_chart.dart`
/// Zweck: Interaktiver Performance Management Chart (PMC) nach Banister (CTL, ATL, TSB)
/// mit dynamischer `minTsb..maxTsb`-Skalierung ohne Abschneiden tiefer Trainingsblöcke,
/// 14-Tage-Projektion, Wettkampf-Flaggen, `dd.mm.yy`-Hover-Datum und strikter
/// `COLOR_SYSTEM_V1.md`-Konformität (Light & Dark Mode, kein Volt auf Hell).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../../home/models/race_goal.dart';
import '../domain/aggregates_calculator.dart';

/// Interaktiver Performance Management Chart (PMC) nach Banister.
///
/// Was: Visualisiert CTL (Fitness), ATL (Ermüdung), TSB (Form), 7-Tage-Ramp-Rate,
/// 14-Tage-Zukunftsprojektion sowie A/B/C-Wettkämpfe inkl. Taper-Zielkorridor (+10..+25 TSB).
/// Warum: Skaliert die TSB-Achse dynamisch anhand von `minTsb`..`maxTsb`, sodass auch
/// harte Belastungsblöcke (`TSB <= -40`) niemals unten abgeschnitten werden.
class FitnessFatigueTrendChart extends StatefulWidget {
  /// Tägliche historische und projizierte PMC-Datenpunkte.
  final List<FitnessFatiguePoint> points;

  /// Optionale Saisonziele / Wettkämpfe zur Darstellung von Flaggen und Taper-Korridor.
  final List<RaceGoal>? races;

  /// Erstellt den [FitnessFatigueTrendChart].
  const FitnessFatigueTrendChart({
    super.key,
    required this.points,
    this.races,
  });

  @override
  State<FitnessFatigueTrendChart> createState() =>
      _FitnessFatigueTrendChartState();
}

/// Zustandsklasse für Touch-/Scrubbing-Interaktion im PMC-Verlauf.
class _FitnessFatigueTrendChartState extends State<FitnessFatigueTrendChart> {
  /// Index des aktuell per Tap/Drag inspizierten Tages (`null` = neuester historischer Tag).
  int? _hoverIndex;

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final errorColor = AppColors.statusError(isDark: isDark);
    final warningColor = AppColors.statusWarning(isDark: isDark);
    final successColor = AppColors.statusSuccess(isDark: isDark);

    // Heutiger bzw. aktuellster historischer Punkt (vor der Projektion)
    final historicalPoints =
        widget.points.where((p) => !p.isProjection).toList();
    final latestHistorical = historicalPoints.isNotEmpty
        ? historicalPoints.last
        : widget.points.first;

    // 7-Tage-Ramp-Rate berechnen (CTL heute - CTL vor 7 Tagen)
    double rampRate = 0.0;
    if (historicalPoints.length >= 8) {
      final ctlToday = latestHistorical.ctl;
      final ctlWeekAgo = historicalPoints[historicalPoints.length - 8].ctl;
      rampRate = ctlToday - ctlWeekAgo;
    } else if (historicalPoints.length > 1) {
      rampRate = latestHistorical.ctl - historicalPoints.first.ctl;
    }

    final isOverload = rampRate > 7.0;
    final rampBadgeColor = isOverload
        ? errorColor
        : (rampRate > 5.0 ? warningColor : successColor);

    // Aktiver Punkt für HUD (Hover oder neuester historischer Wert)
    final activeIndex = _hoverIndex ??
        (historicalPoints.isNotEmpty ? historicalPoints.length - 1 : 0);
    final activePoint =
        widget.points[activeIndex.clamp(0, widget.points.length - 1)];

    // Eventuell am aktiven Tag anstehendes Rennen finden
    RaceGoal? activeRace;
    if (widget.races != null && widget.races!.isNotEmpty) {
      for (final r in widget.races!) {
        if (r.date == activePoint.date) {
          activeRace = r;
          break;
        }
      }
    }

    final maxVal = widget.points.map((p) => max(p.ctl, p.atl)).fold(0.0, max);
    final minTsb = widget.points.map((p) => p.tsb).fold(0.0, min);
    final maxTsb = widget.points.map((p) => p.tsb).fold(0.0, max);

    final ctlColor =
        isDark ? AppColors.sportTriathlonDark : AppColors.sportTriathlonLight;
    final atlColor =
        isDark ? AppColors.sportBikeDark : AppColors.sportBikeLight;
    final tsbColor = successColor;

    final semanticDesc =
        'PMC-Verlauf: Fitness (CTL) bei ${latestHistorical.ctl.round()}, '
        'Ermüdung (ATL) bei ${latestHistorical.atl.round()}, '
        'Form (TSB) bei ${latestHistorical.tsb.round()}, '
        '7-Tage-Ramp-Rate: ${rampRate >= 0 ? "+" : ""}${rampRate.toStringAsFixed(1)} Load/Woche.';

    return Semantics(
      container: true,
      label: semanticDesc,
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
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.show_chart, size: 20, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Performance Management (PMC)',
                          style: AppTypography.title.copyWith(color: primaryText),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Ramp-Rate Badge
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: rampBadgeColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: rampBadgeColor),
                  ),
                  child: Text(
                    'Ramp-Rate: ${rampRate >= 0 ? "+" : ""}${rampRate.toStringAsFixed(1)}/Wo',
                    style: TextStyle(
                      color: rampBadgeColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Überlastungswarnung bei Ramp-Rate > 7
            if (isOverload) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: errorColor.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: errorColor.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: errorColor,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Überlastungswarnung: Wöchentlicher Fitness-Zuwachs > 7 Load/Woche erhöht das Verletzungsrisiko.',
                        style: TextStyle(
                          color: primaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Legende & Hover-Werte
            Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceAround,
              children: [
                _LegendItem(
                  color: ctlColor,
                  textColor: primaryText,
                  label: 'Fitness (CTL) ${activePoint.ctl.round()}',
                ),
                _LegendItem(
                  color: atlColor,
                  textColor: primaryText,
                  label: 'Ermüdung (ATL) ${activePoint.atl.round()}',
                ),
                _LegendItem(
                  color: tsbColor,
                  textColor: primaryText,
                  label:
                      'Form (TSB) ${activePoint.tsb >= 0 ? "+" : ""}${activePoint.tsb.round()}',
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Chart mit Gesten-Erkennung und RepaintBoundary
            SizedBox(
              height: 160,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    onHorizontalDragUpdate: (d) {
                      final frac = (d.localPosition.dx / constraints.maxWidth)
                          .clamp(0.0, 1.0);
                      final idx = (frac * (widget.points.length - 1)).round();
                      setState(() => _hoverIndex = idx);
                    },
                    onHorizontalDragEnd: (_) =>
                        setState(() => _hoverIndex = null),
                    onTapDown: (d) {
                      final frac = (d.localPosition.dx / constraints.maxWidth)
                          .clamp(0.0, 1.0);
                      final idx = (frac * (widget.points.length - 1)).round();
                      setState(() => _hoverIndex = idx);
                    },
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(constraints.maxWidth, 160),
                        painter: _FitnessFatiguePainter(
                          points: widget.points,
                          races: widget.races,
                          maxVal: maxVal > 0 ? maxVal * 1.15 : 100.0,
                          minTsb: minTsb,
                          maxTsb: maxTsb,
                          hoverIndex: _hoverIndex,
                          isDark: isDark,
                          ctlColor: ctlColor,
                          atlColor: atlColor,
                          tsbPosColor: tsbColor,
                          tsbNegColor: errorColor,
                          accentColor: accent,
                          primaryTextColor: primaryText,
                          borderColor: borderColor,
                          subtleBgColor: AppColors.subtleSurface(isDark: isDark),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),

            // Projektions-Hinweis & Wettkampf-Info mit Hover-Datum im Format dd.mm.yy
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    activeRace != null
                        ? '🏁 ${activeRace.title} (${activeRace.priority}-Rennen, Taper-Ziel: +10..+25 TSB)'
                        : 'Gestrichelte Linie = 14-Tage-Projektion aus geplanten Workouts',
                    style: TextStyle(
                      color: activeRace != null ? primaryText : secondaryText,
                      fontSize: 11.5,
                      fontWeight: activeRace != null
                          ? FontWeight.bold
                          : FontWeight.normal,
                      fontStyle: activeRace != null
                          ? FontStyle.normal
                          : FontStyle.italic,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_hoverIndex != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    '${CountryDateTimeFormatter.formatDateString(activePoint.date)}'
                    '${activePoint.isProjection ? " (Prognose)" : ""}',
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Einzelnes Legenden-Element für CTL, ATL und TSB.
class _LegendItem extends StatelessWidget {
  /// Linien- bzw. Indikatorfarbe der Kennzahl.
  final Color color;

  /// Theme-abhängige Textfarbe.
  final Color textColor;

  /// Beschriftung inkl. aktuellem Zahlenwert.
  final String label;

  /// Erstellt ein [_LegendItem].
  const _LegendItem({
    required this.color,
    required this.textColor,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.label.copyWith(
            fontWeight: FontWeight.bold,
            color: textColor,
            fontSize: 11.5,
          ),
        ),
      ],
    );
  }
}

/// CustomPainter für CTL-, ATL- und dynamisch skalierte TSB-Kurven samt Wettkampf-Flaggen.
class _FitnessFatiguePainter extends CustomPainter {
  /// Alle historischen und projizierten Tagespunkte.
  final List<FitnessFatiguePoint> points;

  /// Optionale Wettkampf-Termine.
  final List<RaceGoal>? races;

  /// Maximalwert für die obere CTL/ATL-Skalierung.
  final double maxVal;

  /// Minimaler beobachteter TSB-Wert (z. B. `-45.0` in intensiven Blöcken).
  final double minTsb;

  /// Maximaler beobachteter TSB-Wert (z. B. `+25.0` im Tapering).
  final double maxTsb;

  /// Optionaler aktiver Hover-/Scrub-Index.
  final int? hoverIndex;

  /// Gibt an, ob der Dark Mode aktiv ist.
  final bool isDark;

  /// Farbe für CTL (Fitness).
  final Color ctlColor;

  /// Farbe für ATL (Ermüdung).
  final Color atlColor;

  /// Farbe für positiven TSB (Frische).
  final Color tsbPosColor;

  /// Farbe für negativen TSB (Belastungsblock).
  final Color tsbNegColor;

  /// Primärer Marken-Akzent (`#001F47` Light / `#CDFB17` Dark) für A-Wettkämpfe.
  final Color accentColor;

  /// Primäre Text- und Cursor-Farbe.
  final Color primaryTextColor;

  /// Rahmen- und Nulllinienfarbe.
  final Color borderColor;

  /// Dezente Hintergrundfarbe für C-Wettkampf-Badges.
  final Color subtleBgColor;

  /// Erstellt den [_FitnessFatiguePainter].
  _FitnessFatiguePainter({
    required this.points,
    this.races,
    required this.maxVal,
    required this.minTsb,
    required this.maxTsb,
    this.hoverIndex,
    required this.isDark,
    required this.ctlColor,
    required this.atlColor,
    required this.tsbPosColor,
    required this.tsbNegColor,
    required this.accentColor,
    required this.primaryTextColor,
    required this.borderColor,
    required this.subtleBgColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;

    final n = points.length;
    final w = size.width;
    final h = size.height;

    // Dynamische TSB-Skalierung mit minTsb..maxTsb:
    // Berücksichtigt mindestens [-25..+25] (inkl. Taper-Zielkorridor +10..+25),
    // wächst aber bei tiefen Trainingsblöcken (z. B. TSB = -45 oder -65) proportional mit,
    // sodass NIEMALS Werte am unteren oder oberen Rand abgeschnitten werden.
    const topMargin = 20.0; // Platz für A/B/C-Rennflaggen (y = 2..18)
    const bottomMargin = 6.0;
    final posSpan = max(25.0, maxTsb);
    final negSpan = max(25.0, -minTsb);
    final zeroRatio =
        (0.45 + 0.35 * (posSpan / (posSpan + negSpan))).clamp(0.55, 0.74);
    final zeroY = h * zeroRatio;
    final availAbove = max(16.0, zeroY - topMargin);
    final availBelow = max(16.0, (h - bottomMargin) - zeroY);
    final pxPerTsb = min(availAbove / posSpan, availBelow / negSpan);

    double mapTsbY(double tsb) =>
        (zeroY - (tsb * pxPerTsb)).clamp(2.0, h - 2.0);

    final zeroPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(0, zeroY), Offset(w, zeroY), zeroPaint);

    final stepX = w / (n - 1);

    // 1. TSB-Fläche zur Nulllinie (Grün über 0, Rot unter 0)
    for (int i = 0; i < n - 1; i++) {
      final p1 = points[i];
      final p2 = points[i + 1];
      final x1 = i * stepX;
      final x2 = (i + 1) * stepX;
      final y1 = mapTsbY(p1.tsb);
      final y2 = mapTsbY(p2.tsb);

      final tsbAreaPath = Path()
        ..moveTo(x1, zeroY)
        ..lineTo(x1, y1)
        ..lineTo(x2, y2)
        ..lineTo(x2, zeroY)
        ..close();

      final avgTsb = (p1.tsb + p2.tsb) / 2.0;
      final areaPaint = Paint()
        ..color = avgTsb >= 0
            ? tsbPosColor.withValues(alpha: p1.isProjection ? 0.08 : 0.20)
            : tsbNegColor.withValues(alpha: p1.isProjection ? 0.06 : 0.15)
        ..style = PaintingStyle.fill;
      canvas.drawPath(tsbAreaPath, areaPaint);
    }

    // 2. Linienpfade für historisch (durchgezogen) vs. projiziert (gestrichelt)
    _drawMetricLine(
      canvas: canvas,
      stepX: stepX,
      h: h,
      color: tsbPosColor,
      strokeWidth: 2.0,
      scaleY: (p) => mapTsbY(p.tsb),
    );

    _drawMetricLine(
      canvas: canvas,
      stepX: stepX,
      h: h,
      color: atlColor,
      strokeWidth: 2.0,
      scaleY: (p) => zeroY - (p.atl / maxVal) * (zeroY - topMargin),
    );

    _drawMetricLine(
      canvas: canvas,
      stepX: stepX,
      h: h,
      color: ctlColor,
      strokeWidth: 2.5,
      scaleY: (p) => zeroY - (p.ctl / maxVal) * (zeroY - topMargin),
    );

    // 3. Markierung "Heute" (Übergang zu Projektion)
    final projectionIndex = points.indexWhere((p) => p.isProjection);
    if (projectionIndex > 0) {
      final projX = projectionIndex * stepX;
      final todayPaint = Paint()
        ..color = primaryTextColor.withValues(alpha: 0.35)
        ..strokeWidth = 1.0;
      _drawDashedLine(canvas, Offset(projX, 0), Offset(projX, h), todayPaint);
    }

    // 3.5 Wettkampf-Flaggen (A-, B-, C-Rennen; strikt ohne Volt im Light Mode!)
    if (races != null && races!.isNotEmpty) {
      for (final race in races!) {
        final raceIdx = points.indexWhere((p) => p.date == race.date);
        if (raceIdx >= 0) {
          final raceX = raceIdx * stepX;
          final isA = race.isARace;
          final isB = race.isBRace;

          final flagColor = isA
              ? accentColor
              : (isB ? ctlColor : subtleBgColor);
          final flagTextColor = isA
              ? (isDark ? AppColors.navy : AppColors.white)
              : (isB
                  ? (isDark ? AppColors.navy : AppColors.white)
                  : primaryTextColor);
          final letter = race.priority.toUpperCase();

          // Taper-Zielkorridor für A- und B-Wettkämpfe (TSB +10 bis +25)
          if (isA || isB) {
            final yTaperTop = mapTsbY(25.0);
            final yTaperBottom = mapTsbY(10.0);
            final corridorRect = Rect.fromLTRB(
              raceX - 10,
              yTaperTop,
              raceX + 10,
              yTaperBottom,
            );
            final corridorPaint = Paint()
              ..color = flagColor.withValues(alpha: isA ? 0.25 : 0.18)
              ..style = PaintingStyle.fill;
            canvas.drawRRect(
              RRect.fromRectAndRadius(corridorRect, const Radius.circular(4)),
              corridorPaint,
            );
          }

          // Vertikale gestrichelte Fahnenstange
          final polePaint = Paint()
            ..color = isA ? accentColor : (isB ? ctlColor : borderColor)
            ..strokeWidth = isA ? 1.5 : 1.0;
          _drawDashedLine(
            canvas,
            Offset(raceX, 18),
            Offset(raceX, h),
            polePaint,
          );

          // Flaggen-Badge am oberen Rand (y = 2 bis 18)
          final badgeRect = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(raceX, 10), width: 18, height: 16),
            const Radius.circular(3),
          );

          final badgePaint = Paint()
            ..color = flagColor
            ..style = PaintingStyle.fill;
          canvas.drawRRect(badgeRect, badgePaint);

          if (!isA && !isB) {
            final badgeBorderPaint = Paint()
              ..color = borderColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0;
            canvas.drawRRect(badgeRect, badgeBorderPaint);
          }

          final textPainter = TextPainter(
            text: TextSpan(
              text: letter,
              style: TextStyle(
                color: flagTextColor,
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();

          textPainter.paint(
            canvas,
            Offset(
              raceX - (textPainter.width / 2),
              10 - (textPainter.height / 2),
            ),
          );
        }
      }
    }

    // 4. Hover-Indikatorlinie
    if (hoverIndex != null && hoverIndex! < n) {
      final hx = hoverIndex! * stepX;
      final hoverPaint = Paint()
        ..color = primaryTextColor
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(hx, 0), Offset(hx, h), hoverPaint);
    }
  }

  /// Zeichnet eine Metrik-Kurve getrennt nach historischem Pfad und gestrichelter Projektion.
  void _drawMetricLine({
    required Canvas canvas,
    required double stepX,
    required double h,
    required Color color,
    required double strokeWidth,
    required double Function(FitnessFatiguePoint) scaleY,
  }) {
    final solidPath = Path();
    final dashedPath = Path();

    bool solidStarted = false;
    bool dashedStarted = false;

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final x = i * stepX;
      final y = scaleY(p).clamp(2.0, h - 2.0);

      if (!p.isProjection) {
        if (!solidStarted) {
          solidPath.moveTo(x, y);
          solidStarted = true;
        } else {
          solidPath.lineTo(x, y);
        }
      } else {
        if (!dashedStarted && i > 0) {
          final prevX = (i - 1) * stepX;
          final prevY = scaleY(points[i - 1]).clamp(2.0, h - 2.0);
          dashedPath.moveTo(prevX, prevY);
          dashedPath.lineTo(x, y);
          dashedStarted = true;
        } else if (!dashedStarted) {
          dashedPath.moveTo(x, y);
          dashedStarted = true;
        } else {
          dashedPath.lineTo(x, y);
        }
      }
    }

    final solidPaint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    canvas.drawPath(solidPath, solidPaint);

    if (dashedStarted) {
      final dashPaint = Paint()
        ..color = color.withValues(alpha: 0.8)
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke;
      _drawDashedPath(canvas, dashedPath, dashPaint);
    }
  }

  /// Zeichnet eine gerade gestrichelte Hilfslinie zwischen [p1] und [p2].
  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const dashLength = 4.0;
    const spaceLength = 3.0;
    final totalDistance = (p2 - p1).distance;
    if (totalDistance <= 0) return;
    final unitVector = (p2 - p1) / totalDistance;

    double current = 0.0;
    while (current < totalDistance) {
      final start = p1 + unitVector * current;
      final end = p1 + unitVector * min(current + dashLength, totalDistance);
      canvas.drawLine(start, end, paint);
      current += dashLength + spaceLength;
    }
  }

  /// Zeichnet einen beliebigen [Path] gestrichelt für die 14-Tage-Projektion.
  void _drawDashedPath(Canvas canvas, Path path, Paint paint) {
    final metrics = path.computeMetrics();
    const dashLength = 5.0;
    const spaceLength = 3.5;

    for (final metric in metrics) {
      double distance = 0.0;
      while (distance < metric.length) {
        final extractLength = min(dashLength, metric.length - distance);
        final extracted =
            metric.extractPath(distance, distance + extractLength);
        canvas.drawPath(extracted, paint);
        distance += dashLength + spaceLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FitnessFatiguePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.hoverIndex != hoverIndex ||
        oldDelegate.maxVal != maxVal ||
        oldDelegate.minTsb != minTsb ||
        oldDelegate.maxTsb != maxTsb ||
        oldDelegate.isDark != isDark ||
        oldDelegate.races != races;
  }
}
