/// Datei-Header: `lib/features/workout_builder/screens/workout_template_library_screen.dart`
/// Zweck: Coach-Trainings-Datenbank (Vorlagenbibliothek) für ORBIT V2.0.0 Phase 2.5
/// mit Suche, Sportart-Filter (inkl. Triathlon), Favoriten, Z1–Z7-Balkenvorschau,
/// Ernährungs-Badge sowie Duplizieren, Bearbeiten, Löschen und Einplanen pro Athlet.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/screens/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark) und DE/EN-lokalisiert.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../calendar/providers/calendar_provider.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/workout_template.dart';
import '../repositories/workout_template_repository.dart';
import '../widgets/v2_schedule_workout_dialog.dart';
import '../widgets/workout_profile_chart.dart';
import 'workout_builder_screen.dart';

/// Screen für die Trainings-Datenbank (Vorlagenbibliothek) des Coaches & Athleten.
///
/// Was: Listet alle eigenen Vorlagen mit Echtzeit-Suche, Sportart-Filter, Favoriten,
/// proportionaler Z1–Z7-Blockvorschau, Verpflegungs-Hinweis sowie Aktionen zum
/// Duplizieren, Bearbeiten, Löschen und gezielten Einplanen für verbundene Athleten.
/// Warum: Ermöglicht Coaches im Web (und responsiv auf Mobile) einen schnellen
/// Planungs-Workflow ohne doppelte Arbeit und mit 100 % Farbsystem-Treue.
class WorkoutTemplateLibraryScreen extends ConsumerStatefulWidget {
  /// Optional vorausgewählte Athleten-UID beim Öffnen aus dem Athleten-Kontext.
  final String? athleteId;

  /// Optionale Trainer-UID für geteilte Vorlagen.
  final String? coachId;

  /// Optional vorausgewähltes Zieldatum (`yyyy-MM-dd`).
  final String? targetLocalDate;

  /// Optional injizierte Vorlagenliste für automatisierte Widget-Tests.
  final List<WorkoutTemplate>? templatesOverride;

  /// Optionaler Duplizier-Callback für automatisierte Widget-Tests.
  final Future<void> Function(WorkoutTemplate template)? onDuplicateOverride;

  /// Optionaler Lösch-Callback für automatisierte Widget-Tests.
  final Future<void> Function(WorkoutTemplate template)? onDeleteOverride;

  /// Optionaler Planungs-Callback für automatisierte Widget-Tests.
  final Future<void> Function(WorkoutTemplate template)? onScheduleOverride;

  /// Erstellt die [WorkoutTemplateLibraryScreen].
  const WorkoutTemplateLibraryScreen({
    super.key,
    this.athleteId,
    this.coachId,
    this.targetLocalDate,
    this.templatesOverride,
    this.onDuplicateOverride,
    this.onDeleteOverride,
    this.onScheduleOverride,
  });

  @override
  ConsumerState<WorkoutTemplateLibraryScreen> createState() =>
      _WorkoutTemplateLibraryScreenState();
}

