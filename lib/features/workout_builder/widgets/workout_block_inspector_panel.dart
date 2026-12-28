/// Datei-Header: `lib/features/workout_builder/widgets/workout_block_inspector_panel.dart`
/// Zweck: Fester rechter Studio-Inspektor (~40 % Breite) für den ORBIT Desktop
/// Workout-Builder. Bearbeitet stets exakt den links ausgewählten Baustein
/// (Typ/Rolle, Dauer/Distanz, Wiederholungen, Ziel-Intensität in `Zone`, `% FTP`,
/// `% vVO2max` oder `% HFmax` jeweils als Einzelwert oder Von–Bis-Bereich inkl.
/// Live-Vorschau in Watt / Pace / bpm sowie Block-Notiz) und bietet einen eigenen
/// Reiter für das optionale Ernährungs-/Verpflegungsfeld & Beschreibung der Einheit.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/widgets/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark Mode) mit sauberem `dispose()`.
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../domain/workout_calculator.dart';
import '../models/workout_builder_models.dart';
import 'workout_block_list_row.dart';

/// Wählbare Intensitäts-Bezugsgröße im rechten Studio-Inspektor.
enum InspectorIntensityTargetType {
  /// Trainingszone (`Z1–Z7` bzw. `LIT / MIT / HIT`).
  zone('ZONE', 'Zone', 'Zone'),

  /// Prozent der funktionellen Schwellenleistung (`% FTP`, inkl. Watt-Vorschau).
  pctFtp('PCT_FTP', '% FTP', '% FTP'),

  /// Prozent der Geschwindigkeit bei VO2max (`% vVO2max`, inkl. Pace-Vorschau).
  pctVvo2max('PCT_VVO2MAX', '% vVO2max', '% vVO2max'),

  /// Prozent der maximalen Herzfrequenz (`% HFmax`, inkl. bpm-Vorschau).
  pctHrMax('PCT_HRMAX', '% HFmax', '% HRmax');

  /// Stabiler Code.
  final String code;

  /// Deutsche Beschriftung.
  final String labelDe;

  /// Englische Beschriftung.
  final String labelEn;

  const InspectorIntensityTargetType(this.code, this.labelDe, this.labelEn);

  /// Lokalisierte Beschriftung.
  String label({required bool isEn}) => isEn ? labelEn : labelDe;
}

/// Fester rechter Inspektor / Editor für den aktuell ausgewählten Workout-Baustein
/// sowie den Reiter „Verpflegung & Infos“ für die Gesamteinheit.
class WorkoutBlockInspectorPanel extends StatefulWidget {
  /// Index des aktuell ausgewählten Top-Level-Bausteins (`null` bei leerer Auswahl).
  final int? selectedIndex;

  /// Der aktuell ausgewählte Baustein (`StepBlock` oder `RepeatBlock`).
  final WorkoutBlock? selectedBlock;

  /// Aktive Sportart (`BIKE`, `RUN`, `SWIM`, `TRIATHLON`, `STRENGTH`).
  final String sport;

  /// Englische (`true`) oder deutsche (`false`) Oberfläche.
  final bool isEn;

  /// Aktuelle Kalkulation (für Zonenverteilung im Info-Reiter).
  final WorkoutCalculationResult calculation;

  /// Optionale Athleten-Schwellenwerte für Live-Vorschau (Watt / Pace).
  final AthleteThresholds thresholds;

  /// Optionale maximale Herzfrequenz für Live-Vorschau (bpm).
  final int? maxHrBpm;

  /// Callback zur unmittelbaren Live-Aktualisierung des bearbeiteten Top-Level-Blocks.
  final ValueChanged<WorkoutBlock> onUpdateBlock;

  /// Controller für die optionale Einheits-Beschreibung (Nutzen, Ablauf, Material).
  final TextEditingController descriptionController;

  /// Controller für Kohlenhydrate (`g/Std.`).
  final TextEditingController carbsController;

  /// Controller für Flüssigkeit (`ml/Std.`).
  final TextEditingController fluidsController;

  /// Controller für optionale Verpflegungs-Hinweise.
  final TextEditingController nutritionNotesController;

