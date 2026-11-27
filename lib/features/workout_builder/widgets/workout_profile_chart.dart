/// Datei-Header: `lib/features/workout_builder/widgets/workout_profile_chart.dart`
/// Zweck: Grafische Live-Profilansicht eines strukturierten Workouts mit proportionalen
/// Zonen-Blöcken (`Z1–Z7`) strikt in markenunabhängigen Zonenfarben gemäß
/// `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark Mode) und `RepaintBoundary`.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/widgets/`).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../domain/workout_calculator.dart';
import '../models/workout_builder_models.dart';

/// Flaches Segment für die proportionale grafische Zonen-Balken-Darstellung.
class _VisualSegment {
  /// Geschätzte oder exakte Dauer des Blocks in Sekunden.
  final int durationSec;

  /// Zugeordnete Trainingszone (`1` bis `7`).
  final int zone;

  /// Kompaktes Intensitätslabel (z. B. `Z2`, `Z4`, `95%`).
  final String label;

  /// Blockrolle (Warmup, Belastung, Pause, Cooldown).
  final WorkoutRole role;

  /// Optionale Wiederholungsanzahl einer Serie.
  final int? repeatCount;

  /// Interne Gruppen-ID für Wiederholungsblöcke.
  final int? repeatGroupId;

  const _VisualSegment({
    required this.durationSec,
    required this.zone,
    required this.label,
    required this.role,
    this.repeatCount,
    this.repeatGroupId,
  });
}

/// Grafische Live-Profilansicht eines strukturierten Workouts (Balken in Zonenfarben `Z1–Z7`).
///
/// Was: Stellt jeden Block proportional zu seiner Dauer/Distanz (Breite) und Zielzone
/// `Z1–Z7` (Höhe & exakte Zonenfarbe aus [AppColors.zoneColor]) dar.
/// Warum: Bewusst frei von Markenfarben (`#001F47` / `#CDFB17`), ruhig auf der
/// jeweiligen Theme-Subtilfläche (`#EEF2F7` Light / `#222B3A` Dark) und in
/// `RepaintBoundary` gekapselt für flüssiges Rendering in Web & Mobile.
class WorkoutProfileChart extends StatelessWidget {
  /// Strukturierte Workout-Blöcke (bei `null` oder leer wird ein ruhiger Hinweis gezeigt).
  final WorkoutStructure? structure;

  /// Optionale Athleten-Schwellenwerte für spätere Intensitätsauflösung.
  final AthleteThresholds thresholds;

  /// Gesamthöhe des Profil-Charts in logischen Pixeln.
  final double height;

  /// Innenabstand der Zeichenfläche.
  final EdgeInsetsGeometry padding;

  /// Erstellt ein [WorkoutProfileChart].
  const WorkoutProfileChart({
    super.key,
    required this.structure,
    this.thresholds = AthleteThresholds.empty,
    this.height = 130.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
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
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          'Keine Trainingsblöcke vorhanden',
          style: TextStyle(color: secondaryText, fontSize: 13),
        ),
      );
    }

    final segments = _buildVisualSegments(structure!);
    final totalDuration =
        segments.fold<int>(0, (sum, s) => sum + s.durationSec);

    return Semantics(
      label:
          'Workout-Profil: ${structure!.sport}, $totalDuration Sekunden Gesamtdauer, ${segments.length} Intervalle',
      child: Container(
        key: const Key('workout_profile_chart_container'),
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _WorkoutProfilePainter(
              segments: segments,
              totalDuration: math.max(1, totalDuration),
              isDark: isDark,
              gridColor: borderColor,
            ),
          ),
        ),
      ),
    );
  }

  /// Entfaltet verschachtelte Blöcke & Wiederholungen linear für das Balkenprofil.
  List<_VisualSegment> _buildVisualSegments(WorkoutStructure s) {
    final list = <_VisualSegment>[];
    var groupCounter = 0;

    void expand(WorkoutBlock b, int? repeatCount, int? groupId) {
      if (b is StepBlock) {
        var duration = b.target.durationSec ?? 0;
        if (duration <= 0 && b.target.isDistance) {
          // Realistische Distanz-zu-Dauer-Projektion für proportionale Breite
          final distM = b.target.distanceM ?? 100;
          duration = s.sport.toUpperCase() == 'SWIM'
              ? (distM / 100.0 * 100).round()
              : (distM / 1000.0 * 300).round();
        }
        if (duration <= 0) duration = 60;

        final zone = _resolveZone(b.intensity);
        final label = _resolveLabel(b.intensity);

        list.add(
          _VisualSegment(
            durationSec: duration,
            zone: zone,
            label: label,
            role: b.role,
            repeatCount: repeatCount,
            repeatGroupId: groupId,
          ),
        );
      } else if (b is RepeatBlock) {
        final currentGroup = ++groupCounter;
        for (var i = 0; i < b.count; i++) {
          for (final child in b.blocks) {
            expand(child, b.count, currentGroup);
          }
        }
      }
    }

    for (final block in s.blocks) {
      expand(block, null, null);
    }

    return list;
  }

  /// Ordnet jede Intensitätsvorgabe eindeutig einer Zone `1..7` zu.
  int _resolveZone(WorkoutIntensity intensity) {
    switch (intensity) {
      case final ZoneIntensity z:
        return z.low.clamp(1, 7);
      case final PctFtpIntensity f:
        final avg = (f.low + f.high) / 2.0;
        if (avg < 55) return 1;
        if (avg <= 75) return 2;
        if (avg <= 90) return 3;
        if (avg <= 105) return 4;
        if (avg <= 120) return 5;
        if (avg <= 150) return 6;
        return 7;
      case final PctLthrIntensity l:
        final avg = (l.low + l.high) / 2.0;
        if (avg < 68) return 1;
        if (avg <= 83) return 2;
        if (avg <= 94) return 3;
        if (avg <= 105) return 4;
        return 5;
      case final CssOffsetIntensity c:
        if (c.offsetSecPer100m > 5) return 2;
        if (c.offsetSecPer100m > 0) return 3;
        if (c.offsetSecPer100m == 0) return 4;
        if (c.offsetSecPer100m >= -3) return 5;
        return 6;
      case final PaceIntensity _:
      case final SwimPaceIntensity _:
        return 4;
      case final FreeIntensity _:
        return 1;
    }
  }

  /// Erzeugt das kompakte Block-Label für ausreichend breite Balken.
  String _resolveLabel(WorkoutIntensity intensity) {
    switch (intensity) {
      case final ZoneIntensity z:
        return 'Z${z.low}';
      case final PctFtpIntensity f:
        return '${f.low}%';
      case final PctLthrIntensity l:
        return '${l.low}%';
      case final CssOffsetIntensity c:
        return c.offsetSecPer100m == 0 ? 'CSS' : '${c.offsetSecPer100m}s';
      case final PaceIntensity p:
        return '${p.secPerKm ~/ 60}:${(p.secPerKm % 60).toString().padLeft(2, '0')}';
      case final SwimPaceIntensity s:
        return '${s.secPer100m}s';
      case final FreeIntensity _:
        return 'Frei';
    }
  }
}

