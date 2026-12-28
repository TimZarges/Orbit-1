/// Datei-Header: `lib/features/workout_builder/widgets/workout_profile_chart.dart`
/// Zweck: Grafische Live-Profilansicht eines strukturierten Workouts mit kontinuierlicher
/// Intensitäts-Höhenskalierung (bis 220 % FTP / vVO2max für Sprints), Trapez-Rampen und
/// garantierter 100-%-Breitenanpassung ohne Rechts-Abschneiden bei 50+ Mikro-Intervallen.
/// Farben strikt gemäß `docs/design/COLOR_SYSTEM_V1.md` (Zonenfarben `Z1–Z7`, keine Markenfarben).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../domain/workout_calculator.dart';
import '../models/workout_builder_models.dart';

/// Flaches Segment für die kontinuierliche und proportionale Balken-/Trapez-Darstellung.
class _VisualSegment {
  /// Geschätzte oder exakte Dauer des Blocks in Sekunden.
  final int durationSec;

  /// Zugeordnete Trainingszone (`1` bis `7`) für die semantische Zonenfarbe.
  final int zone;

  /// Untere relative Intensität in Prozent (z. B. `55` bei `55–75 % FTP`).
  final double pctLow;

  /// Obere relative Intensität in Prozent (z. B. `200` bei Allout-Sprints).
  final double pctHigh;

  /// Kompaktes Intensitätslabel (z. B. `Z2`, `88-94%`, `110%`, `CSS`).
  final String label;

  /// Blockrolle (Warmup, Belastung, Pause, Cooldown).
  final WorkoutRole role;

  /// Top-Level-Index dieses Segments in `structure.blocks` für Klick-Auswahl.
  final int blockIndex;

  const _VisualSegment({
    required this.durationSec,
    required this.zone,
    required this.pctLow,
    required this.pctHigh,
    required this.label,
    required this.role,
    required this.blockIndex,
  });
}

/// Grafische Live-Profilansicht eines strukturierten Workouts (Balken & Rampen in Zonenfarben `Z1–Z7`).
class WorkoutProfileChart extends StatelessWidget {
  /// Strukturierte Workout-Blöcke (bei `null` oder leer wird ein ruhiger Hinweis gezeigt).
  final WorkoutStructure? structure;

  /// Optionale Athleten-Schwellenwerte für Distanz-zu-Zeit-Projektionen.
  final AthleteThresholds thresholds;

  /// Gesamthöhe des Profil-Charts in logischen Pixeln.
  final double height;

  /// Innenabstand der Zeichenfläche.
  final EdgeInsetsGeometry padding;

  /// Blendet bei kompakten Mini-Karten Textlabels in den Balken aus.
  final bool showLabels;

  /// Optionaler Index des aktuell ausgewählten Top-Level-Bausteins zur Hervorhebung.
  final int? selectedBlockIndex;

  /// Optionaler Callback beim Klick auf einen Balken im Profil-Chart (liefert den Block-Index).
  final ValueChanged<int>? onBlockSelected;