  /// Erstellt das [WorkoutBlockInspectorPanel].
  const WorkoutBlockInspectorPanel({
    super.key,
    required this.selectedIndex,
    required this.selectedBlock,
    required this.sport,
    required this.isEn,
    required this.calculation,
    this.thresholds = AthleteThresholds.empty,
    this.maxHrBpm,
    required this.onUpdateBlock,
    required this.descriptionController,
    required this.carbsController,
    required this.fluidsController,
    required this.nutritionNotesController,
  });

  @override
  State<WorkoutBlockInspectorPanel> createState() =>
      _WorkoutBlockInspectorPanelState();
}

/// Zustandsklasse für aktiven Reiter (Baustein vs. Verpflegung), Sub-Schritt & Eingabecontroller.
class _WorkoutBlockInspectorPanelState
    extends State<WorkoutBlockInspectorPanel> {
  /// `0` = Baustein-Editor, `1` = Verpflegung & Einheits-Details.
  int _activeTab = 0;

  /// Aktiver Unterschritt bei Auswahl eines [RepeatBlock].
  int _selectedSubStepIndex = 0;

  /// Steuert, ob Einzelwert (`false`) oder Von–Bis-Bereich (`true`) bearbeitet wird.
  bool _isRangeMode = false;

  late final TextEditingController _noteController;
  late final TextEditingController _lowValueController;
  late final TextEditingController _highValueController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController();
    _lowValueController = TextEditingController();
    _highValueController = TextEditingController();
    _syncControllersFromActiveStep();
  }

  @override
  void didUpdateWidget(covariant WorkoutBlockInspectorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _selectedSubStepIndex = 0;
      _syncControllersFromActiveStep(forceRangeSync: true);
    } else if (oldWidget.selectedBlock != widget.selectedBlock) {
      _syncControllersFromActiveStep();
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    _lowValueController.dispose();
    _highValueController.dispose();
    super.dispose();
  }

  /// Liefert den aktuell bearbeiteten [StepBlock] (direkt oder aktiver Unterschritt einer Serie).
  StepBlock? _resolveActiveStep() {
    final block = widget.selectedBlock;
    if (block is StepBlock) return block;
    if (block is RepeatBlock && block.blocks.isNotEmpty) {
      final safeIdx = _selectedSubStepIndex.clamp(0, block.blocks.length - 1);
      final sub = block.blocks[safeIdx];
      if (sub is StepBlock) return sub;
    }
    return null;
  }

  /// Ermittelt die aktive [InspectorIntensityTargetType] einer [WorkoutIntensity].
  InspectorIntensityTargetType _targetTypeOf(WorkoutIntensity intensity) {
    switch (intensity) {
      case PctFtpIntensity():
        return InspectorIntensityTargetType.pctFtp;
      case PctVvo2maxIntensity():
        return InspectorIntensityTargetType.pctVvo2max;
      case PctHrMaxIntensity():
        return InspectorIntensityTargetType.pctHrMax;
      default:
        return InspectorIntensityTargetType.zone;
    }
  }

  /// Liest `(low, high)` aus einer unterstützten [WorkoutIntensity].
  (int, int) _boundsOf(WorkoutIntensity intensity) {
    switch (intensity) {
      case final ZoneIntensity z:
        return (z.low, z.high);
      case final PctFtpIntensity f:
        return (f.low, f.high);
      case final PctVvo2maxIntensity v:
        return (v.low, v.high);
      case final PctHrMaxIntensity h:
        return (h.low, h.high);
      default:
        return (2, 2);
    }
  }

  /// Synchronisiert TextController mit dem aktuell gewählten Schritt (ohne Cursor-Sprung).
  void _syncControllersFromActiveStep({bool forceRangeSync = false}) {
    final step = _resolveActiveStep();
    if (step == null) return;

    final noteText = step.note ?? '';
    if (_noteController.text != noteText) {
      _noteController.text = noteText;
    }

    final (low, high) = _boundsOf(step.intensity);
    if (forceRangeSync || low != high) {
      _isRangeMode = low != high;
    }
    final lowStr = '$low';
    final highStr = '$high';
    if (_lowValueController.text != lowStr) {
      _lowValueController.text = lowStr;
    }
    if (_highValueController.text != highStr) {
      _highValueController.text = highStr;
    }
  }

  /// Wendet eine Änderung auf den aktiven [StepBlock] an und meldet den aktualisierten Top-Level-Block.
  void _emitStepUpdate(StepBlock updatedStep) {
    final block = widget.selectedBlock;
    if (block is StepBlock) {
      widget.onUpdateBlock(updatedStep);
    } else if (block is RepeatBlock && block.blocks.isNotEmpty) {
      final safeIdx = _selectedSubStepIndex.clamp(0, block.blocks.length - 1);
      final updatedChildren = List<WorkoutBlock>.from(block.blocks);
      updatedChildren[safeIdx] = updatedStep;
      widget.onUpdateBlock(block.copyWith(blocks: updatedChildren));
    }
  }

  /// Baut eine neue [WorkoutIntensity] für [type] mit sicheren physiologischen Grenzen.
  WorkoutIntensity _buildIntensity(
    InspectorIntensityTargetType type,
    int rawLow,
    int rawHigh,
  ) {
    switch (type) {
      case InspectorIntensityTargetType.zone:
        final l = rawLow.clamp(1, 7);
        final h = (_isRangeMode ? rawHigh : l).clamp(l, 7);
        return ZoneIntensity(low: l, high: h);
      case InspectorIntensityTargetType.pctFtp:
        final l = rawLow.clamp(30, 220);
        final h = (_isRangeMode ? rawHigh : l).clamp(l, 220);
        return PctFtpIntensity(low: l, high: h);
      case InspectorIntensityTargetType.pctVvo2max:
        final l = rawLow.clamp(45, 140);
        final h = (_isRangeMode ? rawHigh : l).clamp(l, 140);
        return PctVvo2maxIntensity(low: l, high: h);
      case InspectorIntensityTargetType.pctHrMax:
        final l = rawLow.clamp(45, 100);
        final h = (_isRangeMode ? rawHigh : l).clamp(l, 100);
        return PctHrMaxIntensity(low: l, high: h);
    }
  }

  /// Wechselt die Intensitäts-Bezugsgröße mit sinnvollen Standardwerten.
  void _switchTargetType(
    StepBlock step,
    InspectorIntensityTargetType nextType,
  ) {
    int defaultLow;
    int defaultHigh;
    switch (nextType) {
      case InspectorIntensityTargetType.zone:
        final z = WorkoutBlockListRow.resolveZone(step.intensity);
        defaultLow = z;
        defaultHigh = _isRangeMode ? (z + 1).clamp(1, 7) : z;
      case InspectorIntensityTargetType.pctFtp:
        defaultLow = 85;
        defaultHigh = _isRangeMode ? 95 : 85;
      case InspectorIntensityTargetType.pctVvo2max:
        defaultLow = 90;
        defaultHigh = _isRangeMode ? 100 : 90;
      case InspectorIntensityTargetType.pctHrMax:
        defaultLow = 75;
        defaultHigh = _isRangeMode ? 85 : 75;
    }
    final nextIntensity = _buildIntensity(nextType, defaultLow, defaultHigh);
    _lowValueController.text = '$defaultLow';
    _highValueController.text = '$defaultHigh';
    _emitStepUpdate(step.copyWith(intensity: nextIntensity));
  }

  /// Liefert eine verständliche Live-Vorschau (Watt / Pace / bpm / LIT-MIT-HIT).
  String? _livePhysioPreview(WorkoutIntensity intensity) {
    final isEn = widget.isEn;
    switch (intensity) {
      case final ZoneIntensity z:
        final tier = z.high <= 2
            ? 'LIT (${isEn ? 'Low Intensity' : 'Grundlage'})'
            : (z.high <= 4
                ? 'MIT (${isEn ? 'Tempo / Threshold' : 'Tempo / Schwelle'})'
                : 'HIT (${isEn ? 'High Intensity' : 'Hochintensiv'})');
        return tier;
      case final PctFtpIntensity f:
        final ftp = widget.thresholds.ftp;
        if (ftp != null && ftp > 50) {
          final wLow = (ftp * f.low / 100.0).round();
          final wHigh = (ftp * f.high / 100.0).round();
          final range = f.low == f.high ? '$wLow W' : '$wLow–$wHigh W';
          return '≈ $range (FTP ${ftp.round()} W)';
        }
        return isEn
            ? 'Set athlete FTP in profile for live Watt preview'
            : 'FTP im Athletenprofil hinterlegen für Watt-Vorschau';
      case final PctVvo2maxIntensity v:
        final pace = widget.thresholds.runThresholdPaceSecPerKm;
        if (pace != null && pace > 120) {
          final fast = _formatVvo2Pace(pace, v.high);
          final slow = _formatVvo2Pace(pace, v.low);
          final range = v.low == v.high ? fast : '$fast–$slow';
          return '≈ $range (${isEn ? 'from threshold' : 'aus Schwelle'})';
        }
        return isEn
            ? 'Set run threshold/VDOT in profile for live Pace preview'
            : 'Laufschwelle/VDOT im Profil hinterlegen für Tempo-Vorschau';
      case final PctHrMaxIntensity h:
        final hrMax = widget.maxHrBpm;
        if (hrMax != null && hrMax > 120) {
          final bLow = (hrMax * h.low / 100.0).round();
          final bHigh = (hrMax * h.high / 100.0).round();
          final range = h.low == h.high ? '$bLow bpm' : '$bLow–$bHigh bpm';
          final label = isEn ? 'HRmax' : 'HFmax';
          return '≈ $range ($label $hrMax)';
        }
        return isEn
            ? 'Set HRmax in profile for live bpm preview'
            : 'HFmax im Profil hinterlegen für Puls-Vorschau';
      default:
        return null;
    }
  }

  /// Formatiert `% vVO2max` relativ zur Laufschwelle (~88 % vVO2max) als `mm:ss /km`.
  String _formatVvo2Pace(int thresholdSecPerKm, int pct) {
    final sec = (thresholdSecPerKm * (88.0 / pct.clamp(45, 135))).round();
    return '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')} /km';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final isEn = widget.isEn;

    return Container(
      key: const Key('workout_builder_inspector_panel'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Feste Reiter-Leiste oben im Inspektor: Baustein | Verpflegung & Infos
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(13),
              ),
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _InspectorTabButton(
                    key: const Key('inspector_tab_block'),
                    label: isEn ? 'Block Inspector' : 'Baustein-Editor',
                    icon: Icons.tune_rounded,
                    isActive: _activeTab == 0,
                    accent: accent,
                    onAccent: onAccent,
                    secondaryText: secondaryText,
                    onTap: () => setState(() => _activeTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _InspectorTabButton(
                    key: const Key('inspector_tab_details'),
                    label: isEn ? 'Nutrition & Info' : 'Verpflegung & Infos',
                    icon: Icons.local_drink_outlined,
                    isActive: _activeTab == 1,
                    accent: accent,
                    onAccent: onAccent,
                    secondaryText: secondaryText,
                    onTap: () => setState(() => _activeTab = 1),
                  ),
                ),
              ],
            ),
          ),

          // Scrollbarer Inspektor-Inhalt (beeinflusst die linke Liste niemals!)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _activeTab == 0
                  ? _buildBlockEditorTab(
                      isDark: isDark,
                      subtleBg: subtleBg,
                      cardBg: cardBg,
                      borderColor: borderColor,
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                      accent: accent,
                      onAccent: onAccent,
                    )
                  : _buildSessionDetailsTab(
                      isDark: isDark,
                      subtleBg: subtleBg,
                      borderColor: borderColor,
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                      accent: accent,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Baut Tab 1: Direkte Bearbeitung des aktuell ausgewählten Bausteins.
  Widget _buildBlockEditorTab({
    required bool isDark,
    required Color subtleBg,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
    required Color onAccent,
  }) {
    final isEn = widget.isEn;
    final block = widget.selectedBlock;
    final idx = widget.selectedIndex;

    if (block == null || idx == null) {
      return Padding(
        key: const Key('inspector_empty_selection'),
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
        child: Column(
          children: [
            Icon(
              Icons.touch_app_outlined,
              size: 32,
              color: secondaryText,
            ),
            const SizedBox(height: 12),
            Text(
              isEn ? 'No block selected' : 'Kein Baustein ausgewählt',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isEn
                  ? 'Select a block on the left or click a bar in the profile chart to edit duration, target intensity and notes.'
                  : 'Wähle links einen Baustein oder klicke einen Balken in der Profilgrafik an, um Dauer, Ziel-Intensität und Notiz zu bearbeiten.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: secondaryText,
                height: 1.4,
              ),
            ),
          ],
        ),
      );
    }

    final step = _resolveActiveStep();
    if (step == null) return const SizedBox.shrink();

    final targetType = _targetTypeOf(step.intensity);
    final (lowVal, highVal) = _boundsOf(step.intensity);
    final isDistance = step.target.isDistance;
    final durSec = step.target.durationSec ?? 240;
    final distM = step.target.distanceM ?? 1000;
    final previewText = _livePhysioPreview(step.intensity);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kopfzeile: Aktiver Baustein #N
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                isEn ? 'Block #${idx + 1}' : 'Baustein #${idx + 1}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                block is RepeatBlock
                    ? (isEn ? 'Interval Series' : 'Wiederholungs-Serie')
                    : (isEn ? 'Single Block' : 'Einzel-Baustein'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
              ),
            ),
          ],
        ),

        // Bei Wiederholungs-Serie: Stepper (2x–30x) & Unterschritt-Auswahl
        if (block is RepeatBlock) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      isEn ? 'Repetitions' : 'Wiederholungen',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: secondaryText,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      key: Key('repeat_decrement_$idx'),
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      visualDensity: VisualDensity.compact,
                      onPressed: block.count > 2
                          ? () => widget.onUpdateBlock(
                                block.copyWith(count: block.count - 1),
                              )
                          : null,
                    ),
                    Text(
                      '${block.count}x Serie',
                      key: Key('repeat_count_text_$idx'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: primaryText,
                      ),
                    ),
                    IconButton(
                      key: Key('repeat_increment_$idx'),
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      visualDensity: VisualDensity.compact,
                      onPressed: block.count < 30
                          ? () => widget.onUpdateBlock(
                                block.copyWith(count: block.count + 1),
                              )
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (int sIdx = 0; sIdx < block.blocks.length; sIdx++)
                      ChoiceChip(
                        key: Key('inspector_substep_$sIdx'),
                        label: Text(
                          '${sIdx + 1}. ${_subStepLabel(block.blocks[sIdx], isEn)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _selectedSubStepIndex == sIdx
                                ? onAccent
                                : primaryText,
                          ),
                        ),
                        selected: _selectedSubStepIndex == sIdx,
                        selectedColor: accent,
                        backgroundColor: cardBg,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() {
                            _selectedSubStepIndex = sIdx;
                            _syncControllersFromActiveStep(
                              forceRangeSync: true,
                            );
                          });
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),

        // 1. Typ / Rolle
        _sectionLabel(isEn ? 'Block Type' : 'Typ', secondaryText),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in [
              (WorkoutRole.warmup, isEn ? 'Warm-up' : 'Aufwärmen'),
              (WorkoutRole.work, isEn ? 'Interval' : 'Intervall'),
              (WorkoutRole.rest, isEn ? 'Recovery' : 'Erholung'),
              (WorkoutRole.cooldown, isEn ? 'Cool-down' : 'Ausrollen'),
            ])
              ChoiceChip(
                key: Key('inspector_role_${entry.$1.name}'),
                label: Text(
                  entry.$2,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: step.role == entry.$1 ? onAccent : primaryText,
                  ),
                ),
                selected: step.role == entry.$1,
                selectedColor: accent,
                backgroundColor: subtleBg,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => _emitStepUpdate(
                  step.copyWith(role: entry.$1),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // 2. Dauer oder Distanz
        Row(
          children: [
            _sectionLabel(
              isEn ? 'Duration / Distance' : 'Dauer / Distanz',
              secondaryText,
            ),
            const Spacer(),
            SegmentedButton<bool>(
              key: const Key('inspector_duration_distance_toggle'),
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              segments: [
                ButtonSegment<bool>(
                  value: false,
                  label: Text(
                    isEn ? 'Time' : 'Zeit',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text(
                    isEn ? 'Distance' : 'Distanz',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
              selected: {isDistance},
              onSelectionChanged: (set) {
                final wantDist = set.first;
                _emitStepUpdate(
                  step.copyWith(
                    target: wantDist
                        ? const WorkoutTarget.distance(1000)
                        : const WorkoutTarget.duration(300),
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!isDistance) ...[
          Row(
            children: [
              Text(
                step.target.formattedDisplay,
                key: const Key('inspector_duration_display'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: primaryText,
                ),
              ),
              const Spacer(),
              _miniStepBtn(
                label: '-1m',
                onTap: durSec > 60
                    ? () => _emitStepUpdate(
                          step.copyWith(
                            target: WorkoutTarget.duration(
                              (durSec - 60).clamp(15, 18000),
                            ),
                          ),
                        )
                    : null,
              ),
              const SizedBox(width: 4),
              _miniStepBtn(
                label: '+1m',
                onTap: () => _emitStepUpdate(
                  step.copyWith(
                    target: WorkoutTarget.duration(
                      (durSec + 60).clamp(15, 18000),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _miniStepBtn(
                label: '+15s',
                onTap: () => _emitStepUpdate(
                  step.copyWith(
                    target: WorkoutTarget.duration(
                      (durSec + 15).clamp(15, 18000),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final preset in const [
                (30, '30"'),
                (60, "1'"),
                (120, "2'"),
                (240, "4'"),
                (300, "5'"),
                (600, "10'"),
                (900, "15'"),
                (1200, "20'"),
              ])
                ChoiceChip(
                  label: Text(
                    preset.$2,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: durSec == preset.$1 ? onAccent : primaryText,
                    ),
                  ),
                  selected: durSec == preset.$1,
                  selectedColor: accent,
                  backgroundColor: subtleBg,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _emitStepUpdate(
                    step.copyWith(target: WorkoutTarget.duration(preset.$1)),
                  ),
                ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Text(
                step.target.formattedDisplay,
                key: const Key('inspector_distance_display'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: primaryText,
                ),
              ),
              const Spacer(),
              _miniStepBtn(
                label: '-100m',
                onTap: distM > 100
                    ? () => _emitStepUpdate(
                          step.copyWith(
                            target: WorkoutTarget.distance(
                              (distM - 100).clamp(50, 50000),
                            ),
                          ),
                        )
                    : null,
              ),
              const SizedBox(width: 4),
              _miniStepBtn(
                label: '+100m',
                onTap: () => _emitStepUpdate(
                  step.copyWith(
                    target: WorkoutTarget.distance(
                      (distM + 100).clamp(50, 50000),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final preset in const [
                (200, '200 m'),
                (400, '400 m'),
                (800, '800 m'),
                (1000, '1 km'),
                (2000, '2 km'),
              ])
                ChoiceChip(
                  label: Text(
                    preset.$2,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: distM == preset.$1 ? onAccent : primaryText,
                    ),
                  ),
                  selected: distM == preset.$1,
                  selectedColor: accent,
                  backgroundColor: subtleBg,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _emitStepUpdate(
                    step.copyWith(target: WorkoutTarget.distance(preset.$1)),
                  ),
                ),
            ],
          ),
        ],

        const SizedBox(height: 16),

        // 3. Flexible Ziel-Steuerung (Zone | % FTP | % vVO2max | % HFmax)
        Row(
          children: [
            _sectionLabel(
              isEn ? 'Target Intensity' : 'Ziel-Intensität',
              secondaryText,
            ),
            const Spacer(),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isEn ? 'Range' : 'Bereich',
                  style: TextStyle(fontSize: 11.5, color: secondaryText),
                ),
                const SizedBox(width: 4),
                Switch(
                  key: const Key('inspector_range_toggle'),
                  value: _isRangeMode,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (wantRange) {
                    setState(() => _isRangeMode = wantRange);
                    final nextHigh = wantRange
                        ? (targetType == InspectorIntensityTargetType.zone
                            ? (lowVal + 1).clamp(1, 7)
                            : (lowVal + 10).clamp(
                                lowVal,
                                targetType ==
                                        InspectorIntensityTargetType.pctHrMax
                                    ? 100
                                    : 220,
                              ))
                        : lowVal;
                    _highValueController.text = '$nextHigh';
                    _emitStepUpdate(
                      step.copyWith(
                        intensity:
                            _buildIntensity(targetType, lowVal, nextHigh),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),

        // 4 Bezugsgrößen-Chips
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: InspectorIntensityTargetType.values.map((mode) {
            final active = mode == targetType;
            return ChoiceChip(
              key: Key('inspector_target_${mode.name}'),
              label: Text(
                mode.label(isEn: isEn),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: active ? onAccent : primaryText,
                ),
              ),
              selected: active,
              selectedColor: accent,
              backgroundColor: subtleBg,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => _switchTargetType(step, mode),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),

        // Konkrete Eingabe je Bezugsgröße (Einzelwert oder Von–Bis-Bereich)
        if (targetType == InspectorIntensityTargetType.zone) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: List.generate(7, (i) {
              final z = i + 1;
              final zColor = AppColors.zoneColor(z, isDark: isDark);
              final selected = z >= lowVal && z <= highVal;
              return FilterChip(
                key: Key('inspector_zone_chip_$z'),
                showCheckmark: false,
                selected: selected,
                selectedColor: zColor,
                backgroundColor: zColor.withValues(alpha: 0.14),
                label: Text(
                  'Z$z',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : primaryText,
                  ),
                ),
                onSelected: (_) {
                  if (!_isRangeMode) {
                    _lowValueController.text = '$z';
                    _highValueController.text = '$z';
                    _emitStepUpdate(
                      step.copyWith(intensity: ZoneIntensity.single(z)),
                    );
                  } else {
                    final newLow = z < lowVal ? z : lowVal;
                    final newHigh = z > lowVal ? z : lowVal;
                    _lowValueController.text = '$newLow';
                    _highValueController.text = '$newHigh';
                    _emitStepUpdate(
                      step.copyWith(
                        intensity: ZoneIntensity(low: newLow, high: newHigh),
                      ),
                    );
                  }
                },
              );
            }),
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inspector_intensity_low_field'),
                  controller: _lowValueController,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                  decoration: InputDecoration(
                    labelText: _isRangeMode
                        ? (isEn ? 'From (%)' : 'Von (%)')
                        : targetType.label(isEn: isEn),
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (raw) {
                    final parsed = int.tryParse(raw.trim());
                    if (parsed == null) return;
                    final hi = _isRangeMode
                        ? (int.tryParse(_highValueController.text.trim()) ??
                            parsed)
                        : parsed;
                    _emitStepUpdate(
                      step.copyWith(
                        intensity: _buildIntensity(targetType, parsed, hi),
                      ),
                    );
                  },
                ),
              ),
              if (_isRangeMode) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    '–',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: secondaryText,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    key: const Key('inspector_intensity_high_field'),
                    controller: _highValueController,
                    keyboardType: TextInputType.number,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                    decoration: InputDecoration(
                      labelText: isEn ? 'To (%)' : 'Bis (%)',
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (raw) {
                      final parsed = int.tryParse(raw.trim());
                      if (parsed == null) return;
                      final lo =
                          int.tryParse(_lowValueController.text.trim()) ??
                              lowVal;
                      _emitStepUpdate(
                        step.copyWith(
                          intensity: _buildIntensity(
                            targetType,
                            lo,
                            parsed < lo ? lo : parsed,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ],

        // Live-Vorschau (Watt / Pace / bpm / LIT-MIT-HIT)
        if (previewText != null) ...[
          const SizedBox(height: 8),
          Container(
            key: const Key('inspector_live_physio_preview'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Icon(Icons.insights_rounded, size: 15, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    previewText,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: primaryText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),

        // 4. Optionale Block-Notiz
        _sectionLabel(
          isEn ? 'Block Note (optional)' : 'Block-Notiz (optional)',
          secondaryText,
        ),
        const SizedBox(height: 6),
        TextField(
          key: const Key('inspector_block_note_field'),
          controller: _noteController,
          maxLines: 2,
          style: TextStyle(fontSize: 13, color: primaryText),
          decoration: InputDecoration(
            hintText: isEn
                ? 'e.g. aero position, 90 rpm, relaxed shoulders'
                : 'z. B. Aeroposition, 90 rpm, locker ausrollen',
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (val) {
            final trimmed = val.trim();
            _emitStepUpdate(
              StepBlock(
                role: step.role,
                target: step.target,
                intensity: step.intensity,
                cadence: step.cadence,
                note: trimmed.isNotEmpty ? trimmed : null,
              ),
            );
          },
        ),
      ],
    );
  }

  /// Baut Tab 2: Ernährungs-/Verpflegungsfeld, Beschreibung & Zonenverteilung der Einheit.
  Widget _buildSessionDetailsTab({
    required bool isDark,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
  }) {
    final isEn = widget.isEn;
    final tiz = widget.calculation.timeInZonesSec;
    final totalSec = widget.calculation.totalDurationSec;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(
          isEn
              ? 'Nutrition & Hydration (optional)'
              : 'Verpflegung & Ernährung (optional)',
          secondaryText,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('builder_nutrition_carbs_field'),
                controller: widget.carbsController,
                keyboardType: TextInputType.number,
                style: TextStyle(color: primaryText, fontSize: 13),
                decoration: InputDecoration(
                  labelText: isEn ? 'Carbs (g/h)' : 'KH (g/Std.)',
                  hintText: '60',
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('builder_nutrition_fluids_field'),
                controller: widget.fluidsController,
                keyboardType: TextInputType.number,
                style: TextStyle(color: primaryText, fontSize: 13),
                decoration: InputDecoration(
                  labelText: isEn ? 'Fluids (ml/h)' : 'Flüssigkeit (ml/Std.)',
                  hintText: '750',
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('builder_nutrition_notes_field'),
          controller: widget.nutritionNotesController,
          maxLines: 2,
          style: TextStyle(color: primaryText, fontSize: 13),
          decoration: InputDecoration(
            labelText: isEn ? 'Nutrition notes' : 'Verpflegungshinweise',
            hintText: isEn
                ? 'e.g. 1 gel every 30 min + electrolytes'
                : 'z. B. 1 Gel alle 30 Min. + Iso-Flasche',
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),

        _sectionLabel(
          isEn
              ? 'Purpose, Notes & Gear (optional)'
              : 'Nutzen, Ablauf & Materialwahl (optional)',
          secondaryText,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('builder_description_field'),
          controller: widget.descriptionController,
          maxLines: 4,
          style: TextStyle(color: primaryText, fontSize: 13),
          decoration: InputDecoration(
            hintText: isEn
                ? 'Training goal, terrain or equipment notes...'
                : 'Trainingsziel, Streckenprofil oder Materialhinweise...',
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),

        if (tiz.isNotEmpty && totalSec > 0) ...[
          const SizedBox(height: 16),
          _sectionLabel(
            isEn ? 'Zone Distribution' : 'Zonenverteilung',
            secondaryText,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tiz.entries.where((e) => e.value > 0).map((entry) {
                final zColor = AppColors.zoneColor(entry.key, isDark: isDark);
                final mins = (entry.value / 60).round();
                final pct = ((entry.value / totalSec) * 100).round();
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: zColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: zColor.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    'Z${entry.key}: $mins min ($pct %)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }

  /// Liefert eine kurze Bezeichnung für einen Unterschritt einer Wiederholung.
  String _subStepLabel(WorkoutBlock sub, bool isEn) {
    if (sub is StepBlock) {
      return sub.role == WorkoutRole.rest
          ? (isEn ? 'Rest' : 'Pause')
          : (isEn ? 'Work' : 'Belastung');
    }
    return isEn ? 'Step' : 'Schritt';
  }

  /// Kompakte Abschnitts-Überschrift innerhalb des Inspektors.
  Widget _sectionLabel(String text, Color color) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: color,
      ),
    );
  }

  /// Kompakter Schritt-Button (`-1m`, `+1m`, `+15s`, `-100m`, `+100m`).
  Widget _miniStepBtn({required String label, required VoidCallback? onTap}) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onTap,
      child: Text(label, style: const TextStyle(fontSize: 11.5)),
    );
  }
}

/// Einzelner Reiter-Button in der Kopfzeile des Inspektors.
class _InspectorTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isActive;
  final Color accent;
  final Color onAccent;
  final Color secondaryText;
  final VoidCallback onTap;

  const _InspectorTabButton({
    super.key,
    required this.label,
    required this.icon,
    required this.isActive,
    required this.accent,
    required this.onAccent,
    required this.secondaryText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: isActive ? onAccent : secondaryText,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                  color: isActive ? onAccent : secondaryText,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
