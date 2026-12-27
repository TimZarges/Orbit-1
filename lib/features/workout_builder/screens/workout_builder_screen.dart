/// Datei-Header: `lib/features/workout_builder/screens/workout_builder_screen.dart`
/// Zweck: Visueller Workout-Builder (primär Web, responsiv für Mobile) für ORBIT V2.0.0
/// Phase 2.5 mit Z1–Z7-Balkenvorschau, Block- & Wiederholungseditor, integriertem
/// Ernährungs-/Verpflegungsfeld, Vorlagen-Speicherung und Einplanung pro Athlet.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/screens/`).
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../auth/providers/user_provider.dart';
import '../../beta_feedback/widgets/beta_bug_reporter_sheet.dart';
import '../../calendar/providers/calendar_provider.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../controllers/workout_builder_controller.dart';
import '../models/workout_builder_models.dart';
import '../models/workout_nutrition.dart';
import '../models/workout_template.dart';
import '../providers/workout_templates_provider.dart';
import '../repositories/workout_template_repository.dart';
import '../widgets/v2_schedule_workout_dialog.dart';
import '../widgets/workout_profile_chart.dart';

/// Screen für die Erstellung und Bearbeitung strukturierter Trainingseinheiten.
class WorkoutBuilderScreen extends ConsumerStatefulWidget {
  final String sport;
  final String? initialText;
  final WorkoutStructure? initialStructure;
  final WorkoutTemplate? initialTemplate;
  final String? targetLocalDate;
  final String? athleteId;

  const WorkoutBuilderScreen({
    super.key,
    this.sport = 'BIKE',
    this.initialText,
    this.initialStructure,
    this.initialTemplate,
    this.targetLocalDate,
    this.athleteId,
  });

  @override
  ConsumerState<WorkoutBuilderScreen> createState() =>
      _WorkoutBuilderScreenState();
}

class _WorkoutBuilderScreenState extends ConsumerState<WorkoutBuilderScreen> {
  late final TextEditingController _textController;
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _carbsController;
  late final TextEditingController _fluidsController;
  late final TextEditingController _nutritionNotesController;
  late final WorkoutBuilderParams _params;
  bool _isSyncing = false;
  bool _showTextEditor = false;

