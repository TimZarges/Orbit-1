/// Datei-Header: `lib/features/analysis/widgets/performance_profile_card.dart`
/// Zweck: Power-/Leistungsprofil-Kurve (Mean Maximal Power / MMP, Critical Power & W')
/// ohne erfundene Fallback-Zahlen (`980 W`, `280 W CP`) bei fehlenden Leistungsdaten
/// und mit strikter `COLOR_SYSTEM_V1.md`-Unterstützung für Light & Dark Mode.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';

/// Power-Profil-Kurve (MMP) samt Critical-Power-Parametern für den Analyse-Tab.
///
/// Was: Visualisiert die logarithmische Mean-Maximal-Power-Kurve (1 s bis 60 min) für
/// die letzten 42 Tage im Vergleich zu den Saison-Bestwerten sowie CP, W' und Pmax.
/// Warum: Zeigt gemäß Zero-Fake-Policy (`AGENTS.md` Regel 0 & 8.3) bei leeren MMP-Maps
/// einen ehrlichen Hinweis statt erfundener Demo-Wattwerte (`980 W` / `280 W`).
class PerformanceProfileCard extends StatelessWidget {
  /// Reale Bestleistungen (Sekunden -> Watt) der letzten 42 Tage.
  final Map<int, double> recentMmp;

  /// Reale Saison-Bestleistungen (Sekunden -> Watt).
  final Map<int, double> seasonMmp;

  /// Berechnete Critical Power in Watt (`0.0`, falls nicht berechnet).
  final double cpWatts;

  /// Berechnete anaerobe Arbeitskapazität W' in kJ (`0.0`, falls nicht berechnet).
  final double wPrimeKj;

  /// Gemessene Sprint-Maximalleistung in Watt (`0.0`, falls nicht gemessen).
  final double pMaxWatts;

  /// Standard-Dauerstützpunkte der logarithmischen X-Achse in Sekunden.
  static const List<int> _durationKeys = [
    1,
    5,
    15,
    30,
    60,
    180,
    300,
    720,
    1200,
    3600,
  ];

