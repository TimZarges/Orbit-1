/// Datei-Header: `lib/features/activities/widgets/v2_rpe_quadrant_widget.dart`
/// Zweck: Interaktiver 2D-RPE-Quadrant (Anstrengung vs. Körpergefühl) für ORBIT V2.0.0
/// Phase 2.4 zur Erfassung und Visualisierung der subjektiven Belastungswahrnehmung.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`),
/// nutzt `RepaintBoundary`, `COLOR_SYSTEM_V1.md`-Tokens (`v2RpeQuadrantLight/Dark`)
/// und vollständige DE/EN-Lokalisierung.
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/activity.dart';

/// Kompaktes, interaktives 2D-RPE-Quadranten-Widget für eine Trainingseinheit.
///
/// Was: Visualisiert die subjektive Anstrengung (X-Achse: 1–10) gegen das subjektive
/// Körpergefühl (Y-Achse: 1–10) auf einem klaren 4-Quadranten-Koordinatensystem.
/// Warum: Ermöglicht dem Athleten das direkte Tippen/Ziehen und Speichern in Firestore,
/// während ein verbundener Coach den gespeicherten Punkt schreibgeschützt einsieht.
class V2RpeQuadrantWidget extends StatefulWidget {
  /// Bereits gespeicherte 2D-RPE-Bewertung (oder `null`, falls noch nicht erfasst).
  final ActivityRpe2d? initialValue;

  /// `true` für verbundene Trainer (reine Leseansicht ohne Speichern).
  final bool isReadOnly;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Callback zum Persistieren der geänderten Bewertung in Firestore.
  final Future<void> Function(ActivityRpe2d value)? onSave;

  /// Erstellt das [V2RpeQuadrantWidget].
  const V2RpeQuadrantWidget({
    super.key,
    required this.initialValue,
    required this.isReadOnly,
    required this.languageCode,
    this.onSave,
  });

  @override
  State<V2RpeQuadrantWidget> createState() => _V2RpeQuadrantWidgetState();
}

/// Zustandsklasse für den interaktiven 2D-RPE-Quadranten.
class _V2RpeQuadrantWidgetState extends State<V2RpeQuadrantWidget> {
  late int _effort;
  late int _feeling;
  late bool _hasSelection;
  bool _isSaving = false;
  bool _hasUnsavedChanges = false;

  @override
  void initState() {
    super.initState();
    _effort = widget.initialValue?.effort ?? 5;
    _feeling = widget.initialValue?.feeling ?? 7;
    _hasSelection = widget.initialValue != null;
  }