  @override
  void initState() {
    super.initState();
    _params = WorkoutBuilderParams(
      sport: widget.initialTemplate?.sport ?? widget.sport,
      initialText: widget.initialText,
      initialStructure:
          widget.initialStructure ?? widget.initialTemplate?.structure,
    );
    _textController = TextEditingController(text: widget.initialText ?? '');
    _titleController = TextEditingController(
      text: widget.initialTemplate?.title ?? '',
    );
    _descriptionController = TextEditingController(
      text: widget.initialTemplate?.description ?? '',
    );
    final initNutrition = widget.initialTemplate?.nutrition;
    _carbsController = TextEditingController(
      text: initNutrition?.carbsGramsPerHour?.toString() ?? '',
    );
    _fluidsController = TextEditingController(
      text: initNutrition?.fluidsMlPerHour?.toString() ?? '',
    );
    _nutritionNotesController = TextEditingController(
      text: initNutrition?.notes ?? '',
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _carbsController.dispose();
    _fluidsController.dispose();
    _nutritionNotesController.dispose();
    super.dispose();
  }

  /// Liest das aktuelle Ernährungs-/Verpflegungsfeld sauber aus den TextControllern.
  WorkoutNutrition? _currentNutrition() {
    final carbs = int.tryParse(_carbsController.text.trim());
    final fluids = int.tryParse(_fluidsController.text.trim());
    final notes = _nutritionNotesController.text.trim();
    final n = WorkoutNutrition(
      carbsGramsPerHour: (carbs != null && carbs > 0) ? carbs : null,
      fluidsMlPerHour: (fluids != null && fluids > 0) ? fluids : null,
      notes: notes.isNotEmpty ? notes : null,
    );
    return n.hasContent ? n : null;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workoutBuilderProvider(_params));
    final notifier = ref.read(workoutBuilderProvider(_params).notifier);

    // Synchronisiere Controller-Text wenn er vom Block-Editor geändert wurde
    if (!_isSyncing && _textController.text != state.text) {
      final oldSelection = _textController.selection;
      _textController.text = state.text;
      if (oldSelection.start <= state.text.length &&
          oldSelection.end <= state.text.length) {
        _textController.selection = oldSelection;
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final isDesktop = MediaQuery.of(context).size.width >= 960;

    // Linke Studio-Hauptfläche: Kopfzeile, Hero-Profilgrafik, KPIs & Baustein-Editor
    final mainWorkspace = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. Titel/Code + Sportart + Modus in einer klaren Studio-Kopfzeile
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.cardBg(isDark: isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('builder_title_field'),
                controller: _titleController,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryText(isDark: isDark),
                ),
                decoration: InputDecoration(
                  labelText:
                      isEn ? 'Workout title / code' : 'Titel / Code (z. B. R 14, L 21)',
                  hintText: isEn
                      ? 'e.g. R 14 or 4x4 min Threshold'
                      : 'z. B. R 14 oder 4×4 min Schwelle',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildSportSelector(state.sport, notifier),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment<bool>(
                        value: false,
                        icon: const Icon(Icons.view_agenda_outlined, size: 16),
                        label: Text(isEn ? 'Blocks' : 'Visuelle Blöcke'),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        icon: const Icon(Icons.code, size: 16),
                        label: Text(isEn ? 'Text' : 'Text-Code'),
                      ),
                    ],
                    selected: {_showTextEditor},
                    onSelectionChanged: (set) {
                      if (set.isNotEmpty) {
                        setState(() => _showTextEditor = set.first);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 1. Live-Profilgrafik + Kennzahlen-Leiste (Zwift/MyWhoosh/icTrainer-Stil)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.cardBg(isDark: isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WorkoutProfileChart(
                structure: state.structure,
                height: isDesktop ? 172 : 136,
              ),
              const SizedBox(height: 10),
              _buildMetricsSummaryBar(state, isDark: isDark),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. Haupt-Editor (Visuelle Bausteine oder Text-Code)
        if (_showTextEditor)
          _buildTextInputCard(state, notifier)
        else
          _buildDirectBlockEditor(context, state, notifier),
      ],
    );

    // Rechte Details-Spalte (Desktop) bzw. unterhalb (Mobile): Nutzen/Material, Verpflegung, Zonen
    final detailsPanel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDescriptionCard(isDark: isDark, isEn: isEn),
        const SizedBox(height: 14),
        _buildNutritionCard(isDark: isDark, isEn: isEn),
        const SizedBox(height: 14),
        _buildZoneDistributionCard(state, isDark: isDark),
        if (state.calculation.assumptions.isNotEmpty ||
            state.calculation.missingThresholdWarnings.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildAssumptionsCard(state),
        ],
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(isDark: isDark),
      appBar: AppBar(
        title: Text(
          widget.initialTemplate != null
              ? '${isEn ? 'Edit' : 'Bearbeiten'}: ${widget.initialTemplate!.displayTitleWithCode}'
              : 'Workout Builder',
        ),
        actions: [
          // Undo
          IconButton(
            icon: const Icon(Icons.undo),
            tooltip: isEn ? 'Undo' : 'Rückgängig',
            onPressed: state.canUndo ? () => notifier.undo() : null,
          ),
          // Redo
          IconButton(
            icon: const Icon(Icons.redo),
            tooltip: isEn ? 'Redo' : 'Wiederherstellen',
            onPressed: state.canRedo ? () => notifier.redo() : null,
          ),
          // Als Vorlage speichern / aktualisieren
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: TextButton.icon(
              key: const Key('builder_save_template_button'),
              style: TextButton.styleFrom(
                backgroundColor: accent.withValues(alpha: isDark ? 0.2 : 0.1),
                foregroundColor: accent,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(
                isEn ? 'Save' : 'Speichern',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              onPressed: state.isValid
                  ? () => _showSaveTemplateDialog(context, state, isEn: isEn)
                  : null,
            ),
          ),
          const BetaBugReportIconButton(),
        ],
      ),
      body: isDesktop
          ? Row(
              key: const Key('builder_desktop_studio_layout'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                    child: mainWorkspace,
                  ),
                ),
                VerticalDivider(width: 1, color: borderColor),
                SizedBox(
                  width: 390,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: detailsPanel,
                  ),
                ),
              ],
            )
          : SingleChildScrollView(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  mainWorkspace,
                  const SizedBox(height: 14),
                  detailsPanel,
                  const SizedBox(height: 24),
                ],
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: ElevatedButton.icon(
            key: const Key('builder_schedule_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              isEn ? 'Schedule in Calendar' : 'Im Kalender einplanen',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            onPressed: state.isValid
                ? () => _scheduleInCalendar(context, state, isEn: isEn)
                : null,
          ),
        ),
      ),
    );
  }

  /// Rendert die Karte für Beschreibung, Trainingsnutzen & Materialwahl (direkt im Builder editierbar).
  Widget _buildDescriptionCard({required bool isDark, required bool isEn}) {
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    return Container(
      key: const Key('builder_description_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.description_outlined, size: 18, color: accent),
              const SizedBox(width: 8),
              Text(
                isEn
                    ? 'Purpose, Notes & Gear'
                    : 'Nutzen, Beschreibung & Materialwahl',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: primaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isEn
                ? 'Training purpose, execution cues and recommended equipment (bike, shoes, trainer).'
                : 'Trainingsnutzen, Ausführungs-Hinweise sowie Empfehlungen zu Materialwahl & Strecke.',
            style: TextStyle(fontSize: 11, color: secondaryText),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('builder_description_field'),
            controller: _descriptionController,
            maxLines: 5,
            minLines: 3,
            style: TextStyle(fontSize: 13, color: primaryText),
            decoration: InputDecoration(
              hintText: isEn
                  ? 'Purpose, execution, fueling & gear...'
                  : 'Nutzen & Fokus, Ablauf, Verpflegung & Materialwahl...',
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  /// Rendert die Karte für optionale Ernährungs- & Verpflegungshinweise (Phase 2.5).
  Widget _buildNutritionCard({required bool isDark, required bool isEn}) {
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    return Container(
      key: const Key('builder_nutrition_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_drink_outlined, size: 18, color: accent),
              const SizedBox(width: 8),
              Text(
                isEn
                    ? 'Nutrition & Fueling (optional)'
                    : 'Ernährung & Verpflegung (optional)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: primaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isEn
                ? 'Target carbs, fluids and practical fueling notes for the athlete.'
                : 'Kohlenhydrate/h, Flüssigkeit/h und konkrete Verpflegungshinweise für den Athleten.',
            style: TextStyle(fontSize: 11, color: secondaryText),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('builder_nutrition_carbs_field'),
                  controller: _carbsController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isEn ? 'Carbs (g/h)' : 'Kohlenhydrate (g/h)',
                    hintText: '60',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('builder_nutrition_fluids_field'),
                  controller: _fluidsController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isEn ? 'Fluids (ml/h)' : 'Flüssigkeit (ml/h)',
                    hintText: '650',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('builder_nutrition_notes_field'),
            controller: _nutritionNotesController,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: isEn ? 'Fueling notes' : 'Verpflegungsnotizen',
              hintText: isEn
                  ? 'e.g. 1 gel every 30 min, 1 bottle isotonic drink'
                  : 'z. B. 1 Gel alle 30 min, 1 Flasche Iso-Getränk',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSportSelector(
    String currentSport,
    WorkoutBuilderNotifier notifier,
  ) {
    const sports = [
      ('TRIATHLON', 'Triathlon', Icons.sports_score),
      ('BIKE', 'Rad', Icons.directions_bike),
      ('RUN', 'Lauf', Icons.directions_run),
      ('SWIM', 'Schwimmen', Icons.pool),
      ('STRENGTH', 'Kraft', Icons.fitness_center),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedButton<String>(
        segments: sports.map((s) {
          return ButtonSegment<String>(
            value: s.$1,
            label: Text(s.$2),
            icon: Icon(s.$3, size: 16),
          );
        }).toList(),
        selected: {currentSport.toUpperCase()},
        onSelectionChanged: (set) {
          if (set.isNotEmpty) {
            notifier.setSport(set.first);
          }
        },
      ),
    );
  }

  Widget _buildTextInputCard(
    WorkoutBuilderState state,
    WorkoutBuilderNotifier notifier,
  ) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: state.errors.isNotEmpty
              ? Colors.red.shade400
              : AppColors.cardBorder,
          width: state.errors.isNotEmpty ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.edit_note, size: 18, color: AppColors.navy),
                const SizedBox(width: 6),
                const Text(
                  'Text-Kurzeingabe',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const Spacer(),
                if (state.isValid)
                  const Row(
                    children: [
                      Icon(Icons.check_circle, size: 16, color: Colors.green),
                      SizedBox(width: 4),
                      Text(
                        'Gültig',
                        style: TextStyle(
                          color: Colors.green,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),

            TextField(
              controller: _textController,
              maxLines: 3,
              style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: "z. B. 10' Z1, 4x(4' Z4 / 2' Z1), 10' Z1",
                border: InputBorder.none,
                isDense: true,
                filled: true,
                fillColor: AppColors.cockpit.withValues(alpha: 0.03),
              ),
              onChanged: (val) {
                _isSyncing = true;
                notifier.updateText(val);
                _isSyncing = false;
              },
            ),

            // Syntax-Bausteine
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _getQuickChips(state.sport).map((snippet) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6.0),
                    child: ActionChip(
                      label:
                          Text(snippet, style: const TextStyle(fontSize: 11)),
                      padding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () {
                        final current = _textController.text;
                        final newText =
                            current.isEmpty ? snippet : '$current, $snippet';
                        _textController.text = newText;
                        notifier.updateText(newText);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),

            // Fehleranzeige
            if (state.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: state.errors.map((e) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 14,
                          color: Colors.red,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            e.messageDe,
                            style: TextStyle(
                              color: Colors.red.shade900,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<String> _getQuickChips(String sport) {
    switch (sport.toUpperCase()) {
      case 'BIKE':
        return [
          "10' Z1",
          "4x(4' Z4 / 2' Z1)",
          "3x(10' 90%FTP / 4' Z1)",
          "15' Z2",
          '@90rpm',
        ];
      case 'RUN':
        return [
          '2km Z1',
          '5x(1000m @4:30/km / 90")',
          "6x(3' Z4 / 2' Z2)",
          "15' Z2",
          '1.5km Z1',
        ];
      case 'SWIM':
        return [
          '400m Z1',
          '8x(100m CSS / 20")',
          '4x(100m CSS+4" / 15")',
          "3x(4x(50m Z5 / 15\") / 2')",
          '200m Z1',
        ];
      case 'STRENGTH':
        return [
          "5' Z1",
          '3x(45" frei [Plank] / 15")',
          '3x(45" frei [Side Plank] / 15")',
          "5' frei [Stretching]",
        ];
      default:
        return ["10' Z1", "4x(4' Z4 / 2' Z1)", "10' Z1"];
    }
  }

  Widget _buildMetricsSummaryBar(
    WorkoutBuilderState state, {
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildMetricItem(
            'Dauer',
            state.calculation.formattedDuration,
            Icons.timer_outlined,
            isDark: isDark,
          ),
          _buildMetricItem(
            'Distanz',
            state.calculation.formattedDistance,
            Icons.straighten_outlined,
            isDark: isDark,
          ),
          _buildMetricItem(
            'ORBIT Load',
            state.calculation.formattedLoad,
            Icons.bolt_outlined,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildMetricItem(
    String label,
    String value,
    IconData icon, {
    required bool isDark,
  }) {
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: secondaryText),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 11, color: secondaryText)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: primaryText,
          ),
        ),
      ],
    );
  }

  Widget _buildZoneDistributionCard(
    WorkoutBuilderState state, {
    required bool isDark,
  }) {
    final zones = state.calculation.timeInZonesSec;
    final totalSec = state.calculation.totalDurationSec;
    if (totalSec <= 0) return const SizedBox.shrink();

    final litSec = (zones[1] ?? 0) + (zones[2] ?? 0);
    final mitSec = zones[3] ?? 0;
    final hitSec =
        (zones[4] ?? 0) + (zones[5] ?? 0) + (zones[6] ?? 0) + (zones[7] ?? 0);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Zeit je Zone (Z1–Z7)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: AppColors.primaryText(isDark: isDark),
                ),
              ),
              Text(
                'LIT ${(litSec * 100 / totalSec).round()}% · '
                'MIT ${(mitSec * 100 / totalSec).round()}% · '
                'HIT ${(hitSec * 100 / totalSec).round()}%',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondaryText(isDark: isDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (int z = 1; z <= 7; z++)
                    if ((zones[z] ?? 0) > 0)
                      Expanded(
                        flex: zones[z]!,
                        child: Container(
                          color: AppColors.zoneColor(z, isDark: isDark),
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: [
              for (int z = 1; z <= 7; z++)
                if ((zones[z] ?? 0) > 0)
                  Text(
                    'Z$z: ${zones[z]! ~/ 60}m',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.zoneColor(z, isDark: isDark),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAssumptionsCard(WorkoutBuilderState state) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: Colors.amber),
              SizedBox(width: 6),
              Text(
                'Berechnete Annahmen',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final a in state.calculation.assumptions)
            Padding(
              padding: const EdgeInsets.only(bottom: 2.0),
              child: Text(
                '• $a',
                style: const TextStyle(fontSize: 11, color: Colors.black87),
              ),
            ),
          for (final w in state.calculation.missingThresholdWarnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 2.0),
              child: Text(
                '⚠ $w',
                style: TextStyle(fontSize: 11, color: Colors.red.shade900),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDirectBlockEditor(
    BuildContext context,
    WorkoutBuilderState state,
    WorkoutBuilderNotifier notifier,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final blocks = state.structure?.blocks ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Schnell-Bausteine Leiste (strict COLOR_SYSTEM_V1: Zonenfarben ohne Marken-Volt im Light Mode)
        Row(
          children: [
            Icon(Icons.bolt, size: 16, color: accent),
            const SizedBox(width: 6),
            Text(
              'Baustein hinzufügen',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: AppColors.primaryText(isDark: isDark),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // 1-Klick Zwift/MyWhoosh-Baustein-Palette (Wrap für sofortigen Überblick ohne Scrollen)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildQuickAddButton(
              key: const Key('quick_add_warmup'),
              label: '+ Aufwärmen',
              color: AppColors.zoneColor(1, isDark: isDark),
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.warmup,
                  target: WorkoutTarget.duration(600),
                  intensity: ZoneIntensity.single(1),
                ),
              ),
            ),
            _buildQuickAddButton(
              label: '+ Grundlage (Z2)',
              color: AppColors.zoneColor(2, isDark: isDark),
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.work,
                  target: WorkoutTarget.duration(1200),
                  intensity: ZoneIntensity.single(2),
                ),
              ),
            ),
            _buildQuickAddButton(
              label: '+ Tempo (Z3)',
              color: AppColors.zoneColor(3, isDark: isDark),
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.work,
                  target: WorkoutTarget.duration(600),
                  intensity: ZoneIntensity.single(3),
                ),
              ),
            ),
            _buildQuickAddButton(
              key: const Key('quick_add_work'),
              label: '+ Intervall (Z4)',
              color: AppColors.zoneColor(4, isDark: isDark),
              textColor: Colors.white,
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.work,
                  target: WorkoutTarget.duration(240),
                  intensity: ZoneIntensity.single(4),
                ),
              ),
            ),
            _buildQuickAddButton(
              label: '+ VO2max (Z5)',
              color: AppColors.zoneColor(5, isDark: isDark),
              textColor: Colors.white,
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.work,
                  target: WorkoutTarget.duration(180),
                  intensity: ZoneIntensity.single(5),
                ),
              ),
            ),
            _buildQuickAddButton(
              label: '+ Sprint (Z6)',
              color: AppColors.zoneColor(6, isDark: isDark),
              textColor: Colors.white,
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.work,
                  target: WorkoutTarget.duration(30),
                  intensity: ZoneIntensity.single(6),
                ),
              ),
            ),
            _buildQuickAddButton(
              key: const Key('quick_add_rest'),
              label: '+ Pause (Z1)',
              color: AppColors.subtleSurface(isDark: isDark),
              textColor: AppColors.primaryText(isDark: isDark),
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.rest,
                  target: WorkoutTarget.duration(120),
                  intensity: ZoneIntensity.single(1),
                ),
              ),
            ),
            _buildQuickAddButton(
              key: const Key('quick_add_repeat'),
              label: '+ Wiederholungs-Serie (4x)',
              color: AppColors.zoneColor(6, isDark: isDark),
              textColor: Colors.white,
              onTap: () => notifier.addBlock(
                const RepeatBlock(
                  count: 4,
                  blocks: [
                    StepBlock(
                      role: WorkoutRole.work,
                      target: WorkoutTarget.duration(180),
                      intensity: ZoneIntensity.single(4),
                    ),
                    StepBlock(
                      role: WorkoutRole.rest,
                      target: WorkoutTarget.duration(120),
                      intensity: ZoneIntensity.single(1),
                    ),
                  ],
                ),
              ),
            ),
            _buildQuickAddButton(
              key: const Key('quick_add_cooldown'),
              label: '+ Ausrollen',
              color: AppColors.zoneColor(1, isDark: isDark),
              onTap: () => notifier.addBlock(
                const StepBlock(
                  role: WorkoutRole.cooldown,
                  target: WorkoutTarget.duration(600),
                  intensity: ZoneIntensity.single(1),
                ),
              ),
            ),
            _buildQuickAddButton(
              key: const Key('quick_add_custom'),
              label: '+ Eigener Block...',
              color: accent,
              textColor: onAccent,
              onTap: () => _showBlockEditorSheet(
                context,
                null,
                null,
                notifier,
                state.sport,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Baustein-Übersicht (einladender Leerzustand oder klar gegliederte Liste)
        if (blocks.isEmpty)
          Container(
            key: const Key('builder_empty_state_card'),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            decoration: BoxDecoration(
              color: AppColors.cardBg(isDark: isDark),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.layers_outlined,
                    size: 28,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Noch keine Bausteine angelegt',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText(isDark: isDark),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Starte mit deinem ersten Baustein oder nutze die Schnell-Buttons oben für Aufwärmen, Intervalle und Ausrollen.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.secondaryText(isDark: isDark),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('builder_empty_add_first_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => _showBlockEditorSheet(
                    context,
                    null,
                    null,
                    notifier,
                    state.sport,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text(
                    'Ersten Baustein hinzufügen',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          )
        else ...[
          Row(
            children: [
              Icon(Icons.format_list_numbered_rounded, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                'Ablauf (${blocks.length} ${blocks.length == 1 ? 'Baustein' : 'Bausteine'})',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.primaryText(isDark: isDark),
                ),
              ),
              const Spacer(),
              Text(
                'Tippen zum Bearbeiten',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.secondaryText(isDark: isDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < blocks.length; i++) ...[
            _buildInteractiveBlockCard(
              context: context,
              block: blocks[i],
              index: i,
              totalBlocks: blocks.length,
              notifier: notifier,
              sport: state.sport,
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _buildQuickAddButton({
    Key? key,
    required String label,
    required Color color,
    Color textColor = Colors.white,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: textColor,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  /// Ermittelt die Zonennummer (`1`–`7`) für beliebige Intensitätstypen (Zone, %FTP, %vVO2max, %HRmax, CSS).
  int _resolveIntensityZone(WorkoutIntensity intensity) {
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
      case final PctVvo2maxIntensity v:
        final avg = (v.low + v.high) / 2.0;
        if (avg <= 60) return 2;
        if (avg <= 78) return 3;
        if (avg <= 90) return 4;
        if (avg <= 102) return 5;
        if (avg <= 115) return 6;
        return 7;
      case final PctHrMaxIntensity h:
        final avg = (h.low + h.high) / 2.0;
        if (avg < 65) return 1;
        if (avg <= 75) return 2;
        if (avg <= 84) return 3;
        if (avg <= 92) return 4;
        return 5;
      case final CssOffsetIntensity c:
        if (c.offsetSecPer100m > 5) return 2;
        if (c.offsetSecPer100m > 0) return 3;
        if (c.offsetSecPer100m == 0) return 4;
        return 5;
      default:
        return 2;
    }
  }

  /// Rendert eine interaktive Karte für einen einzelnen Schritt oder eine Wiederholungs-Serie.
  Widget _buildInteractiveBlockCard({
    required BuildContext context,
    required WorkoutBlock block,
    required int index,
    required int totalBlocks,
    required WorkoutBuilderNotifier notifier,
    required String sport,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final border = AppColors.cardBorderFor(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cadenceUnit = sport.toUpperCase() == 'RUN' ? 'spm' : 'rpm';

    if (block is StepBlock) {
      final zoneNum = _resolveIntensityZone(block.intensity);
      final color = AppColors.zoneColor(zoneNum, isDark: isDark);
      final targetDisplay = block.target.formattedDisplay;
      final intensityDisplay = block.intensity.formattedDisplay;
      final cadenceDisplay = block.cadence?.formattedDisplay(unit: cadenceUnit);

      String roleName;
      Color roleColor;
      switch (block.role) {
        case WorkoutRole.warmup:
          roleName = 'Aufwärmen';
          roleColor = AppColors.zoneColor(2, isDark: isDark);
          break;
        case WorkoutRole.work:
          roleName = 'Belastung';
          roleColor = color;
          break;
        case WorkoutRole.rest:
          roleName = 'Pause';
          roleColor = AppColors.zoneColor(1, isDark: isDark);
          break;
        case WorkoutRole.cooldown:
          roleName = 'Ausrollen';
          roleColor = AppColors.zoneColor(3, isDark: isDark);
          break;
        default:
          roleName = 'Intervall';
          roleColor = color;
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: roleColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border:
                        Border.all(color: roleColor.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    roleName,
                    style: TextStyle(
                      color: roleColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _showBlockEditorSheet(
                      context,
                      block,
                      index,
                      notifier,
                      sport,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$targetDisplay @ $intensityDisplay',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: primaryText,
                          ),
                        ),
                        if (cadenceDisplay != null ||
                            (block.note != null &&
                                block.note!.trim().isNotEmpty))
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              [
                                if (cadenceDisplay != null) cadenceDisplay,
                                if (block.note != null &&
                                    block.note!.trim().isNotEmpty)
                                  block.note!.trim(),
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 11,
                                color: secondaryText,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Saubere Tippflächen ohne Overflow auf 360px-Smartphones
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              runSpacing: 4,
              children: [
                IconButton(
                  key: Key('edit_block_$index'),
                  icon: Icon(Icons.tune, size: 18, color: accent),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Bearbeiten',
                  onPressed: () => _showBlockEditorSheet(
                    context,
                    block,
                    index,
                    notifier,
                    sport,
                  ),
                ),
                if (index > 0)
                  IconButton(
                    icon: const Icon(Icons.arrow_upward, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => notifier.moveBlock(index, index - 1),
                    tooltip: 'Nach oben',
                  ),
                if (index < totalBlocks - 1)
                  IconButton(
                    icon: const Icon(Icons.arrow_downward, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => notifier.moveBlock(index, index + 1),
                    tooltip: 'Nach unten',
                  ),
                IconButton(
                  icon: const Icon(Icons.copy, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => notifier.duplicateBlock(index),
                  tooltip: 'Duplizieren',
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: AppColors.statusError(isDark: isDark),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => notifier.deleteBlock(index),
                  tooltip: 'Löschen',
                ),
              ],
            ),
          ],
        ),
      );
    } else if (block is RepeatBlock) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                // Stepper für Wiederholungen 2x bis 30x (strikt COLOR_SYSTEM_V1)
                Container(
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: accent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: Key('repeat_decrement_$index'),
                        icon: Icon(Icons.remove, size: 16, color: accent),
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Wiederholungen verringern',
                        onPressed: block.count > 2
                            ? () => notifier.replaceBlock(
                                  index,
                                  block.copyWith(count: block.count - 1),
                                )
                            : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${block.count}x Serie',
                          key: Key('repeat_count_text_$index'),
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      IconButton(
                        key: Key('repeat_increment_$index'),
                        icon: Icon(Icons.add, size: 16, color: accent),
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Wiederholungen erhöhen',
                        onPressed: block.count < 30
                            ? () => notifier.replaceBlock(
                                  index,
                                  block.copyWith(count: block.count + 1),
                                )
                            : null,
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: Key('edit_repeat_$index'),
                      icon: Icon(Icons.tune, size: 18, color: accent),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Serie konfigurieren',
                      onPressed: () => _showBlockEditorSheet(
                        context,
                        block,
                        index,
                        notifier,
                        sport,
                      ),
                    ),
                    if (index > 0)
                      IconButton(
                        icon: const Icon(Icons.arrow_upward, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => notifier.moveBlock(index, index - 1),
                        tooltip: 'Nach oben',
                      ),
                    if (index < totalBlocks - 1)
                      IconButton(
                        icon: const Icon(Icons.arrow_downward, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => notifier.moveBlock(index, index + 1),
                        tooltip: 'Nach unten',
                      ),
                    IconButton(
                      icon: const Icon(Icons.copy, size: 18),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => notifier.duplicateBlock(index),
                      tooltip: 'Duplizieren',
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: AppColors.statusError(isDark: isDark),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => notifier.deleteBlock(index),
                      tooltip: 'Löschen',
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: block.blocks.map((sub) {
                if (sub is StepBlock) {
                  final z = _resolveIntensityZone(sub.intensity);
                  final zColor = AppColors.zoneColor(z, isDark: isDark);
                  final subCadence =
                      sub.cadence?.formattedDisplay(unit: cadenceUnit);
                  final parts = <String>[
                    '${sub.target.formattedDisplay} @ ${sub.intensity.formattedDisplay}',
                    if (subCadence != null) subCadence,
                    if (sub.note != null && sub.note!.trim().isNotEmpty)
                      sub.note!.trim(),
                  ];
                  return Chip(
                    label: Text(
                      parts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    backgroundColor: zColor.withValues(alpha: 0.18),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: zColor,
                    ),
                    padding: EdgeInsets.zero,
                  );
                }
                return const SizedBox.shrink();
              }).toList(),
            ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  /// Öffnet den V2-Planungsdialog zum Einplanen des Workouts für einen verbundenen Athleten.
  Future<void> _scheduleInCalendar(
    BuildContext context,
    WorkoutBuilderState state, {
    required bool isEn,
  }) async {
    final structure = state.structure;
    if (structure == null) return;

    final customTitle = _titleController.text.trim();
    final fallbackTitle = state.text.isNotEmpty
        ? state.text.split(',').first.trim()
        : '${state.sport} Einheit';
    final effectiveTitle = customTitle.isNotEmpty ? customTitle : fallbackTitle;

    final result = await V2ScheduleWorkoutDialog.show(
      context,
      title: effectiveTitle,
      sport: state.sport,
      description: widget.initialTemplate?.description,
      structure: structure,
      nutrition: _currentNutrition(),
      plannedDurationSec: state.calculation.totalDurationSec,
      plannedLoad: state.calculation.estimatedLoad,
      templateId: widget.initialTemplate?.id,
      preselectedAthleteId: widget.athleteId,
      initialLocalDate: widget.targetLocalDate,
      languageCode: isEn ? 'en' : 'de',
      onCreateOverride: widget.initialTemplate?.code != null
          ? (planned) => ref.read(plannedWorkoutRepositoryProvider).create(
                planned.copyWith(templateCode: widget.initialTemplate!.code),
              )
          : null,
    );

    if (result == null || !context.mounted) return;

    // Relevante Provider für den Ziel-Athleten invalidieren
    ref.invalidate(homeDashboardProvider(result.athleteId));
    ref.invalidate(athleteCurrentWeekWorkoutsProvider(result.athleteId));
    ref.invalidate(athleteCurrentMonthWorkoutsProvider(result.athleteId));
    ref.invalidate(weekSummaryProvider(result.athleteId));

    final parts = result.localDate.split('-');
    final displayDate = parts.length == 3
        ? '${parts[2]}.${parts[1]}.${parts[0].substring(parts[0].length - 2)}'
        : result.localDate;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isEn
              ? 'Scheduled for ${result.athleteName} on $displayDate.'
              : 'Für ${result.athleteName} am $displayDate im Kalender eingeplant.',
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  /// Speichert das aktuelle Workout als neue oder aktualisierte Vorlage inkl. Ernährungsfeld.
  Future<void> _showSaveTemplateDialog(
    BuildContext context,
    WorkoutBuilderState state, {
    required bool isEn,
  }) async {
    final structure = state.structure;
    if (structure == null) return;

    final isSystemOverride =
        widget.initialTemplate != null && widget.initialTemplate!.isSystemTemplate;
    final isEditingExisting = widget.initialTemplate != null &&
        widget.initialTemplate!.id.isNotEmpty &&
        !isSystemOverride;
    final initialTitle = _titleController.text.trim().isNotEmpty
        ? _titleController.text.trim()
        : (widget.initialTemplate?.title ?? '${state.sport} Einheit');

    final titleController = TextEditingController(text: initialTitle);
    final descController = TextEditingController(
      text: _descriptionController.text.trim().isNotEmpty
          ? _descriptionController.text.trim()
          : (widget.initialTemplate?.description ?? ''),
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            isEditingExisting
                ? (isEn ? 'Update template' : 'Vorlage aktualisieren')
                : (isEn ? 'Save as template' : 'Als Vorlage speichern'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('save_template_title_field'),
                controller: titleController,
                decoration: InputDecoration(
                  labelText: isEn ? 'Template title' : 'Titel der Vorlage',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('save_template_description_field'),
                controller: descController,
                decoration: InputDecoration(
                  labelText:
                      isEn ? 'Optional description' : 'Optionale Beschreibung',
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(isEn ? 'Cancel' : 'Abbrechen'),
            ),
            ElevatedButton(
              key: const Key('save_template_confirm_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(isEn ? 'Save' : 'Speichern'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      final ownerId = FirebaseAuth.instance.currentUser?.uid ??
          widget.initialTemplate?.ownerId ??
          widget.athleteId ??
          '';
      if (ownerId.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEn
                    ? 'Please sign in to save templates.'
                    : 'Bitte anmelden, um Vorlagen zu speichern.',
              ),
            ),
          );
        }
        return;
      }

      final repo = WorkoutTemplateRepository();
      final now = DateTime.now();
      final title = titleController.text.trim().isNotEmpty
          ? titleController.text.trim()
          : (isEn ? 'Workout Template' : 'Trainingsvorlage');
      final desc = descController.text.trim();
      final nutrition = _currentNutrition();
      final durationSec = state.calculation.totalDurationSec > 0
          ? state.calculation.totalDurationSec
          : WorkoutTemplate.estimateBlocksDurationSec(structure.blocks);

      if (isEditingExisting) {
        final updated = widget.initialTemplate!.copyWith(
          sport: state.sport,
          title: title,
          description: desc.isNotEmpty ? desc : null,
          structure: structure,
          nutrition: nutrition,
          clearNutrition: nutrition == null,
          estimatedDurationSec: durationSec,
          updatedAt: now,
        );
        await repo.updateTemplate(updated);
      } else {
        // Bei Bearbeitung einer offiziellen R-/L-Katalog-Vorlage bleibt der Code erhalten,
        // sodass die bearbeitete Version in der eigenen Datenbank die Standard-Vorlage ersetzt.
        final template = WorkoutTemplate(
          id: '',
          code: isSystemOverride ? widget.initialTemplate!.code : null,
          ownerId: ownerId,
          visibility: 'SHARED_WITH_MY_ATHLETES',
          sport: state.sport,
          title: title,
          description: desc.isNotEmpty ? desc : null,
          structure: structure,
          nutrition: nutrition,
          estimatedDurationSec: durationSec,
          tags: isSystemOverride
              ? widget.initialTemplate!.tags
              : const <String>[],
          isSystemTemplate: false,
          createdAt: now,
          updatedAt: now,
        );
        await repo.createTemplate(template);
      }

      ref.invalidate(workoutTemplatesProvider);

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (isEditingExisting || isSystemOverride)
                ? (isEn
                    ? 'Template updated.'
                    : 'Vorlage erfolgreich aktualisiert!')
                : (isEn
                    ? 'Template saved.'
                    : 'Vorlage erfolgreich gespeichert!'),
          ),
        ),
      );
    } finally {
      titleController.dispose();
      descController.dispose();
    }
  }

  void _showBlockEditorSheet(
    BuildContext context,
    WorkoutBlock? block,
    int? index,
    WorkoutBuilderNotifier notifier,
    String sport,
  ) {
    final userData = ref.read(userDocumentProvider).value;
    final ftpNum = userData?['metrics']?['ftpWatts'] ?? userData?['ftp'] ?? 250;
    final ftp = (ftpNum as num).toDouble();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _BlockEditorBottomSheet(
        initialBlock: block,
        sport: sport,
        thresholdPower: ftp > 50 ? ftp : 250.0,
        onSave: (newBlock) {
          if (index != null) {
            notifier.updateBlock(index, newBlock);
          } else {
            notifier.addBlock(newBlock);
          }
        },
      ),
    );
  }
}

/// Intensitätsmodus innerhalb des Block-Editor-BottomSheets.
enum _BlockIntensityMode { zone, pctFtp, pctVvo2max, pctHrMax, cssOffset, free }

/// Modal-BottomSheet zur interaktiven Konfiguration eines Trainingsblocks (Zeit/Distanz,
/// sportartgerechte Intensität, optionale Kadenz & Notiz, 360px-safe ohne Row-Overflow).
class _BlockEditorBottomSheet extends StatefulWidget {
  final WorkoutBlock? initialBlock;
  final String sport;
  final double thresholdPower;
  final void Function(WorkoutBlock block) onSave;

  const _BlockEditorBottomSheet({
    this.initialBlock,
    required this.sport,
    this.thresholdPower = 250.0,
    required this.onSave,
  });

  @override
  State<_BlockEditorBottomSheet> createState() =>
      _BlockEditorBottomSheetState();
}

class _BlockEditorBottomSheetState extends State<_BlockEditorBottomSheet> {
  late bool _isRepeat;
  late WorkoutRole _role;
  late bool _isDistanceTarget;
  late int _durationMin;
  late int _durationSec;
  late int _distanceM;
  late _BlockIntensityMode _intensityMode;
  late int _zone;
  late int _pctFtp;
  late int _pctVvo2max;
  late int _pctHrMax;
  late int _cssOffsetSec;
  late int _repeatCount;
  late int _restMin;
  late int _restSec;
  late int _restZone;
  late final TextEditingController _cadenceLowController;
  late final TextEditingController _cadenceHighController;
  late final TextEditingController _noteController;

  String get _upperSport => widget.sport.toUpperCase();

  /// Liefert die zulässigen Intensitätsmodi passend zur gewählten Sportart.
  List<(_BlockIntensityMode, String)> get _availableIntensityModes {
    if (_upperSport == 'RUN') {
      return const [
        (_BlockIntensityMode.zone, 'Zone'),
        (_BlockIntensityMode.pctVvo2max, '% vVO2max'),
        (_BlockIntensityMode.pctHrMax, '% HRmax'),
      ];
    }
    if (_upperSport == 'SWIM') {
      return const [
        (_BlockIntensityMode.zone, 'Zone'),
        (_BlockIntensityMode.cssOffset, 'CSS'),
      ];
    }
    if (_upperSport == 'STRENGTH' || _upperSport == 'OTHER') {
      return const [
        (_BlockIntensityMode.zone, 'Zone'),
        (_BlockIntensityMode.free, 'Frei'),
      ];
    }
    // BIKE & TRIATHLON
    return const [
      (_BlockIntensityMode.zone, 'Zone'),
      (_BlockIntensityMode.pctFtp, '% FTP'),
      (_BlockIntensityMode.pctHrMax, '% HRmax'),
    ];
  }

  @override
  void initState() {
    super.initState();
    _isDistanceTarget = false;
    _distanceM = _upperSport == 'SWIM' ? 200 : 1000;
    _intensityMode = _BlockIntensityMode.zone;
    _zone = 4;
    _pctFtp = 90;
    _pctVvo2max = 90;
    _pctHrMax = 80;
    _cssOffsetSec = 0;
    _repeatCount = 4;
    _restMin = 2;
    _restSec = 0;
    _restZone = 1;

    StepBlock? primaryStep;
    final block = widget.initialBlock;
    if (block is RepeatBlock) {
      _isRepeat = true;
      _repeatCount = block.count;
      primaryStep =
          block.blocks.isNotEmpty && block.blocks.first is StepBlock
              ? block.blocks.first as StepBlock
              : null;
      final second = block.blocks.length > 1 ? block.blocks[1] : null;
      if (second is StepBlock) {
        final d = second.target.durationSec ?? 120;
        _restMin = d ~/ 60;
        _restSec = d % 60;
        _restZone = second.intensity is ZoneIntensity
            ? (second.intensity as ZoneIntensity).low
            : 1;
      }
    } else if (block is StepBlock) {
      _isRepeat = false;
      primaryStep = block;
    } else {
      _isRepeat = false;
    }

    if (primaryStep != null) {
      _role = primaryStep.role;
      if (primaryStep.target.isDistance &&
          (primaryStep.target.distanceM ?? 0) > 0) {
        _isDistanceTarget = true;
        _distanceM = primaryStep.target.distanceM!;
        _durationMin = 4;
        _durationSec = 0;
      } else {
        _isDistanceTarget = false;
        final d = primaryStep.target.durationSec ?? (_isRepeat ? 180 : 300);
        _durationMin = d ~/ 60;
        _durationSec = d % 60;
      }

      switch (primaryStep.intensity) {
        case final PctFtpIntensity f:
          _intensityMode = _BlockIntensityMode.pctFtp;
          _pctFtp = f.low;
        case final PctVvo2maxIntensity v:
          _intensityMode = _BlockIntensityMode.pctVvo2max;
          _pctVvo2max = v.low;
        case final PctHrMaxIntensity h:
          _intensityMode = _BlockIntensityMode.pctHrMax;
          _pctHrMax = h.low.clamp(50, 100);
        case final CssOffsetIntensity c:
          _intensityMode = _BlockIntensityMode.cssOffset;
          _cssOffsetSec = c.offsetSecPer100m.clamp(-10, 15);
        case final FreeIntensity _:
          _intensityMode = _BlockIntensityMode.free;
        case final ZoneIntensity z:
          _intensityMode = _BlockIntensityMode.zone;
          _zone = z.low.clamp(1, 7);
        default:
          _intensityMode = _BlockIntensityMode.zone;
          _zone = 4;
      }
    } else {
      _role = WorkoutRole.work;
      _durationMin = 5;
      _durationSec = 0;
    }

    // Sicherstellen, dass der gewählte Modus zur Sportart passt
    if (!_availableIntensityModes.any((m) => m.$1 == _intensityMode)) {
      _intensityMode = _BlockIntensityMode.zone;
    }

    _cadenceLowController = TextEditingController(
      text: primaryStep?.cadence?.low.toString() ?? '',
    );
    _cadenceHighController = TextEditingController(
      text: primaryStep?.cadence?.high.toString() ?? '',
    );
    _noteController = TextEditingController(text: primaryStep?.note ?? '');
  }

  @override
  void dispose() {
    _cadenceLowController.dispose();
    _cadenceHighController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  int get _liveWatts => ((widget.thresholdPower * _pctFtp) / 100.0).round();

  /// Baut die konfigurierte [WorkoutIntensity].
  WorkoutIntensity _buildIntensity() {
    switch (_intensityMode) {
      case _BlockIntensityMode.pctFtp:
        return PctFtpIntensity(low: _pctFtp, high: _pctFtp);
      case _BlockIntensityMode.pctVvo2max:
        return PctVvo2maxIntensity(low: _pctVvo2max, high: _pctVvo2max);
      case _BlockIntensityMode.pctHrMax:
        return PctHrMaxIntensity(low: _pctHrMax, high: _pctHrMax);
      case _BlockIntensityMode.cssOffset:
        return CssOffsetIntensity(offsetSecPer100m: _cssOffsetSec);
      case _BlockIntensityMode.free:
        return const FreeIntensity();
      case _BlockIntensityMode.zone:
        return ZoneIntensity.single(_zone);
    }
  }

  /// Baut die optionale [WorkoutCadence] aus den Textfeldern.
  WorkoutCadence? _buildCadence() {
    final low = int.tryParse(_cadenceLowController.text.trim());
    final high = int.tryParse(_cadenceHighController.text.trim());
    if (low == null && high == null) return null;
    final resolvedLow = (low ?? high!).clamp(20, 240);
    final resolvedHigh = (high ?? resolvedLow).clamp(resolvedLow, 240);
    return WorkoutCadence(low: resolvedLow, high: resolvedHigh);
  }

  void _save() {
    final WorkoutTarget target;
    if (_isDistanceTarget) {
      target = WorkoutTarget.distance(_distanceM.clamp(25, 100000));
    } else {
      final totalSec = (_durationMin * 60) + _durationSec;
      target = WorkoutTarget.duration(totalSec > 0 ? totalSec : 60);
    }

    final intensity = _buildIntensity();
    final cadence = _buildCadence();
    final noteText = _noteController.text.trim();
    final note = noteText.isNotEmpty ? noteText : null;

    if (_isRepeat) {
      final restTotalSec = (_restMin * 60) + _restSec;
      final validRestSec = restTotalSec > 0 ? restTotalSec : 30;

      final repeatBlock = RepeatBlock(
        count: _repeatCount.clamp(2, 30),
        blocks: [
          StepBlock(
            role: WorkoutRole.work,
            target: target,
            intensity: intensity,
            cadence: cadence,
            note: note,
          ),
          StepBlock(
            role: WorkoutRole.rest,
            target: WorkoutTarget.duration(validRestSec),
            intensity: ZoneIntensity.single(_restZone),
          ),
        ],
      );
      widget.onSave(repeatBlock);
    } else {
      final stepBlock = StepBlock(
        role: _role,
        target: target,
        intensity: intensity,
        cadence: cadence,
        note: note,
      );
      widget.onSave(stepBlock);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final maxScrollExtent = MediaQuery.of(context).size.height * 0.88;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final cadenceUnit = _upperSport == 'RUN' ? 'spm' : 'rpm';

    return Container(
      constraints: BoxConstraints(maxHeight: maxScrollExtent),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        left: 16,
        right: 16,
        top: 16,
      ),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Row(
              children: [
                Icon(Icons.tune, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Trainingsblock anpassen',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: primaryText,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: primaryText),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Divider(color: borderColor),
            const SizedBox(height: 8),

            // Typ-Auswahl (Einzelschritt vs. Wiederholungs-Serie)
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Einzelschritt'),
                    selected: !_isRepeat,
                    onSelected: (sel) {
                      if (sel) setState(() => _isRepeat = false);
                    },
                    selectedColor: accent,
                    backgroundColor: subtleBg,
                    labelStyle: TextStyle(
                      color: !_isRepeat ? onAccent : primaryText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Wiederholung (Serie)'),
                    selected: _isRepeat,
                    onSelected: (sel) {
                      if (sel) setState(() => _isRepeat = true);
                    },
                    selectedColor: accent,
                    backgroundColor: subtleBg,
                    labelStyle: TextStyle(
                      color: _isRepeat ? onAccent : primaryText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_isRepeat) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.repeat, color: accent, size: 20),
                    const SizedBox(width: 10),
                    Text(
                      'Wiederholungen:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: primaryText,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: _repeatCount > 2
                          ? () => setState(() => _repeatCount--)
                          : null,
                    ),
                    Text(
                      '$_repeatCount x',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: accent,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: _repeatCount < 30
                          ? () => setState(() => _repeatCount++)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              Text(
                'Funktion des Schritts:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: secondaryText,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Aufwärmen'),
                    selected: _role == WorkoutRole.warmup,
                    onSelected: (_) =>
                        setState(() => _role = WorkoutRole.warmup),
                  ),
                  ChoiceChip(
                    label: const Text('Belastung'),
                    selected: _role == WorkoutRole.work,
                    onSelected: (_) => setState(() => _role = WorkoutRole.work),
                  ),
                  ChoiceChip(
                    label: const Text('Pause'),
                    selected: _role == WorkoutRole.rest,
                    onSelected: (_) => setState(() => _role = WorkoutRole.rest),
                  ),
                  ChoiceChip(
                    label: const Text('Ausrollen'),
                    selected: _role == WorkoutRole.cooldown,
                    onSelected: (_) =>
                        setState(() => _role = WorkoutRole.cooldown),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],

            // Zielvorgabe: Umschalter zwischen Zeit (Min/Sek) und Distanz (Meter)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        _isRepeat ? 'Ziel Belastungsintervall:' : 'Zielvorgabe:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: secondaryText,
                        ),
                      ),
                      SegmentedButton<bool>(
                        key: const Key('block_editor_target_type_segmented'),
                        segments: const [
                          ButtonSegment<bool>(
                            value: false,
                            label: Text('Zeit'),
                            icon: Icon(Icons.timer_outlined, size: 15),
                          ),
                          ButtonSegment<bool>(
                            value: true,
                            label: Text('Distanz (m)'),
                            icon: Icon(Icons.straighten, size: 15),
                          ),
                        ],
                        selected: {_isDistanceTarget},
                        onSelectionChanged: (set) {
                          if (set.isNotEmpty) {
                            setState(() => _isDistanceTarget = set.first);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (!_isDistanceTarget) ...[
                    Center(
                      child: Text(
                        '${_durationMin.toString().padLeft(2, '0')}:${_durationSec.toString().padLeft(2, '0')} min',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // 1-Klick Zeit-Presets (Zwift/Garmin-Stil)
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in const [
                          (0, 30, '30"'),
                          (1, 0, "1'"),
                          (2, 0, "2'"),
                          (3, 0, "3'"),
                          (4, 0, "4'"),
                          (5, 0, "5'"),
                          (8, 0, "8'"),
                          (10, 0, "10'"),
                          (15, 0, "15'"),
                          (20, 0, "20'"),
                        ])
                          ChoiceChip(
                            label: Text(
                              preset.$3,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: (_durationMin == preset.$1 &&
                                        _durationSec == preset.$2)
                                    ? onAccent
                                    : primaryText,
                              ),
                            ),
                            selected: _durationMin == preset.$1 &&
                                _durationSec == preset.$2,
                            selectedColor: accent,
                            backgroundColor: cardBg,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() {
                              _durationMin = preset.$1;
                              _durationSec = preset.$2;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _durationMin > 0
                              ? () => setState(
                                    () => _durationMin =
                                        (_durationMin - 1).clamp(0, 300),
                                  )
                              : null,
                          child: const Text('-1 min'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () =>
                                _durationMin = (_durationMin + 1).clamp(0, 300),
                          ),
                          child: const Text('+1 min'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _durationSec =
                                (_durationSec == 0 ? 45 : _durationSec - 15),
                          ),
                          child: const Text('-15s'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _durationSec =
                                (_durationSec == 45 ? 0 : _durationSec + 15),
                          ),
                          child: const Text('+15s'),
                        ),
                      ],
                    ),
                  ] else ...[
                    Center(
                      child: Text(
                        WorkoutTarget.distance(_distanceM).formattedDisplay,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _distanceM > 50
                              ? () => setState(
                                    () => _distanceM =
                                        (_distanceM - 100).clamp(50, 50000),
                                  )
                              : null,
                          child: const Text('-100 m'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _distanceM =
                                (_distanceM + 100).clamp(50, 50000),
                          ),
                          child: const Text('+100 m'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(() => _distanceM = 200),
                          child: const Text('200 m'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(() => _distanceM = 400),
                          child: const Text('400 m'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(() => _distanceM = 1000),
                          child: const Text('1 km'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Sportartgerechte Intensitäts-Konfiguration
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Intensität:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: secondaryText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _availableIntensityModes.map((entry) {
                      final isSel = _intensityMode == entry.$1;
                      return ChoiceChip(
                        label: Text(entry.$2),
                        selected: isSel,
                        selectedColor: accent,
                        backgroundColor: cardBg,
                        labelStyle: TextStyle(
                          color: isSel ? onAccent : primaryText,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) =>
                            setState(() => _intensityMode = entry.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  if (_intensityMode == _BlockIntensityMode.zone) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: List.generate(7, (i) {
                        final z = i + 1;
                        final color = AppColors.zoneColor(z, isDark: isDark);
                        final isSel = _zone == z;
                        return FilterChip(
                          showCheckmark: false,
                          selected: isSel,
                          backgroundColor: color.withValues(alpha: 0.15),
                          selectedColor: color,
                          label: Text(
                            'Z$z',
                            style: TextStyle(
                              color: isSel ? AppColors.white : primaryText,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onSelected: (_) => setState(() => _zone = z),
                        );
                      }),
                    ),
                  ] else if (_intensityMode == _BlockIntensityMode.pctFtp) ...[
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          '$_pctFtp % FTP',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            '~ $_liveWatts W (${widget.thresholdPower.toInt()}W FTP)',
                            style: TextStyle(
                              fontSize: 12,
                              color: accent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _pctFtp.toDouble().clamp(40, 160),
                      min: 40,
                      max: 160,
                      divisions: 120,
                      activeColor: accent,
                      onChanged: (val) => setState(() => _pctFtp = val.round()),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _pctFtp = (_pctFtp - 5).clamp(40, 160),
                          ),
                          child: const Text('-5%'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _pctFtp = (_pctFtp - 1).clamp(40, 160),
                          ),
                          child: const Text('-1%'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _pctFtp = (_pctFtp + 1).clamp(40, 160),
                          ),
                          child: const Text('+1%'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () => _pctFtp = (_pctFtp + 5).clamp(40, 160),
                          ),
                          child: const Text('+5%'),
                        ),
                      ],
                    ),
                  ] else if (_intensityMode ==
                      _BlockIntensityMode.pctVvo2max) ...[
                    Text(
                      '$_pctVvo2max % vVO2max',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: accent,
                      ),
                    ),
                    Slider(
                      value: _pctVvo2max.toDouble().clamp(50, 130),
                      min: 50,
                      max: 130,
                      divisions: 80,
                      activeColor: accent,
                      onChanged: (val) =>
                          setState(() => _pctVvo2max = val.round()),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => setState(
                            () =>
                                _pctVvo2max = (_pctVvo2max - 5).clamp(50, 130),
                          ),
                          child: const Text('-5%'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () =>
                                _pctVvo2max = (_pctVvo2max + 5).clamp(50, 130),
                          ),
                          child: const Text('+5%'),
                        ),
                      ],
                    ),
                  ] else if (_intensityMode ==
                      _BlockIntensityMode.pctHrMax) ...[
                    Text(
                      '$_pctHrMax % HRmax',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: accent,
                      ),
                    ),
                    Slider(
                      value: _pctHrMax.toDouble().clamp(50, 100),
                      min: 50,
                      max: 100,
                      divisions: 50,
                      activeColor: accent,
                      onChanged: (val) =>
                          setState(() => _pctHrMax = val.round()),
                    ),
                  ] else if (_intensityMode ==
                      _BlockIntensityMode.cssOffset) ...[
                    Text(
                      CssOffsetIntensity(offsetSecPer100m: _cssOffsetSec)
                          .formattedDisplay,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: accent,
                      ),
                    ),
                    Slider(
                      value: _cssOffsetSec.toDouble().clamp(-10, 15),
                      min: -10,
                      max: 15,
                      divisions: 25,
                      activeColor: accent,
                      onChanged: (val) =>
                          setState(() => _cssOffsetSec = val.round()),
                    ),
                  ] else ...[
                    Text(
                      'Freie Intensität (nach Gefühl / Technik)',
                      style: TextStyle(fontSize: 13, color: secondaryText),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Optionale Kadenz (low–high) & Notiz
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Kadenz ($cadenceUnit) & Notiz (optional):',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: secondaryText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _cadenceLowController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Min ($cadenceUnit)',
                            hintText: _upperSport == 'RUN' ? '175' : '85',
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _cadenceHighController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Max ($cadenceUnit)',
                            hintText: _upperSport == 'RUN' ? '185' : '95',
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notiz / Anweisung',
                      hintText: 'z. B. im Wiegetritt, locker ausrollen',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Wenn Wiederholung: Konfiguration des Pausen-Schritts
            if (_isRepeat) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Pause zwischen den Intervallen:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: secondaryText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        '${_restMin.toString().padLeft(2, '0')}:${_restSec.toString().padLeft(2, '0')} min',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: primaryText,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _restMin > 0
                              ? () => setState(() => _restMin--)
                              : null,
                          child: const Text('-1 min'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(() => _restMin++),
                          child: const Text('+1 min'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () =>
                                _restSec = (_restSec == 0 ? 45 : _restSec - 15),
                          ),
                          child: const Text('-15s'),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(
                            () =>
                                _restSec = (_restSec == 45 ? 0 : _restSec + 15),
                          ),
                          child: const Text('+15s'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Speichern-Button (Light = Navy + Weiß, Dark = Volt + Navy)
            ElevatedButton(
              key: const Key('apply_block_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _save,
              child: const Text(
                'Block anwenden',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
