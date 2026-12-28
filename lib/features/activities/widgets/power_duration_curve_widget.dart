import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/power_duration_curve.dart';

/// Interaktives Power-Duration-Kurven-Widget im Dark Cockpit.
///
/// Stellt die beste Wattleistung über logarithmisch skalierte Intervalle dar
/// (1s bis 60m) und vergleicht sie mit Saison- und Allzeit-Bestwerten.
class PowerDurationCurveWidget extends StatelessWidget {
  final PowerDurationCurve curve;

  const PowerDurationCurveWidget({
    super.key,
    required this.curve,
  });

  @override
  Widget build(BuildContext context) {
    if (curve.points.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final powerColor = AppColors.channelPowerFor(isDark: isDark);
    final accentColor = AppColors.primaryAccent(isDark: isDark);
    final onAccentColor = AppColors.onPrimaryAccent(isDark: isDark);
    final seasonColor =
        isDark ? const Color(0xFF22D3EE) : const Color(0xFF0284C7);

    final maxWatt = curve.points
        .map((p) =>
            [p.activityWatts, p.seasonBestWatts ?? 0, p.allTimeBestWatts ?? 0],)
        .expand((e) => e)
        .fold(0.0, max);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header mit PR-Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.show_chart, color: powerColor, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Power-Duration-Kurve (MMP)',
                        style: AppTypography.title.copyWith(color: primaryText),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (curve.hasPR)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.emoji_events, size: 14, color: onAccentColor),
                      const SizedBox(width: 4),
                      Text(
                        '${curve.prCount}x PR',
                        style: AppTypography.label.copyWith(
                          color: onAccentColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Legende
          Row(
            children: [
              _buildLegend(powerColor, 'Diese Aktivität', secondaryText),
              const SizedBox(width: 16),
              _buildLegend(seasonColor, 'Saison-Best', secondaryText),
              const SizedBox(width: 16),
              _buildLegend(secondaryText, 'Allzeit-Best', secondaryText),
            ],
          ),
          const SizedBox(height: 16),

          // Logarithmischer Kurven-Painter
          SizedBox(
            height: 160,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return CustomPaint(
                  size: Size(constraints.maxWidth, 160),
                  painter: _PowerDurationPainter(
                    curve: curve,
                    maxWatt: maxWatt > 0 ? maxWatt * 1.15 : 500.0,
                    powerColor: powerColor,
                    seasonColor: seasonColor,
                    axisColor: secondaryText,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          // Tabelle der Schlüsselwerte (5s, 1m, 5m, 20m)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: curve.points
                .where((p) => [5, 60, 300, 1200].contains(p.durationSec))
                .map((p) {
              return Column(
                children: [
                  Text(
                    p.formattedDuration,
                    style: AppTypography.label.copyWith(color: secondaryText),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${p.activityWatts.round()} W',
                    style: AppTypography.title.copyWith(
                      color: powerColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  if (p.isAllTimePR)
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'PR',
                        style: AppTypography.label.copyWith(
                          color: onAccentColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildLegend(Color color, String label, Color textColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: textColor, fontSize: 11.5)),
      ],
    );
  }
}

class _PowerDurationPainter extends CustomPainter {
  final PowerDurationCurve curve;
  final double maxWatt;
  final Color powerColor;
  final Color seasonColor;
  final Color axisColor;

  _PowerDurationPainter({
    required this.curve,
    required this.maxWatt,
    required this.powerColor,
    required this.seasonColor,
    required this.axisColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final points = curve.points;
    if (points.isEmpty) return;

    final w = size.width;
    final h = size.height - 20;

    // Logarithmische X-Skalierung
    final minLog = log(1.0);
    final maxLog = log(3600.0);

    double toX(int sec) {
      final l = log(max(1.0, sec.toDouble()));
      return ((l - minLog) / (maxLog - minLog)) * w;
    }

    double toY(double watt) {
      return h - (watt / maxWatt) * h;
    }

    // 1. Allzeit-Linie
    _drawPath(canvas, points, toX, toY, (p) => p.allTimeBestWatts,
        axisColor, 1.0,
        isDashed: true,);

    // 2. Saison-Linie
    _drawPath(canvas, points, toX, toY, (p) => p.seasonBestWatts,
        seasonColor, 1.5,);

    // 3. Aktivitäts-Linie
    _drawPath(canvas, points, toX, toY, (p) => p.activityWatts,
        powerColor, 2.5,);

    // X-Achsen-Labels
    final labelPainter = TextPainter(textDirection: TextDirection.ltr);
    final labelSecs = [1, 5, 30, 300, 1200, 3600];

    for (final sec in labelSecs) {
      final x = toX(sec);
      labelPainter.text = TextSpan(
        text: _formatShortSec(sec),
        style: TextStyle(color: axisColor, fontSize: 11.5),
      );
      labelPainter.layout();
      labelPainter.paint(canvas, Offset(x - (labelPainter.width / 2), h + 4));
    }
  }

  void _drawPath(
    Canvas canvas,
    List<PowerDurationPoint> points,
    double Function(int) toX,
    double Function(double) toY,
    double? Function(PowerDurationPoint) getter,
    Color color,
    double strokeWidth, {
    bool isDashed = false,
  }) {
    final path = Path();
    bool started = false;

    for (final p in points) {
      final watt = getter(p);
      if (watt != null && watt > 0) {
        final x = toX(p.durationSec);
        final y = toY(watt);
        if (!started) {
          path.moveTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
        }
      }
    }

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  String _formatShortSec(int sec) {
    if (sec < 60) return '${sec}s';
    if (sec < 3600) return '${sec ~/ 60}m';
    return '${sec ~/ 3600}h';
  }

  @override
  bool shouldRepaint(covariant _PowerDurationPainter oldDelegate) {
    return oldDelegate.curve != curve || oldDelegate.maxWatt != maxWatt;
  }
}