  @override
  void didUpdateWidget(covariant V2RpeQuadrantWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue && !_hasUnsavedChanges) {
      _effort = widget.initialValue?.effort ?? 5;
      _feeling = widget.initialValue?.feeling ?? 7;
      _hasSelection = widget.initialValue != null;
    }
  }

  /// Aktualisiert die Position anhand eines Tipps/Zugs innerhalb der Quadranten-Fläche.
  void _updateFromLocalPosition(Offset localPos, Size size) {
    if (widget.isReadOnly) return;
    final normX = (localPos.dx / size.width).clamp(0.0, 1.0);
    final normY = (1.0 - (localPos.dy / size.height)).clamp(0.0, 1.0);
    final nextEffort = (1 + (normX * 9)).round().clamp(1, 10);
    final nextFeeling = (1 + (normY * 9)).round().clamp(1, 10);

    setState(() {
      _effort = nextEffort;
      _feeling = nextFeeling;
      _hasSelection = true;
      _hasUnsavedChanges = true;
    });
  }

  /// Speichert die aktuelle 2D-RPE-Bewertung über [widget.onSave].
  Future<void> _handleSave() async {
    if (widget.isReadOnly || widget.onSave == null || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      await widget.onSave!(
        ActivityRpe2d(
          effort: _effort,
          feeling: _feeling,
          updatedAt: DateTime.now(),
        ),
      );
      if (mounted) {
        setState(() {
          _hasSelection = true;
          _hasUnsavedChanges = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  /// Liefert eine kurze sportwissenschaftliche Einordnung des aktiven Quadranten.
  String _quadrantLabel({required bool isEn}) {
    if (!_hasSelection) {
      return isEn ? 'Not recorded yet' : 'Noch nicht erfasst';
    }
    if (_effort <= 5 && _feeling >= 6) {
      return isEn ? 'Easy & Strong' : 'Locker & Stark';
    }
    if (_effort > 5 && _feeling >= 6) {
      return isEn ? 'Hard & Controlled' : 'Hart & Kontrolliert';
    }
    if (_effort <= 5 && _feeling < 6) {
      return isEn ? 'Easy but Fatigued' : 'Locker, aber müde';
    }
    return isEn ? 'Hard & Strained' : 'Hart & Angeschlagen';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final rpeColor =
        isDark ? AppColors.v2RpeQuadrantDark : AppColors.v2RpeQuadrantLight;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    return Container(
      key: const Key('v2_rpe_quadrant_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Kopfzeile mit Titel, Modus-Hinweis und Quadranten-Status
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: rpeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.grid_view_rounded,
                  size: 18,
                  color: rpeColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn
                          ? '2D-RPE Quadrant (Subjective Load)'
                          : '2D-RPE-Quadrant (Subjektive Wahrnehmung)',
                      style: AppTypography.title.copyWith(
                        fontSize: 15,
                        color: primaryText,
                      ),
                    ),
                    Text(
                      widget.isReadOnly
                          ? (isEn
                              ? 'Athlete feedback (read-only for coach)'
                              : 'Athleten-Feedback (Leseansicht für Coach)')
                          : (isEn
                              ? 'Tap the grid to log effort vs. feeling'
                              : 'Tippe ins Feld für Anstrengung vs. Gefühl'),
                      style: AppTypography.label.copyWith(
                        fontSize: 11.5,
                        color: secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: rpeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _quadrantLabel(isEn: isEn),
                  key: const Key('v2_rpe_quadrant_label'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: rpeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Interaktive 2D-Quadranten-Fläche
          LayoutBuilder(
            builder: (context, constraints) {
              final boxSize = Size(
                constraints.maxWidth,
                190,
              );
              return GestureDetector(
                key: const Key('v2_rpe_quadrant_canvas'),
                onTapDown: widget.isReadOnly
                    ? null
                    : (details) =>
                        _updateFromLocalPosition(details.localPosition, boxSize),
                onPanUpdate: widget.isReadOnly
                    ? null
                    : (details) =>
                        _updateFromLocalPosition(details.localPosition, boxSize),
                child: Container(
                  width: boxSize.width,
                  height: boxSize.height,
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Stack(
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          size: boxSize,
                          painter: _RpeQuadrantPainter(
                            effort: _effort,
                            feeling: _feeling,
                            hasSelection: _hasSelection,
                            pointColor: rpeColor,
                            gridColor: borderColor,
                            isDark: isDark,
                          ),
                        ),
                      ),
                      // Dezente Quadranten-Beschriftungen in den 4 Ecken
                      Positioned(
                        top: 8,
                        left: 10,
                        child: Text(
                          isEn ? 'Easy · Strong' : 'Locker · Stark',
                          style: TextStyle(fontSize: 11.5, color: secondaryText),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 10,
                        child: Text(
                          isEn ? 'Hard · Strong' : 'Hart · Stark',
                          style: TextStyle(fontSize: 11.5, color: secondaryText),
                        ),
                      ),
                      Positioned(
                        bottom: 8,
                        left: 10,
                        child: Text(
                          isEn ? 'Easy · Fatigued' : 'Locker · Müde',
                          style: TextStyle(fontSize: 11.5, color: secondaryText),
                        ),
                      ),
                      Positioned(
                        bottom: 8,
                        right: 10,
                        child: Text(
                          isEn ? 'Hard · Fatigued' : 'Hart · Müde',
                          style: TextStyle(fontSize: 11.5, color: secondaryText),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),

          // Numerische Werte + kompakte Feinjustierung für Athleten
          Row(
            children: [
              Expanded(
                child: _RpeValuePill(
                  label: isEn ? 'Effort (X)' : 'Anstrengung (X)',
                  value: _hasSelection ? '$_effort / 10' : '–',
                  color: rpeColor,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RpeValuePill(
                  label: isEn ? 'Feeling (Y)' : 'Gefühl (Y)',
                  value: _hasSelection ? '$_feeling / 10' : '–',
                  color: rpeColor,
                  isDark: isDark,
                ),
              ),
            ],
          ),

          if (!widget.isReadOnly) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    key: const Key('v2_rpe_effort_slider'),
                    value: _effort.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    activeColor: rpeColor,
                    label: '${isEn ? 'Effort' : 'Anstrengung'} $_effort',
                    onChanged: (v) => setState(() {
                      _effort = v.round();
                      _hasSelection = true;
                      _hasUnsavedChanges = true;
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Slider(
                    key: const Key('v2_rpe_feeling_slider'),
                    value: _feeling.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    activeColor: rpeColor,
                    label: '${isEn ? 'Feeling' : 'Gefühl'} $_feeling',
                    onChanged: (v) => setState(() {
                      _feeling = v.round();
                      _hasSelection = true;
                      _hasUnsavedChanges = true;
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                key: const Key('v2_rpe_save_button'),
                onPressed:
                    (_hasUnsavedChanges || !_hasSelection) && !_isSaving
                        ? _handleSave
                        : null,
                icon: _isSaving
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onAccent,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 16),
                label: Text(
                  isEn ? 'Save 2D-RPE' : '2D-RPE speichern',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Kompakte Wert-Kachel für Anstrengung oder Körpergefühl.
class _RpeValuePill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool isDark;

  const _RpeValuePill({
    required this.label,
    required this.value,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.subtleSurface(isDark: isDark),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.secondaryText(isDark: isDark),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// CustomPainter zum Zeichnen der 4 Quadranten, Mittelachsen und des gewählten Punkts.
class _RpeQuadrantPainter extends CustomPainter {
  final int effort;
  final int feeling;
  final bool hasSelection;
  final Color pointColor;
  final Color gridColor;
  final bool isDark;

  const _RpeQuadrantPainter({
    required this.effort,
    required this.feeling,
    required this.hasSelection,
    required this.pointColor,
    required this.gridColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final axisPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.2;

    // Horizontale und vertikale Mittelachse (Wert 5,5)
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      axisPaint,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      axisPaint,
    );

    if (!hasSelection) return;

    // Punkt-Koordinaten aus 1..10 mit 16px Innenabstand berechnen
    const pad = 16.0;
    final usableW = size.width - pad * 2;
    final usableH = size.height - pad * 2;
    final cx = pad + ((effort - 1) / 9.0) * usableW;
    final cy = pad + (1.0 - (feeling - 1) / 9.0) * usableH;

    // Äußerer Halo + kontraststarker Marker
    canvas.drawCircle(
      Offset(cx, cy),
      15,
      Paint()..color = pointColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      Offset(cx, cy),
      7.5,
      Paint()..color = pointColor,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      7.5,
      Paint()
        ..color = isDark ? AppColors.darkCardSurface : AppColors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _RpeQuadrantPainter oldDelegate) {
    return oldDelegate.effort != effort ||
        oldDelegate.feeling != feeling ||
        oldDelegate.hasSelection != hasSelection ||
        oldDelegate.pointColor != pointColor ||
        oldDelegate.isDark != isDark;
  }
}