  /// Erstellt ein [WorkoutProfileChart].
  const WorkoutProfileChart({
    super.key,
    required this.structure,
    this.thresholds = AthleteThresholds.empty,
    this.height = 130.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
    this.showLabels = true,
    this.selectedBlockIndex,
    this.onBlockSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    if (structure == null || structure!.blocks.isEmpty) {
      return Container(
        key: const Key('workout_profile_chart_empty'),
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          'Keine Trainingsblöcke vorhanden',
          style: TextStyle(color: secondaryText, fontSize: 13),
        ),
      );
    }

    final segments = _buildVisualSegments(structure!, thresholds);
    final totalDuration =
        segments.fold<int>(0, (sum, s) => sum + s.durationSec);
    final accentColor = AppColors.primaryAccent(isDark: isDark);

    return Semantics(
      label:
          'Workout-Profil: ${structure!.sport}, $totalDuration Sekunden Gesamtdauer, ${segments.length} Intervalle',
      child: Container(
        key: const Key('workout_profile_chart_container'),
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final paintWidget = RepaintBoundary(
              child: CustomPaint(
                size: Size(constraints.maxWidth, constraints.maxHeight),
                painter: _WorkoutProfilePainter(
                  segments: segments,
                  totalDuration: math.max(1, totalDuration),
                  isDark: isDark,
                  gridColor: borderColor,
                  accentColor: accentColor,
                  selectedBlockIndex: selectedBlockIndex,
                  showLabels: showLabels && height >= 64,
                ),
              ),
            );
            if (onBlockSelected == null) return paintWidget;

            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  final hitIndex = _hitTestBlockIndex(
                    dx: details.localPosition.dx,
                    width: constraints.maxWidth,
                    segments: segments,
                    totalDuration: math.max(1, totalDuration),
                  );
                  if (hitIndex != null) {
                    onBlockSelected!(hitIndex);
                  }
                },
                child: paintWidget,
              ),
            );
          },
        ),
      ),
    );
  }

  /// Ermittelt den Top-Level-Blockindex an der geklickten X-Koordinate [dx].
  static int? _hitTestBlockIndex({
    required double dx,
    required double width,
    required List<_VisualSegment> segments,
    required int totalDuration,
  }) {
    if (segments.isEmpty || width <= 0) return null;
    final minVisualPx =
        math.min(2.2, (width / math.max(1, segments.length)) * 0.45);
    final rawWidths = <double>[];
    var adjustedSum = 0.0;
    for (final seg in segments) {
      final w = math.max(minVisualPx, (seg.durationSec / totalDuration) * width);
      rawWidths.add(w);
      adjustedSum += w;
    }
    final normScale = adjustedSum > 0 ? (width / adjustedSum) : 1.0;
    var currentX = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final segWidth = rawWidths[i] * normScale;
      if (dx >= currentX && dx <= currentX + segWidth) {
        return segments[i].blockIndex;
      }
      currentX += segWidth;
    }
    return segments.last.blockIndex;
  }

  /// Entfaltet verschachtelte Blöcke & Wiederholungen linear für das Balkenprofil.
  static List<_VisualSegment> _buildVisualSegments(
    WorkoutStructure s,
    AthleteThresholds thresholds,
  ) {
    final list = <_VisualSegment>[];
    final upperSport = s.sport.toUpperCase();

    void expand(WorkoutBlock b, int topLevelIndex) {
      if (b is StepBlock) {
        var duration = b.target.durationSec ?? 0;
        if (duration <= 0 && b.target.isDistance) {
          final distM = b.target.distanceM ?? 100;
          if (upperSport == 'SWIM') {
            final css = thresholds.cssSecPer100m ?? 105;
            duration = ((distM / 100.0) * css).round();
          } else if (upperSport == 'RUN') {
            final basePace = thresholds.runThresholdPaceSecPerKm ?? 270;
            double scale = 1.05;
            if (b.intensity is PctVvo2maxIntensity) {
              final v = b.intensity as PctVvo2maxIntensity;
              final avg = ((v.low + v.high) / 2.0).clamp(45.0, 140.0);
              scale = (88.0 / avg).clamp(0.65, 1.55);
            }
            duration = ((distM / 1000.0) * basePace * scale).round();
          } else {
            duration = ((distM / 1000.0) * 120).round();
          }
        }
        if (duration <= 0) duration = 30;

        final resolved = _resolveVisualIntensity(b.intensity, b.role);
        list.add(
          _VisualSegment(
            durationSec: duration,
            zone: resolved.zone,
            pctLow: resolved.pctLow,
            pctHigh: resolved.pctHigh,
            label: resolved.label,
            role: b.role,
            blockIndex: topLevelIndex,
          ),
        );
      } else if (b is RepeatBlock) {
        for (var i = 0; i < b.count; i++) {
          for (final child in b.blocks) {
            expand(child, topLevelIndex);
          }
        }
      }
    }

    for (var idx = 0; idx < s.blocks.length; idx++) {
      expand(s.blocks[idx], idx);
    }

    return list;
  }

  /// Ermittelt Zone, kontinuierliche Prozent-Höhen (`pctLow`..`pctHigh`) und Kurzlabel.
  static ({int zone, double pctLow, double pctHigh, String label})
      _resolveVisualIntensity(WorkoutIntensity intensity, WorkoutRole role) {
    switch (intensity) {
      case final ZoneIntensity z:
        final lowPct = _zoneToPct(z.low);
        final highPct = _zoneToPct(z.high);
        final lbl = z.low == z.high ? 'Z${z.low}' : 'Z${z.low}-Z${z.high}';
        return (
          zone: z.high.clamp(1, 7),
          pctLow: lowPct,
          pctHigh: highPct,
          label: lbl,
        );
      case final PctFtpIntensity f:
        final avg = (f.low + f.high) / 2.0;
        final z = avg < 55
            ? 1
            : avg <= 75
                ? 2
                : avg <= 90
                    ? 3
                    : avg <= 105
                        ? 4
                        : avg <= 120
                            ? 5
                            : avg <= 150
                                ? 6
                                : 7;
        final lbl = f.low == f.high ? '${f.low}%' : '${f.low}-${f.high}%';
        return (
          zone: z,
          pctLow: f.low.toDouble(),
          pctHigh: f.high.toDouble(),
          label: lbl,
        );
      case final PctVvo2maxIntensity v:
        final avg = (v.low + v.high) / 2.0;
        final z = avg <= 60
            ? 2
            : avg <= 78
                ? 3
                : avg <= 90
                    ? 4
                    : avg <= 102
                        ? 5
                        : avg <= 115
                            ? 6
                            : 7;
        final lbl = v.low == v.high ? '${v.low}%' : '${v.low}-${v.high}%';
        return (
          zone: z,
          pctLow: v.low.toDouble(),
          pctHigh: v.high.toDouble(),
          label: lbl,
        );
      case final PctHrMaxIntensity h:
        final avg = (h.low + h.high) / 2.0;
        final z = avg < 65
            ? 1
            : avg <= 75
                ? 2
                : avg <= 84
                    ? 3
                    : avg <= 92
                        ? 4
                        : 5;
        final lbl = h.low == h.high ? '${h.low}%' : '${h.low}-${h.high}%';
        return (
          zone: z,
          pctLow: (h.low / 88.0) * 100.0,
          pctHigh: (h.high / 88.0) * 100.0,
          label: lbl,
        );
      case final PctLthrIntensity l:
        final avg = (l.low + l.high) / 2.0;
        final z = avg < 68
            ? 1
            : avg <= 83
                ? 2
                : avg <= 94
                    ? 3
                    : avg <= 105
                        ? 4
                        : 5;
        final lbl = l.low == l.high ? '${l.low}%' : '${l.low}-${l.high}%';
        return (
          zone: z,
          pctLow: l.low.toDouble(),
          pctHigh: l.high.toDouble(),
          label: lbl,
        );
      case final CssOffsetIntensity c:
        final z = c.offsetSecPer100m > 5
            ? 2
            : c.offsetSecPer100m > 0
                ? 3
                : c.offsetSecPer100m == 0
                    ? 4
                    : c.offsetSecPer100m >= -3
                        ? 5
                        : 6;
        final pct = (100.0 - c.offsetSecPer100m * 3.5).clamp(55.0, 135.0);
        final lbl = c.offsetSecPer100m == 0
            ? 'CSS'
            : (c.offsetSecPer100m > 0
                ? '+${c.offsetSecPer100m}"'
                : '${c.offsetSecPer100m}"');
        return (zone: z, pctLow: pct, pctHigh: pct, label: lbl);
      case final PaceIntensity p:
        return (
          zone: 4,
          pctLow: 95.0,
          pctHigh: 95.0,
          label:
              '${p.secPerKm ~/ 60}:${(p.secPerKm % 60).toString().padLeft(2, '0')}',
        );
      case final SwimPaceIntensity s:
        return (
          zone: 4,
          pctLow: 95.0,
          pctHigh: 95.0,
          label: '${s.secPer100m}s',
        );
      case final FreeIntensity _:
        final pct = role == WorkoutRole.rest ? 45.0 : 58.0;
        return (zone: 1, pctLow: pct, pctHigh: pct, label: 'Frei');
    }
  }

  static double _zoneToPct(int zone) {
    switch (zone) {
      case 1:
        return 50.0;
      case 2:
        return 68.0;
      case 3:
        return 83.0;
      case 4:
        return 98.0;
      case 5:
        return 112.0;
      case 6:
        return 135.0;
      case 7:
        return 175.0;
      default:
        return 68.0;
    }
  }
}