/// Zustandsklasse für Suche, Filter, CRUD-Aktionen und Ressourcen-Freigabe (`dispose`).
class _WorkoutTemplateLibraryScreenState
    extends ConsumerState<WorkoutTemplateLibraryScreen> {
  WorkoutTemplateRepository? _repository;
  String _selectedSport = 'ALL';
  bool _onlyFavorites = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  late List<WorkoutTemplate> _localTestTemplates;
  Future<List<WorkoutTemplate>>? _templatesFuture;
  String? _loadedOwnerUid;

  @override
  void initState() {
    super.initState();
    if (widget.templatesOverride == null) {
      _repository = WorkoutTemplateRepository();
    }
    _localTestTemplates = List<WorkoutTemplate>.from(
      widget.templatesOverride ?? const <WorkoutTemplate>[],
    );
  }

  /// Lädt die Vorlagen einmalig aus Firestore (verhindert wiederholte Queries bei jedem Tastendruck).
  void _reloadTemplates(String ownerUid) {
    if (_repository == null) return;
    _loadedOwnerUid = ownerUid;
    _templatesFuture = _repository!.getTemplates(
      userId: ownerUid,
      coachId: widget.coachId,
    );
  }

  /// Formatiert ein ISO-Datum (`yyyy-MM-dd`) ins verbindliche ORBIT-Format `dd.mm.yy`.
  String _formatIsoToDdMmYy(String isoDate) {
    final parsed = DateTime.tryParse(isoDate);
    if (parsed == null) return isoDate;
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    final y = (parsed.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Ermittelt die echte aktuelle Nutzer-UID aus Firebase Auth (statt Platzhalter `'me'`).
  String _resolveOwnerUid() {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && uid.isNotEmpty) return uid;
    } catch (_) {
      // Testumgebung ohne Firebase-Initialisierung
    }
    return widget.coachId ?? widget.athleteId ?? 'me';
  }

  /// Filtert Vorlagen lokal nach Sportart, Favoriten-Status und Suchbegriff.
  List<WorkoutTemplate> _applyFilters(List<WorkoutTemplate> source) {
    return source.where((t) {
      if (_selectedSport != 'ALL' &&
          t.sport.toUpperCase() != _selectedSport.toUpperCase()) {
        return false;
      }
      if (_onlyFavorites && !t.isFavorite) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final titleMatch = t.title.toLowerCase().contains(q);
        final descMatch = t.description?.toLowerCase().contains(q) ?? false;
        final tagMatch = t.tags.any((tag) => tag.toLowerCase().contains(q));
        final nutrMatch =
            t.nutrition?.notes?.toLowerCase().contains(q) ?? false;
        if (!titleMatch && !descMatch && !tagMatch && !nutrMatch) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final ownerUid = _resolveOwnerUid();

    return Scaffold(
      key: const Key('v2_workout_template_library_screen'),
      backgroundColor: AppColors.scaffoldBg(isDark: isDark),
      appBar: AppBar(
        backgroundColor: AppColors.cardBg(isDark: isDark),
        foregroundColor: primaryText,
        title: Text(isEn ? 'Workout Library' : 'Trainings-Datenbank'),
        actions: [
          if (widget.templatesOverride == null)
            IconButton(
              key: const Key('library_seed_templates_btn'),
              icon: const Icon(Icons.download_outlined),
              tooltip: isEn ? 'Load starter templates' : 'Startvorlagen laden',
              onPressed: () => _seedInitialTemplates(ownerUid, isEn: isEn),
            ),
        ],
      ),
      body: Column(
        children: [
          // Suchleiste & Filter-Bar
          Container(
            color: AppColors.cardBg(isDark: isDark),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('library_search_field'),
                  controller: _searchController,
                  style: TextStyle(color: primaryText, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: isEn
                        ? 'Search templates (title, tag, nutrition)...'
                        : 'Vorlagen durchsuchen (Titel, Tag, Verpflegung)...',
                    hintStyle: TextStyle(color: secondaryText, fontSize: 13),
                    prefixIcon: Icon(Icons.search, color: secondaryText),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear, color: secondaryText),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: subtleBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: accent, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onChanged: (val) => setState(() => _searchQuery = val),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildSportFilterChip(
                        'ALL',
                        isEn ? 'All' : 'Alle',
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'TRIATHLON',
                        'Triathlon',
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'BIKE',
                        isEn ? 'Bike' : 'Rad',
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'RUN',
                        isEn ? 'Run' : 'Lauf',
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'SWIM',
                        isEn ? 'Swim' : 'Schwimmen',
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'STRENGTH',
                        isEn ? 'Strength' : 'Kraft',
                        isDark: isDark,
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        key: const Key('library_filter_favorites'),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.favorite,
                              size: 14,
                              color: AppColors.statusError(isDark: isDark),
                            ),
                            const SizedBox(width: 4),
                            Text(isEn ? 'Favorites' : 'Favoriten'),
                          ],
                        ),
                        selected: _onlyFavorites,
                        selectedColor:
                            accent.withValues(alpha: isDark ? 0.22 : 0.12),
                        checkmarkColor: accent,
                        onSelected: (val) =>
                            setState(() => _onlyFavorites = val),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: borderColor),

          // Vorlagen-Liste (entweder Test-Override oder gecachter Firestore-Abruf + In-Memory-Filter)
          Expanded(
            child: widget.templatesOverride != null
                ? _buildTemplateList(
                    _applyFilters(_localTestTemplates),
                    ownerUid: ownerUid,
                    isDark: isDark,
                    isEn: isEn,
                  )
                : Builder(
                    builder: (context) {
                      if (_templatesFuture == null ||
                          _loadedOwnerUid != ownerUid) {
                        _reloadTemplates(ownerUid);
                      }
                      return FutureBuilder<List<WorkoutTemplate>>(
                        future: _templatesFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return Center(
                              child: CircularProgressIndicator(color: accent),
                            );
                          }
                          final allTemplates = snapshot.data ?? const [];
                          return _buildTemplateList(
                            _applyFilters(allTemplates),
                            ownerUid: ownerUid,
                            isDark: isDark,
                            isEn: isEn,
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('library_new_workout_fab'),
        backgroundColor: accent,
        foregroundColor: onAccent,
        icon: const Icon(Icons.add),
        label: Text(isEn ? 'New Workout' : 'Neues Workout'),
        onPressed: () {
          Navigator.of(context)
              .push<void>(
            MaterialPageRoute<void>(
              builder: (_) => WorkoutBuilderScreen(
                athleteId: widget.athleteId,
                targetLocalDate: widget.targetLocalDate,
              ),
            ),
          )
              .then((_) {
            if (!mounted) return;
            setState(() => _reloadTemplates(ownerUid));
          });
        },
      ),
    );
  }

  /// Rendert die gefilterte Liste aller Workout-Vorlagen bzw. den Leerzustand.
  Widget _buildTemplateList(
    List<WorkoutTemplate> templates, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    if (templates.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.collections_bookmark_outlined,
                size: 48,
                color: secondaryText,
              ),
              const SizedBox(height: 12),
              Text(
                isEn ? 'No templates found' : 'Keine Vorlagen gefunden',
                style: AppTypography.title.copyWith(
                  fontSize: 16,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isEn
                    ? 'Create a structured workout in the Builder or load starter templates.'
                    : 'Erstelle eine strukturierte Einheit im Workout-Builder oder lade Startvorlagen.',
                textAlign: TextAlign.center,
                style: TextStyle(color: secondaryText, fontSize: 13),
              ),
              if (widget.templatesOverride == null) ...[
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                  ),
                  icon: const Icon(Icons.download),
                  label: Text(
                    isEn ? 'Load starter templates' : 'Startvorlagen laden',
                  ),
                  onPressed: () => _seedInitialTemplates(ownerUid, isEn: isEn),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: templates.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final template = templates[index];
        return _buildTemplateCard(
          template,
          ownerUid: ownerUid,
          isDark: isDark,
          isEn: isEn,
        );
      },
    );
  }

  /// Rendert einen Sportart-Filter-Chip gemäß `COLOR_SYSTEM_V1.md`.
  Widget _buildSportFilterChip(
    String sportCode,
    String label, {
    required bool isDark,
  }) {
    final isSelected = _selectedSport == sportCode;
    final accent = AppColors.primaryAccent(isDark: isDark);
    return Padding(
      padding: const EdgeInsets.only(right: 6.0),
      child: FilterChip(
        key: Key('library_filter_$sportCode'),
        label: Text(
          label,
          style: TextStyle(
            color: isSelected ? accent : AppColors.primaryText(isDark: isDark),
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
        selected: isSelected,
        backgroundColor: AppColors.subtleSurface(isDark: isDark),
        selectedColor: accent.withValues(alpha: isDark ? 0.22 : 0.12),
        checkmarkColor: accent,
        side: BorderSide(
          color: isSelected ? accent : AppColors.cardBorderFor(isDark: isDark),
        ),
        onSelected: (val) {
          if (val) setState(() => _selectedSport = sportCode);
        },
      ),
    );
  }

  /// Rendert eine Vorlagen-Karte inkl. Z1–Z7-Balkenvorschau, Verpflegung & CRUD-Aktionen.
  Widget _buildTemplateCard(
    WorkoutTemplate template, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
  }) {
    final sportColor =
        AppColors.resolveSportColor(template.sport, isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final durationMin = (template.effectiveDurationSec / 60).round();

    return Container(
      key: Key('library_template_card_${template.id}'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Zeile 1: Sportart-Badge (markenunabhängig), Titel, Dauer & Favorit
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: sportColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: sportColor.withValues(alpha: 0.45)),
                ),
                child: Text(
                  template.sport,
                  style: TextStyle(
                    color: sportColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  template.title,
                  style: AppTypography.title.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: primaryText,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (durationMin > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$durationMin min',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: secondaryText,
                    ),
                  ),
                ),
              IconButton(
                icon: Icon(
                  template.isFavorite ? Icons.favorite : Icons.favorite_border,
                  color: template.isFavorite
                      ? AppColors.statusError(isDark: isDark)
                      : secondaryText,
                  size: 20,
                ),
                tooltip: isEn ? 'Favorite' : 'Favorit',
                onPressed: () async {
                  if (widget.templatesOverride != null) {
                    setState(() {
                      final idx = _localTestTemplates
                          .indexWhere((t) => t.id == template.id);
                      if (idx >= 0) {
                        _localTestTemplates[idx] = template.copyWith(
                          isFavorite: !template.isFavorite,
                        );
                      }
                    });
                    return;
                  }
                  await _repository!.toggleFavorite(
                    template.id,
                    template.isFavorite,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),

          if (template.description != null &&
              template.description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              template.description!,
              style: TextStyle(color: secondaryText, fontSize: 12),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          const SizedBox(height: 10),

          // Proportionale Z1–Z7 Balkenvorschau
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: WorkoutProfileChart(
              structure: template.structure,
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
          ),

          // Optionales Ernährungs-Badge
          if (template.nutrition != null && template.nutrition!.hasContent) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Icon(Icons.local_drink_outlined, size: 14, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      template.nutrition!.formattedSummary(isEn: isEn),
                      style: TextStyle(fontSize: 11, color: primaryText),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Tags
          if (template.tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: template.tags.map((tag) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(fontSize: 10, color: secondaryText),
                  ),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 12),

          // Aktionsleiste: Duplizieren, Löschen, Bearbeiten, Planen für Athlet
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton.icon(
                key: Key('library_duplicate_${template.id}'),
                icon: const Icon(Icons.copy_outlined, size: 15),
                label: Text(
                  isEn ? 'Duplicate' : 'Duplizieren',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () =>
                    _duplicateTemplate(template, ownerUid, isEn: isEn),
              ),
              TextButton.icon(
                key: Key('library_delete_${template.id}'),
                icon: Icon(
                  Icons.delete_outline,
                  size: 15,
                  color: AppColors.statusError(isDark: isDark),
                ),
                label: Text(
                  isEn ? 'Delete' : 'Löschen',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.statusError(isDark: isDark),
                  ),
                ),
                onPressed: () => _confirmDeleteTemplate(template, isEn: isEn),
              ),
              OutlinedButton.icon(
                key: Key('library_edit_${template.id}'),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(
                  isEn ? 'Edit' : 'Bearbeiten',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () {
                  Navigator.of(context)
                      .push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => WorkoutBuilderScreen(
                        sport: template.sport,
                        initialStructure: template.structure,
                        initialTemplate: template,
                        athleteId: widget.athleteId,
                        targetLocalDate: widget.targetLocalDate,
                      ),
                    ),
                  )
                      .then((_) {
                    if (!mounted) return;
                    setState(() => _reloadTemplates(ownerUid));
                  });
                },
              ),
              ElevatedButton.icon(
                key: Key('library_schedule_${template.id}'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                icon: const Icon(Icons.calendar_today_outlined, size: 15),
                label: Text(
                  isEn ? 'Schedule' : 'Planen',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () =>
                    _scheduleTemplateForAthlete(template, isEn: isEn),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lädt die Startvorlagen in Firestore, falls der Coach noch keine Vorlagen hat.
  Future<void> _seedInitialTemplates(
    String userId, {
    required bool isEn,
  }) async {
    final count = await _repository!.seedInitialTemplatesIfEmpty(userId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? (isEn
                    ? 'Loaded $count starter templates.'
                    : '$count Startvorlagen erfolgreich geladen!')
                : (isEn
                    ? 'Templates already exist.'
                    : 'Vorlagen sind bereits vorhanden.'),
          ),
        ),
      );
      setState(() => _reloadTemplates(userId));
    }
  }

  /// Dupliziert eine Vorlage in der Datenbank.
  Future<void> _duplicateTemplate(
    WorkoutTemplate template,
    String ownerUid, {
    required bool isEn,
  }) async {
    if (widget.onDuplicateOverride != null) {
      await widget.onDuplicateOverride!(template);
      return;
    }
    if (widget.templatesOverride != null) {
      setState(() {
        _localTestTemplates.add(
          template.copyWith(
            id: '${template.id}_copy',
            title: '${template.title}${isEn ? ' (Copy)' : ' (Kopie)'}',
          ),
        );
      });
      return;
    }
    await _repository!.duplicateTemplate(
      template,
      ownerId: ownerUid,
      suffix: isEn ? ' (Copy)' : ' (Kopie)',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Duplicated "${template.title}".'
                : '„${template.title}“ dupliziert.',
          ),
        ),
      );
      setState(() => _reloadTemplates(ownerUid));
    }
  }

  /// Fragt vor dem Löschen einer Vorlage sauber nach und entfernt sie aus Firestore.
  Future<void> _confirmDeleteTemplate(
    WorkoutTemplate template, {
    required bool isEn,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEn ? 'Delete template?' : 'Vorlage löschen?'),
        content: Text(
          isEn
              ? 'Delete "${template.title}" from your library? Existing scheduled workouts stay intact.'
              : 'Möchtest du „${template.title}“ aus deiner Trainings-Datenbank entfernen? Bereits eingeplante Einheiten bleiben erhalten.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isEn ? 'Cancel' : 'Abbrechen'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isEn ? 'Delete' : 'Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    if (widget.onDeleteOverride != null) {
      await widget.onDeleteOverride!(template);
      return;
    }
    if (widget.templatesOverride != null) {
      setState(() {
        _localTestTemplates.removeWhere((t) => t.id == template.id);
      });
      return;
    }

    await _repository!.deleteTemplate(template.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn ? 'Template deleted.' : 'Vorlage gelöscht.',
          ),
        ),
      );
      setState(() => _reloadTemplates(_resolveOwnerUid()));
    }
  }

  /// Öffnet den Athleten- & Datums-Planungsdialog und erstellt eine Kopie in `plannedWorkouts`.
  Future<void> _scheduleTemplateForAthlete(
    WorkoutTemplate template, {
    required bool isEn,
  }) async {
    if (widget.onScheduleOverride != null) {
      await widget.onScheduleOverride!(template);
      return;
    }

    final result = await V2ScheduleWorkoutDialog.show(
      context,
      title: template.title,
      sport: template.sport,
      description: template.description,
      structure: template.structure,
      nutrition: template.nutrition,
      plannedDurationSec: template.effectiveDurationSec,
      templateId: template.id,
      preselectedAthleteId: widget.athleteId,
      initialLocalDate: widget.targetLocalDate,
      languageCode: isEn ? 'en' : 'de',
    );

    if (result != null && mounted) {
      ref.invalidate(homeDashboardProvider(result.athleteId));
      ref.invalidate(athleteCurrentWeekWorkoutsProvider(result.athleteId));
      ref.invalidate(athleteCurrentMonthWorkoutsProvider(result.athleteId));
      ref.invalidate(weekSummaryProvider(result.athleteId));

      final formattedDate = _formatIsoToDdMmYy(result.localDate);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? '"${template.title}" scheduled for ${result.athleteName} ($formattedDate).'
                : '„${template.title}“ für ${result.athleteName} eingeplant ($formattedDate).',
          ),
        ),
      );
    }
  }
}