  /// Erstellt eine [PerformanceProfileCard] (abwärtskompatibler Konstruktor ohne Fake-Defaults).
  const PerformanceProfileCard({
    super.key,
    required this.recentMmp,
    required this.seasonMmp,
    this.cpWatts = 0.0,
    this.wPrimeKj = 0.0,
    this.pMaxWatts = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    final recentColor =
        isDark ? AppColors.sportTriathlonDark : AppColors.sportTriathlonLight;
    final seasonColor =
        isDark ? AppColors.sportBikeDark : AppColors.sportBikeLight;
    final wPrimeColor =
        isDark ? AppColors.errorDark : AppColors.errorLight;

    // Prüfe ehrlich, ob reale MMP-Messwerte (> 0 W) vorliegen
    final hasMmpData = recentMmp.values.any((v) => v > 0) ||
        seasonMmp.values.any((v) => v > 0);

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
          // Header
          Row(
            children: [
              Icon(Icons.bolt, color: seasonColor, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Leistungsprofil & Critical Power (MMP)',
                  style: AppTypography.title.copyWith(color: primaryText),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Ehrlicher Leerhinweis ohne erfundene Wattwerte bei fehlenden MMP-Daten
          if (!hasMmpData)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.electric_bolt_outlined,
                    size: 24,
                    color: secondaryText,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Noch keine Leistungsdaten (Watt-Streams) vorhanden.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySmall.copyWith(
                      color: primaryText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Zeichne Rad-Einheiten mit Powermeter auf, damit ORBIT deine reale MMP-Kurve, Critical Power (CP) und W\' berechnet.',
                    textAlign: TextAlign.center,
                    style: AppTypography.label.copyWith(
                      color: secondaryText,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            // Modell-Karten (CP, W', Pmax) nur mit realen oder berechneten Werten
            Row(
              children: [
                Expanded(
                  child: _buildModelCard(
                    label: 'Critical Power (CP)',
                    value: cpWatts > 0 ? '${cpWatts.round()} W' : '—',
                    subtitle: 'Aerobe Dauerleistung',
                    valueColor: recentColor,
                    bgColor: subtleBg,
                    borderColor: borderColor,
                    primaryTextColor: primaryText,
                    secondaryTextColor: secondaryText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModelCard(
                    label: "W' (Reserve)",
                    value:
                        wPrimeKj > 0 ? '${wPrimeKj.toStringAsFixed(1)} kJ' : '—',
                    subtitle: 'Anaerobe Arbeitskapazität',
                    valueColor: wPrimeColor,
                    bgColor: subtleBg,
                    borderColor: borderColor,
                    primaryTextColor: primaryText,
                    secondaryTextColor: secondaryText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModelCard(
                    label: 'Pmax (Peak)',
                    value: pMaxWatts > 0 ? '${pMaxWatts.round()} W' : '—',
                    subtitle: 'Sprint-Maximalleistung',
                    valueColor: seasonColor,
                    bgColor: subtleBg,
                    borderColor: borderColor,
                    primaryTextColor: primaryText,
                    secondaryTextColor: secondaryText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Legende
            Row(
              children: [
                _buildLegend(recentColor, 'Letzte 42 Tage', primaryText),
                const SizedBox(width: 16),
                _buildLegend(seasonColor, 'Saison-Bestwerte', primaryText),
              ],
            ),
            const SizedBox(height: 12),

            // Logarithmischer MMP-Graph in RepaintBoundary
            SizedBox(
              height: 150,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, 150),
                      painter: _MmpCurvePainter(
                        durations: _durationKeys,
                        recentMmp: recentMmp,
                        seasonMmp: seasonMmp,
                        recentColor: recentColor,
                        seasonColor: seasonColor,
                        gridColor: borderColor,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),

            // Dauer-Achsenbeschriftung
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final lbl in const ['1s', '15s', '1m', '5m', '20m', '60m'])
                  Text(
                    lbl,
                    style: TextStyle(color: secondaryText, fontSize: 11.5),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Baut eine kompakte Kennzahlen-Kachel für CP, W' oder Pmax.
  Widget _buildModelCard({
    required String label,
    required String value,
    required String subtitle,
    required Color valueColor,
    required Color bgColor,
    required Color borderColor,
    required Color primaryTextColor,
    required Color secondaryTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: primaryTextColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: secondaryTextColor, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  /// Baut ein Legenden-Item für die MMP-Kurven.
  Widget _buildLegend(Color color, String label, Color textColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
          ),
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

/// CustomPainter für die logarithmische Mean-Maximal-Power-Kurve (1 s bis 3600 s).
class _MmpCurvePainter extends CustomPainter {
  /// Dauerstützpunkte in Sekunden.
  final List<int> durations;

  /// MMP-Werte der letzten 42 Tage.
  final Map<int, double> recentMmp;

  /// MMP-Saisonbestwerte.
  final Map<int, double> seasonMmp;

  /// Linienfarbe für die letzten 42 Tage.
  final Color recentColor;

  /// Linienfarbe für die Saison-Bestwerte.
  final Color seasonColor;

  /// Dezente Gitterlinienfarbe.
  final Color gridColor;

  /// Erstellt den [_MmpCurvePainter].
  _MmpCurvePainter({
    required this.durations,
    required this.recentMmp,
    required this.seasonMmp,
    required this.recentColor,
    required this.seasonColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (durations.isEmpty || size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;

    // Logarithmische X-Achsen-Skalierung von log(1) = 0 bis log(3600)
    final minLog = log(durations.first.toDouble());
    final maxLog = log(durations.last.toDouble());
    final logRange = maxLog - minLog;
    if (logRange <= 0) return;

    // Dynamische Y-Skalierung anhand des maximalen gemessenen Wattwerts
    final maxWatt = [
      ...recentMmp.values,
      ...seasonMmp.values,
    ].fold(0.0, max);
    if (maxWatt <= 0) return;
    final scaleWatt = maxWatt * 1.1;

    // Horizontale Hilfslinien
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(0, h * 0.25), Offset(w, h * 0.25), gridPaint);
    canvas.drawLine(Offset(0, h * 0.50), Offset(w, h * 0.50), gridPaint);
    canvas.drawLine(Offset(0, h * 0.75), Offset(w, h * 0.75), gridPaint);

    double mapX(int d) {
      final logD = log(max(1.0, d.toDouble()));
      return ((logD - minLog) / logRange) * w;
    }

    double mapY(double watt) {
      return h - (watt / scaleWatt) * (h - 10);
    }

    // 1. Saison-Bestwerte
    _drawCurve(
      canvas: canvas,
      durations: durations,
      mmpMap: seasonMmp,
      mapX: mapX,
      mapY: mapY,
      color: seasonColor,
      strokeWidth: 2.2,
    );

    // 2. Letzte 42 Tage
    _drawCurve(
      canvas: canvas,
      durations: durations,
      mmpMap: recentMmp,
      mapX: mapX,
      mapY: mapY,
      color: recentColor,
      strokeWidth: 2.5,
    );
  }

  /// Zeichnet eine einzelne MMP-Kurve über alle vorhandenen Dauerstützpunkte.
  void _drawCurve({
    required Canvas canvas,
    required List<int> durations,
    required Map<int, double> mmpMap,
    required double Function(int) mapX,
    required double Function(double) mapY,
    required Color color,
    required double strokeWidth,
  }) {
    final path = Path();
    bool started = false;

    for (final d in durations) {
      final watt = mmpMap[d];
      if (watt != null && watt > 0) {
        final x = mapX(d);
        final y = mapY(watt);
        if (!started) {
          path.moveTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
        }
      }
    }

    if (!started) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MmpCurvePainter oldDelegate) {
    return oldDelegate.durations != durations ||
        oldDelegate.recentMmp != recentMmp ||
        oldDelegate.seasonMmp != seasonMmp ||
        oldDelegate.recentColor != recentColor ||
        oldDelegate.seasonColor != seasonColor ||
        oldDelegate.gridColor != gridColor;
  }
}