/// CustomPainter für die kontinuierliche Z1–Z7 Balken- und Rampendarstellung ohne Rechts-Overflow.
class _WorkoutProfilePainter extends CustomPainter {
  final List<_VisualSegment> segments;
  final int totalDuration;
  final bool isDark;
  final Color gridColor;
  final Color accentColor;
  final int? selectedBlockIndex;
  final bool showLabels;

  const _WorkoutProfilePainter({
    required this.segments,
    required this.totalDuration,
    required this.isDark,
    required this.gridColor,
    required this.accentColor,
    required this.selectedBlockIndex,
    required this.showLabels,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (segments.isEmpty || size.width <= 0 || size.height <= 0) return;

    final basePaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08);

    final baselineY = size.height - 2.0;
    final availableHeight = math.max(8.0, size.height - 8.0);

    // Dynamische Obergrenze: mindestens 125 % (damit 100 %-Schwelle bei ~80 % Höhe liegt),
    // wächst bei VO2max-/Allout-Sprints (150 % vs. 200+ %) proportional bis 225 % mit!
    double maxObservedPct = 125.0;
    for (final s in segments) {
      if (s.pctHigh > maxObservedPct) {
        maxObservedPct = s.pctHigh;
      }
    }
    final ceilingPct = maxObservedPct.clamp(125.0, 225.0);

    // Dezente horizontale Orientierungslinien bei 75 % (GA1-Obergrenze) und 100 % (Schwelle)
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.55 : 0.75)
      ..strokeWidth = 0.8;
    for (final refPct in [75.0, 100.0]) {
      if (refPct < ceilingPct) {
        final y = baselineY - ((refPct / ceilingPct) * availableHeight);
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    }

    // Proportionale Breitenverteilung mit Mindest-Sichtbarkeit für kurze Sprints (6"–30"),
    // normiert auf exakt `size.width`, sodass NIEMALS Blöcke am rechten Rand abgeschnitten werden!
    final minVisualPx =
        math.min(2.2, (size.width / math.max(1, segments.length)) * 0.45);
    final rawWidths = <double>[];
    var adjustedSum = 0.0;
    for (final seg in segments) {
      final w = math.max(
        minVisualPx,
        (seg.durationSec / totalDuration) * size.width,
      );
      rawWidths.add(w);
      adjustedSum += w;
    }
    final normScale = adjustedSum > 0 ? (size.width / adjustedSum) : 1.0;

    final gapPx = segments.length > 36 ? 0.4 : 1.2;
    var currentX = 0.0;

    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final segWidth = rawWidths[i] * normScale;
      final drawWidth = math.max(0.8, segWidth - gapPx);

      final avgPct = (seg.pctLow + seg.pctHigh) / 2.0;
      final isRamp = (seg.role == WorkoutRole.warmup ||
              seg.role == WorkoutRole.cooldown) &&
          (seg.pctHigh - seg.pctLow >= 15.0);

      final startPct = isRamp
          ? (seg.role == WorkoutRole.cooldown ? seg.pctHigh : seg.pctLow)
          : avgPct;
      final endPct = isRamp
          ? (seg.role == WorkoutRole.cooldown ? seg.pctLow : seg.pctHigh)
          : avgPct;

      final hStart =
          ((startPct / ceilingPct).clamp(0.18, 1.0)) * availableHeight;
      final hEnd = ((endPct / ceilingPct).clamp(0.18, 1.0)) * availableHeight;
      final topStart = baselineY - hStart;
      final topEnd = baselineY - hEnd;

      final isSelected = selectedBlockIndex != null &&
          seg.blockIndex == selectedBlockIndex;
      final baseColor = AppColors.zoneColor(seg.zone, isDark: isDark);
      basePaint.color = selectedBlockIndex == null || isSelected
          ? baseColor
          : baseColor.withValues(alpha: 0.58);
      final activeStroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = accentColor;

      if ((topStart - topEnd).abs() > 1.5 && drawWidth >= 6.0) {
        final path = Path()
          ..moveTo(currentX, baselineY)
          ..lineTo(currentX, topStart)
          ..lineTo(currentX + drawWidth, topEnd)
          ..lineTo(currentX + drawWidth, baselineY)
          ..close();
        canvas.drawPath(path, basePaint);
        canvas.drawPath(path, isSelected ? activeStroke : strokePaint);
      } else {
        final topY = math.min(topStart, topEnd);
        final barHeight = baselineY - topY;
        final radius = drawWidth >= 4.0 ? const Radius.circular(3) : Radius.zero;
        final rrect = RRect.fromRectAndCorners(
          Rect.fromLTWH(currentX, topY, drawWidth, barHeight),
          topLeft: radius,
          topRight: radius,
        );
        canvas.drawRRect(rrect, basePaint);
        if (isSelected) {
          canvas.drawRRect(rrect, activeStroke);
        } else if (drawWidth >= 2.5) {
          canvas.drawRRect(rrect, strokePaint);
        }
      }

      // Balken-Label nur zeichnen, wenn es unbeschnitten mit ausreichendem
      // Innenabstand in den Balken passt — verhindert abgeschnittene Glyphen
      // und weiße Rechteck-Artefakte bei schmalen oder flachen Intervallen.
      if (showLabels && drawWidth >= 34.0) {
        final topY = math.max(topStart, topEnd);
        final barHeight = baselineY - topY;
        const horizontalPadding = 4.0;
        const verticalPadding = 4.0;

        if (barHeight >= 22.0) {
          // Kontraststarke Vordergrundfarbe direkt anhand der Balken-Luminanz bestimmen
          // (kein verschwommener Schlagschatten, der auf hellen Zonen schmiert).
          final labelColor =
              ThemeData.estimateBrightnessForColor(baseColor) == Brightness.dark
                  ? Colors.white
                  : AppColors.lightTextPrimary;

          final textPainter = TextPainter(
            text: TextSpan(
              text: seg.label,
              style: AppTypography.chartLabel.copyWith(
                color: labelColor,
                fontSize: 11.5,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();

          final fitsHorizontally =
              textPainter.width + (horizontalPadding * 2) <= drawWidth;
          final fitsVertically =
              textPainter.height + (verticalPadding * 2) <= barHeight;

          if (fitsHorizontally && fitsVertically) {
            final textX = currentX + (drawWidth - textPainter.width) / 2.0;
            final textY = topY + verticalPadding;
            // Harte Clip-Grenze innerhalb des Balkens als zusätzliche Schutzschicht.
            canvas.save();
            canvas.clipRect(
              Rect.fromLTWH(currentX, topY, drawWidth, barHeight),
            );
            textPainter.paint(canvas, Offset(textX, textY));
            canvas.restore();
          }
        }
      }

      currentX += segWidth;
    }
  }

  @override
  bool shouldRepaint(covariant _WorkoutProfilePainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.totalDuration != totalDuration ||
        oldDelegate.isDark != isDark ||
        oldDelegate.selectedBlockIndex != selectedBlockIndex ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.showLabels != showLabels;
  }
}
