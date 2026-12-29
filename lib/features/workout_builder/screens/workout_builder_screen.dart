/// Datei-Header: `lib/features/workout_builder/screens/workout_builder_screen.dart`
/// Zweck: Struktureller 2-Spalten-Desktop-Studio-Workout-Builder (`width >= 900 px`)
/// für ORBIT V2.0.0:
/// - Oben (volle Breite): Kompakter Kopf mit Titel/Code, Sportart, Gesamtdauer/Ziel-KPIs
///   und live aktualisierter, klickbarer Z1–Z7-Profilgrafik (`WorkoutProfileChart`).
/// - Links (~60 %): Ruhige, durchnummerierte Baustein-Liste (`WorkoutBlockListRow`) mit
///   komplett leerem Start bei „Neu“ und direktem „Ersten Baustein hinzufügen“-Button.
/// - Rechts (~40 %): Fester Studio-Inspektor (`WorkoutBlockInspectorPanel`) für den
///   ausgewählten Baustein (`Zone`, `% FTP`, `% vVO2max`, `% HFmax` inkl. Live-Vorschau
///   in Watt / Pace / bpm) sowie Reiter für Verpflegung & Einheits-Infos.
/// - Mobile-Abgrenzung (`width < 900 px`): Rendert keinen gequetschten Editor, sondern
///   einen ruhigen, klaren Hinweis (DE & EN) nach `COLOR_SYSTEM_V1.md`, während bestehende
///   Vorlagen in der Bibliothek auf Mobile weiterhin eingesehen & eingeplant werden können.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/screens/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../auth/providers/user_provider.dart';
import '../../calendar/providers/calendar_provider.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../controllers/workout_builder_controller.dart';
import '../domain/workout_calculator.dart';
import '../models/workout_builder_models.dart';
import '../models/workout_nutrition.dart';
import '../models/workout_template.dart';
import '../providers/workout_templates_provider.dart';
import '../repositories/workout_template_repository.dart';
import '../widgets/v2_schedule_workout_dialog.dart';
import '../widgets/workout_block_inspector_panel.dart';
import '../widgets/workout_block_list_row.dart';
import '../widgets/workout_profile_chart.dart';

/// Lädt optionale Schwellenwerte eines Ziel-Athleten für Live-Watt-/Pace-/Puls-Vorschauen.
final _builderAthleteDocProvider =
    FutureProvider.family<Map<String, dynamic>?, String>(
        (ref, athleteId) async {
  if (athleteId.isEmpty || Firebase.apps.isEmpty) return null;
  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(athleteId)
        .get();
    return doc.data();
  } catch (e) {
    debugPrint('[WorkoutBuilderScreen] Athleten-Schwellen nicht geladen: $e');
    return null;
  }
});

/// Desktop-Studio-Screen zum strukturierten Erstellen und Bearbeiten von Trainingseinheiten.
///
/// Was: Stellt ab `width >= 900 px` eine 2-Spalten-Studio-Architektur (Links ~60 %
/// Baustein-Liste, Rechts ~40 % fester Inspektor) mit vollbreiter, klickbarer
/// Zonen-Balkengrafik bereit. Auf Mobile (`width < 900 px`) wird ein ruhiger
/// Hinweis angezeigt, dass der Builder für ORBIT Web (Desktop) optimiert ist.
class WorkoutBuilderScreen extends ConsumerStatefulWidget {
  /// Vorausgewählte Sportart (`BIKE`, `RUN`, `SWIM`, `TRIATHLON`, `STRENGTH`).
  final String sport;

  /// Optionaler initialer Kurztext (z. B. beim Öffnen aus einer bestehenden Definition).
  final String? initialText;

  /// Optionale initiale Baustein-Struktur.
  final WorkoutStructure? initialStructure;

  /// Optionale bestehende Vorlage zum Bearbeiten oder Überschreiben.
  final WorkoutTemplate? initialTemplate;

  /// Optional vorausgewähltes Planungsdatum (`yyyy-MM-dd`).
  final String? targetLocalDate;

  /// Optionale Ziel-Athleten-UID (für Live-Schwellen-Vorschau & direktes Einplanen).
  final String? athleteId;

  /// Optionale Schwellenwerte-Überschreibung für deterministische Widget-Tests.
  final AthleteThresholds? thresholdsOverride;

  /// Optionale HFmax-Überschreibung für deterministische Widget-Tests.
  final int? maxHrOverride;