/// CustomPainter für die Z1–Z7 Balkendarstellung im jeweiligen Light-/Dark-Theme.
class _WorkoutProfilePainter extends CustomPainter {
  final List<_VisualSegment> segments;
  final int totalDuration;
  final bool isDark;
  final Color gridColor;

  const _WorkoutProfilePainter({
    required this.segments,
    required this.totalDuration,
    required this.isDark,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (segments.isEmpty || size.width <= 0 || size.height <= 0) return;

    final basePaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08);

    final baselineY = size.height - 2.0;
    final availableHeight = math.max(8.0, size.height - 8.0);

    // Dezente horizontale Orientierungslinien für die Zonenstufen
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.5 : 0.7)
      ..strokeWidth = 0.8;
    for (var z = 2; z <= 6; z += 2) {
      final y = baselineY - (z / 7.0 * availableHeight);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    const minBarWidth = 4.0;
    var currentX = 0.0;

    for (final seg in segments) {
      final rawWidth = (seg.durationSec / totalDuration) * size.width;
      final barWidth = math.max(minBarWidth, rawWidth);
      final clampedWidth = math.min(barWidth, size.width - currentX);
      if (clampedWidth <= 0.5) break;

      // Höhe proportional zur Zone Z1–Z7
      final zoneFraction = (seg.zone / 7.0).clamp(0.24, 1.0);
      final barHeight = zoneFraction * availableHeight;
      final topY = baselineY - barHeight;

      // Zonenfarbe strikt markenunabhängig aus AppColors (Light & Dark)
      basePaint.color = AppColors.zoneColor(seg.zone, isDark: isDark);

      final rect = Rect.fromLTWH(
        currentX,
        topY,
        math.max(1.0, clampedWidth - 1.5),
        barHeight,
      );
      final rrect = RRect.fromRectAndCorners(
        rect,
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );

      canvas.drawRRect(rrect, basePaint);
      canvas.drawRRect(rrect, strokePaint);

      // Gut lesbare Beschriftung bei ausreichend großen Balken
      if (clampedWidth >= 24.0 && barHeight >= 18.0) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: seg.label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              shadows: [Shadow(color: Colors.black45, blurRadius: 2)],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: clampedWidth - 2);

        final textX = currentX + (clampedWidth - textPainter.width) / 2.0;
        final textY = topY + 3.0;
        if (textY + textPainter.height <= baselineY) {
          textPainter.paint(canvas, Offset(textX, textY));
        }
      }

      currentX += clampedWidth;
      if (currentX >= size.width) break;
    }
  }

  @override
  bool shouldRepaint(covariant _WorkoutProfilePainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.totalDuration != totalDuration ||
        oldDelegate.isDark != isDark;
  }
}