  /// Erstellt den [WorkoutBuilderScreen].
  const WorkoutBuilderScreen({
    super.key,
    this.sport = 'BIKE',
    this.initialText,
    this.initialStructure,
    this.initialTemplate,
    this.targetLocalDate,
    this.athleteId,
    this.thresholdsOverride,
    this.maxHrOverride,
  });

  /// Mindestbreite (in logischen Pixeln) für den 2-Spalten-Desktop-Studio-Builder.
  static const double desktopMinWidth = 900.0;

  @override
  ConsumerState<WorkoutBuilderScreen> createState() =>
      _WorkoutBuilderScreenState();
}

/// Zustandsklasse für Titel-, Beschreibungs- und Verpflegungs-Controller sowie Dialoge.
class _WorkoutBuilderScreenState extends ConsumerState<WorkoutBuilderScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _carbsController;
  late final TextEditingController _fluidsController;
  late final TextEditingController _nutritionNotesController;
  late final WorkoutBuilderParams _params;

  @override
  void initState() {
    super.initState();
    _params = WorkoutBuilderParams(
      sport: widget.initialTemplate?.sport ?? widget.sport,
      initialText: widget.initialText,
      initialStructure:
          widget.initialStructure ?? widget.initialTemplate?.structure,
    );
    _titleController = TextEditingController(
      text: widget.initialTemplate != null
          ? widget.initialTemplate!.displayTitle
          : '',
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
    _titleController.dispose();
    _descriptionController.dispose();
    _carbsController.dispose();
    _fluidsController.dispose();
    _nutritionNotesController.dispose();
    super.dispose();
  }

  /// Liest das optionale Ernährungs-/Verpflegungsfeld sauber aus den Controllern aus.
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

  /// Ermittelt Schwellenwerte & HFmax für Live-Watt-/Pace-/Puls-Vorschauen.
  (AthleteThresholds, int?) _resolveAthleteThresholds() {
    if (widget.thresholdsOverride != null || widget.maxHrOverride != null) {
      return (
        widget.thresholdsOverride ?? AthleteThresholds.empty,
        widget.maxHrOverride,
      );
    }
    final Map<String, dynamic>? userDoc = (widget.athleteId != null &&
            widget.athleteId!.isNotEmpty)
        ? ref.watch(_builderAthleteDocProvider(widget.athleteId!)).valueOrNull
        : ref.watch(userDocumentProvider).valueOrNull;
    if (userDoc == null) return (AthleteThresholds.empty, null);

    final tMap = userDoc['thresholds'] is Map
        ? Map<String, dynamic>.from(userDoc['thresholds'] as Map)
        : const <String, dynamic>{};
    final pMap = userDoc['profile'] is Map
        ? Map<String, dynamic>.from(userDoc['profile'] as Map)
        : const <String, dynamic>{};

    final ftp = (tMap['ftpWatts'] as num?)?.toDouble() ??
        (userDoc['ftp'] as num?)?.toDouble();
    final lthr = (tMap['lthrBpm'] as num?)?.toInt() ??
        (userDoc['lthr'] as num?)?.toInt();
    final runPace = (tMap['runThresholdPaceSecPerKm'] as num?)?.toInt() ??
        (userDoc['runThresholdPace'] as num?)?.toInt();
    final css = (tMap['swimThresholdPaceSecPer100m'] as num?)?.toInt() ??
        (userDoc['css'] as num?)?.toInt();
    final maxHr = (tMap['maxHrBpm'] as num?)?.toInt() ??
        (pMap['maxHrBpm'] as num?)?.toInt() ??
        (userDoc['maxHeartRate'] as num?)?.toInt();

    return (
      AthleteThresholds(
        ftp: ftp,
        lthr: lthr,
        runThresholdPaceSecPerKm: runPace,
        cssSecPer100m: css,
      ),
      maxHr,
    );
  }

  /// Formatiert eine Gesamtdauer in Sekunden kompakt als `Xh YY min` bzw. `XX min`.
  String _formatTotalDuration(int sec) {
    if (sec <= 0) return '0 min';
    final hours = sec ~/ 3600;
    final mins = (sec % 3600) ~/ 60;
    final remSec = sec % 60;
    if (hours > 0) return '${hours}h ${mins.toString().padLeft(2, '0')}m';
    if (mins > 0 && remSec == 0) return '$mins min';
    if (mins > 0) return '${mins}m ${remSec}s';
    return '${remSec}s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final width = MediaQuery.of(context).size.width;

    // Mobile-Abgrenzung (< 900 px): Kein gequetschter Editor, sondern ruhiger Hinweis
    if (width < WorkoutBuilderScreen.desktopMinWidth) {
      return _buildMobileDesktopOnlyNotice(
        context,
        isDark: isDark,
        isEn: isEn,
      );
    }

    final state = ref.watch(workoutBuilderProvider(_params));
    final notifier = ref.read(workoutBuilderProvider(_params).notifier);
    final (thresholds, maxHrBpm) = _resolveAthleteThresholds();

    final scaffoldBg = AppColors.scaffoldBg(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    final blocks = state.structure?.blocks ?? const <WorkoutBlock>[];
    final selectedIdx = (state.selectedBlockIndex != null &&
            state.selectedBlockIndex! >= 0 &&
            state.selectedBlockIndex! < blocks.length)
        ? state.selectedBlockIndex
        : null;
    final selectedBlock = selectedIdx != null ? blocks[selectedIdx] : null;

    return Scaffold(
      key: const Key('workout_builder_desktop_studio'),
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        foregroundColor: primaryText,
        elevation: 0,
        title: Text(
          widget.initialTemplate != null
              ? '${isEn ? 'Edit' : 'Bearbeiten'}: ${widget.initialTemplate!.displayTitleWithCode}'
              : 'Workout Builder',
          style: TextStyle(color: primaryText, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.undo_rounded),
            tooltip: isEn ? 'Undo' : 'Rückgängig',
            onPressed: state.canUndo ? notifier.undo : null,
          ),
          IconButton(
            icon: const Icon(Icons.redo_rounded),
            tooltip: isEn ? 'Redo' : 'Wiederherstellen',
            onPressed: state.canRedo ? notifier.redo : null,
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            key: const Key('builder_save_template_button'),
            style: OutlinedButton.styleFrom(
              foregroundColor: accent,
              side: BorderSide(color: accent.withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.save_outlined, size: 17),
            label: Text(
              isEn ? 'Save Template' : 'Vorlage speichern',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onPressed: state.isValid
                ? () => _showSaveTemplateDialog(context, state, isEn: isEn)
                : null,
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const Key('builder_schedule_button'),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.calendar_today_rounded, size: 16),
            label: Text(
              isEn ? 'Schedule' : 'Einplanen',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onPressed: state.isValid
                ? () => _scheduleInCalendar(context, state, isEn: isEn)
                : null,
          ),
          const SizedBox(width: 6),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. OBEN (VOLLE BREITE): Kompakter Kopf + klickbare Zonen-Balkengrafik
            Container(
              key: const Key('builder_studio_top_bar'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      // Titel / Code
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const Key('builder_title_field'),
                          controller: _titleController,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: primaryText,
                          ),
                          decoration: InputDecoration(
                            labelText: isEn
                                ? 'Title / Code (e.g. R 14, L 21)'
                                : 'Titel / Code (z. B. R 14, L 21)',
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Sportart-Auswahl
                      _buildSportChips(
                        activeSport: state.sport,
                        notifier: notifier,
                        isDark: isDark,
                        isEn: isEn,
                      ),
                      const SizedBox(width: 12),
                      // Kompakte Ziel-KPIs (Gesamtdauer, geschätzte Belastung, Bausteine)
                      _buildKpiBadge(
                        icon: Icons.schedule_rounded,
                        label: _formatTotalDuration(
                          state.calculation.totalDurationSec,
                        ),
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
                      if (state.calculation.estimatedLoad != null &&
                          state.calculation.estimatedLoad! > 0) ...[
                        _buildKpiBadge(
                          icon: Icons.local_fire_department_outlined,
                          label:
                              '${state.calculation.estimatedLoad!.round()} Load',
                          isDark: isDark,
                        ),
                        const SizedBox(width: 6),
                      ],
                      _buildKpiBadge(
                        icon: Icons.layers_outlined,
                        label: '${blocks.length}',
                        isDark: isDark,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Live aktualisierte, proportionale & klickbare Z1–Z7 Balkengrafik
                  WorkoutProfileChart(
                    structure: state.structure,
                    thresholds: thresholds,
                    height: 132,
                    selectedBlockIndex: selectedIdx,
                    onBlockSelected: notifier.selectBlock,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. HAUPTBEREICH: Links (~60 %) strukturierte Baustein-Liste | Rechts (~40 %) fester Inspektor
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // LINKE SPALTE (~60 %): Quick-Add-Leiste + Baustein-Liste
                  Expanded(
                    flex: 6,
                    child: Container(
                      key: const Key('workout_builder_left_list_column'),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Kompakte Schnell-Baustein-Leiste
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _quickAddChip(
                                key: const Key('quick_add_warmup'),
                                label: isEn ? '+ Warm-up' : '+ Aufwärmen',
                                color: AppColors.zoneColor(1, isDark: isDark),
                                onTap: () => notifier.addBlock(
                                  const StepBlock(
                                    role: WorkoutRole.warmup,
                                    target: WorkoutTarget.duration(600),
                                    intensity: ZoneIntensity.single(1),
                                  ),
                                ),
                              ),
                              _quickAddChip(
                                key: const Key('quick_add_endurance'),
                                label: isEn
                                    ? '+ Endurance (Z2)'
                                    : '+ Grundlage (Z2)',
                                color: AppColors.zoneColor(2, isDark: isDark),
                                onTap: () => notifier.addBlock(
                                  const StepBlock(
                                    role: WorkoutRole.work,
                                    target: WorkoutTarget.duration(1200),
                                    intensity: ZoneIntensity.single(2),
                                  ),
                                ),
                              ),
                              _quickAddChip(
                                key: const Key('quick_add_work'),
                                label: isEn
                                    ? '+ Interval (Z4)'
                                    : '+ Intervall (Z4)',
                                color: AppColors.zoneColor(4, isDark: isDark),
                                onTap: () => notifier.addBlock(
                                  const StepBlock(
                                    role: WorkoutRole.work,
                                    target: WorkoutTarget.duration(240),
                                    intensity: ZoneIntensity.single(4),
                                  ),
                                ),
                              ),
                              _quickAddChip(
                                key: const Key('quick_add_rest'),
                                label:
                                    isEn ? '+ Recovery (Z1)' : '+ Pause (Z1)',
                                color: AppColors.subtleSurface(isDark: isDark),
                                textColor: primaryText,
                                borderColor: borderColor,
                                onTap: () => notifier.addBlock(
                                  const StepBlock(
                                    role: WorkoutRole.rest,
                                    target: WorkoutTarget.duration(120),
                                    intensity: ZoneIntensity.single(1),
                                  ),
                                ),
                              ),
                              _quickAddChip(
                                key: const Key('quick_add_repeat'),
                                label: isEn ? '+ 4× Series' : '+ 4× Serie',
                                color: AppColors.zoneColor(5, isDark: isDark),
                                onTap: () => notifier.addBlock(
                                  const RepeatBlock(
                                    count: 4,
                                    blocks: [
                                      StepBlock(
                                        role: WorkoutRole.work,
                                        target: WorkoutTarget.duration(240),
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
                              _quickAddChip(
                                key: const Key('quick_add_cooldown'),
                                label: isEn ? '+ Cool-down' : '+ Ausrollen',
                                color: AppColors.zoneColor(1, isDark: isDark),
                                onTap: () => notifier.addBlock(
                                  const StepBlock(
                                    role: WorkoutRole.cooldown,
                                    target: WorkoutTarget.duration(600),
                                    intensity: ZoneIntensity.single(1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: borderColor),
                          const SizedBox(height: 12),

                          // Baustein-Liste ODER einladender Leerzustand bei „Neu“
                          Expanded(
                            child: blocks.isEmpty
                                ? _buildEmptyBlocksState(
                                    isDark: isDark,
                                    isEn: isEn,
                                    accent: accent,
                                    onAccent: onAccent,
                                    primaryText: primaryText,
                                    secondaryText: secondaryText,
                                    notifier: notifier,
                                  )
                                : ListView.separated(
                                    itemCount: blocks.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (ctx, i) {
                                      return WorkoutBlockListRow(
                                        block: blocks[i],
                                        index: i,
                                        totalBlocks: blocks.length,
                                        isSelected: selectedIdx == i,
                                        sport: state.sport,
                                        isEn: isEn,
                                        thresholds: thresholds,
                                        maxHrBpm: maxHrBpm,
                                        onSelect: () => notifier.selectBlock(i),
                                        onMoveUp: i > 0
                                            ? () => notifier.moveBlock(i, i - 1)
                                            : null,
                                        onMoveDown: i < blocks.length - 1
                                            ? () => notifier.moveBlock(i, i + 1)
                                            : null,
                                        onDuplicate: () =>
                                            notifier.duplicateBlock(i),
                                        onDelete: () => notifier.deleteBlock(i),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),

                  // RECHTE SPALTE (~40 %): Fester Studio-Inspektor
                  Expanded(
                    flex: 4,
                    child: WorkoutBlockInspectorPanel(
                      selectedIndex: selectedIdx,
                      selectedBlock: selectedBlock,
                      sport: state.sport,
                      isEn: isEn,
                      calculation: state.calculation,
                      thresholds: thresholds,
                      maxHrBpm: maxHrBpm,
                      onUpdateBlock: (updated) {
                        if (selectedIdx != null) {
                          notifier.updateBlock(selectedIdx, updated);
                        }
                      },
                      descriptionController: _descriptionController,
                      carbsController: _carbsController,
                      fluidsController: _fluidsController,
                      nutritionNotesController: _nutritionNotesController,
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

  /// Rendert den ruhigen Hinweis für schmale Mobile-Displays (`width < 900 px`).
  Widget _buildMobileDesktopOnlyNotice(
    BuildContext context, {
    required bool isDark,
    required bool isEn,
  }) {
    final scaffoldBg = AppColors.scaffoldBg(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    return Scaffold(
      key: const Key('workout_builder_mobile_notice'),
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        foregroundColor: primaryText,
        title: const Text('Workout Builder'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.desktop_mac_outlined,
                    size: 30,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isEn
                      ? 'Optimized for ORBIT Web (Desktop)'
                      : 'Für ORBIT Web (Desktop) optimiert',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isEn
                      ? 'The Workout Builder is optimized for ORBIT Web (Desktop). You can still schedule existing templates directly here.'
                      : 'Der Workout-Builder ist für ORBIT Web (Desktop) optimiert. Bestehende Vorlagen kannst du hier direkt einplanen.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: secondaryText,
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('workout_builder_mobile_back_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(
                      isEn ? 'Back to templates' : 'Zurück zu den Vorlagen',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rendert den einladenden Leerzustand in der linken Spalte für ein brandneues Workout.
  Widget _buildEmptyBlocksState({
    required bool isDark,
    required bool isEn,
    required Color accent,
    required Color onAccent,
    required Color primaryText,
    required Color secondaryText,
    required WorkoutBuilderNotifier notifier,
  }) {
    return Center(
      child: Container(
        key: const Key('builder_empty_state_card'),
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.layers_outlined, size: 30, color: accent),
            ),
            const SizedBox(height: 14),
            Text(
              isEn
                  ? 'Start building your workout'
                  : 'Noch keine Bausteine angelegt',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isEn
                  ? 'Add your first block below or use the quick-add buttons above. Edit intensity (% FTP, % vVO2max, % HRmax or Zone) directly in the inspector on the right.'
                  : 'Füge unten deinen ersten Baustein hinzu oder nutze die Schnell-Buttons oben. Dauer und Ziel-Intensität (% FTP, % vVO2max, % HFmax oder Zone) stellst du direkt im rechten Inspektor ein.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: secondaryText,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              key: const Key('builder_empty_add_first_button'),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                notifier.addBlock(
                  const StepBlock(
                    role: WorkoutRole.warmup,
                    target: WorkoutTarget.duration(600),
                    intensity: ZoneIntensity.single(2),
                  ),
                );
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                isEn ? 'Add first block' : 'Ersten Baustein hinzufügen',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Kompakte Sportarten-Auswahl für die obere Studio-Leiste.
  Widget _buildSportChips({
    required String activeSport,
    required WorkoutBuilderNotifier notifier,
    required bool isDark,
    required bool isEn,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);

    final sports = [
      ('BIKE', isEn ? 'Bike' : 'Rad', Icons.directions_bike_rounded),
      ('RUN', isEn ? 'Run' : 'Lauf', Icons.directions_run_rounded),
      ('SWIM', isEn ? 'Swim' : 'Schw.', Icons.pool_rounded),
      ('TRIATHLON', 'Tri', Icons.sports_score_rounded),
      ('STRENGTH', isEn ? 'Strength' : 'Kraft', Icons.fitness_center_rounded),
    ];

    return Wrap(
      spacing: 6,
      children: sports.map((s) {
        final selected = activeSport.toUpperCase() == s.$1;
        return ChoiceChip(
          key: Key('builder_sport_${s.$1}'),
          avatar: Icon(
            s.$3,
            size: 15,
            color: selected ? onAccent : primaryText,
          ),
          label: Text(
            s.$2,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? onAccent : primaryText,
            ),
          ),
          selected: selected,
          selectedColor: accent,
          backgroundColor: subtleBg,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => notifier.setSport(s.$1),
        );
      }).toList(),
    );
  }

  /// Kompaktes KPI-Badge für Gesamtdauer, geschätzte Belastung oder Blockanzahl.
  Widget _buildKpiBadge({
    required IconData icon,
    required String label,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.subtleSurface(isDark: isDark),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: AppColors.secondaryText(isDark: isDark),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryText(isDark: isDark),
            ),
          ),
        ],
      ),
    );
  }

  /// Kompakter 1-Klick-Quick-Add-Button für die linke Spalte.
  Widget _quickAddChip({
    Key? key,
    required String label,
    required Color color,
    Color textColor = Colors.white,
    Color? borderColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
          border: borderColor != null ? Border.all(color: borderColor) : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: textColor,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  /// Öffnet den Planungsdialog zum direkten Einplanen der Einheit für einen Athleten.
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
    final desc = _descriptionController.text.trim();

    final result = await V2ScheduleWorkoutDialog.show(
      context,
      title: effectiveTitle,
      sport: state.sport,
      description: desc.isNotEmpty ? desc : widget.initialTemplate?.description,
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

    final isSystemOverride = widget.initialTemplate != null &&
        widget.initialTemplate!.isSystemTemplate;
    final isEditingExisting = widget.initialTemplate != null &&
        widget.initialTemplate!.id.isNotEmpty &&
        !isSystemOverride;
    final initialTitle = _titleController.text.trim().isNotEmpty
        ? WorkoutTemplate.cleanDisplayTitle(_titleController.text.trim())
        : (widget.initialTemplate?.displayTitle ?? '${state.sport} Einheit');

    final titleController = TextEditingController(text: initialTitle);
    final codeController = TextEditingController(
      text: widget.initialTemplate?.normalizedCode ?? '',
    );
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
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final previewCode =
                WorkoutTemplate.normalizeCode(codeController.text);
            final previewTemplate = WorkoutTemplate(
              id: widget.initialTemplate?.id ?? '',
              code: previewCode,
              ownerId: '',
              sport: state.sport,
              title: titleController.text.trim().isNotEmpty
                  ? titleController.text.trim()
                  : initialTitle,
              structure: structure,
            );
            return AlertDialog(
              title: Text(
                isEditingExisting
                    ? (isEn ? 'Update template' : 'Vorlage aktualisieren')
                    : (isEn ? 'Save as template' : 'Als Vorlage speichern'),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('save_template_title_field'),
                      controller: titleController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText:
                            isEn ? 'Template title' : 'Titel der Vorlage',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('save_template_code_field'),
                      controller: codeController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: isEn
                            ? 'Optional file code (e.g. R01, L11)'
                            : 'Optionales Dateinamen-Kürzel (z. B. R01, L11)',
                        helperText:
                            '${isEn ? 'Filename' : 'Dateiname'}: ${previewTemplate.exportFilename()}',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('save_template_description_field'),
                      controller: descController,
                      decoration: InputDecoration(
                        labelText: isEn
                            ? 'Optional description'
                            : 'Optionale Beschreibung',
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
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
            );
          },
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
      final rawTitle = titleController.text.trim();
      final title = rawTitle.isNotEmpty
          ? WorkoutTemplate.cleanDisplayTitle(rawTitle)
          : (isEn ? 'Workout Template' : 'Trainingsvorlage');
      final normalizedCode = WorkoutTemplate.normalizeCode(codeController.text);
      final desc = descController.text.trim();
      final nutrition = _currentNutrition();
      final durationSec = state.calculation.totalDurationSec > 0
          ? state.calculation.totalDurationSec
          : WorkoutTemplate.estimateBlocksDurationSec(structure.blocks);

      if (isEditingExisting) {
        final updated = widget.initialTemplate!.copyWith(
          sport: state.sport,
          title: title,
          code: normalizedCode,
          clearCode: normalizedCode == null,
          description: desc.isNotEmpty ? desc : null,
          structure: structure,
          nutrition: nutrition,
          clearNutrition: nutrition == null,
          estimatedDurationSec: durationSec,
          updatedAt: now,
        );
        await repo.updateTemplate(updated);
      } else {
        final template = WorkoutTemplate(
          id: '',
          code: normalizedCode,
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
      codeController.dispose();
      descController.dispose();
    }
  }
}
