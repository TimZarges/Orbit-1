/// Datei-Header: `lib/features/workout_builder/screens/workout_template_library_screen.dart`
/// Zweck: Reaktive Workout-Datenbank (Vorlagenbibliothek) mit allen 52 offiziellen
/// ORBIT-Katalog-Einheiten (`R 01`–`R 41` & `L 01`–`L 32`) sowie eigenen/geteilten
/// Coach-Vorlagen, Kurzcode-Suche, Sport- & Quellenfiltern, Favoriten-Herz,
/// Desktop-Split-View (2-Spalten-Grid + 380px Live-Vorschau-Seitenleiste) und
/// Mobile-Detail-BottomSheet.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/screens/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark) und DE/EN-lokalisiert.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/localization/app_strings.dart';
import '../../calendar/providers/calendar_provider.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/workout_block.dart';
import '../models/workout_template.dart';
import '../providers/workout_templates_provider.dart';
import '../repositories/workout_template_repository.dart';
import '../widgets/v2_schedule_workout_dialog.dart';
import '../widgets/workout_profile_chart.dart';
import 'workout_builder_screen.dart';

/// Screen für die Trainings-Datenbank (Vorlagenbibliothek) des Coaches & Athleten.
///
/// Was: Nutzt `ref.watch(workoutTemplatesProvider)` reaktiv kombiniert mit
/// `WorkoutTemplateRepository.filterTemplatesInMemory(...)` für Kurzcode-Suche (`R 14`, `L 27`),
/// Sportfilter, Quellenfilter (`Alle` / `ORBIT Katalog (R & L)` / `Eigene`) und Favoriten.
/// Rendert auf Desktop (`>= 960px`) ein 2-Spalten-Grid mit 380px Live-Vorschau-Seitenleiste
/// und auf Mobile (`< 960px`) eine 1-Spalten-Liste mit Detail-BottomSheet.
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

/// Zustandsklasse für Suche, Filter, Auswahlzustand (Desktop-Preview) und CRUD-Aktionen.
class _WorkoutTemplateLibraryScreenState
    extends ConsumerState<WorkoutTemplateLibraryScreen> {
  String _selectedSport = 'ALL';
  String _sourceFilter = 'ALL';
  bool _onlyFavorites = false;
  String _searchQuery = '';
  String? _selectedTemplateId;
  final TextEditingController _searchController = TextEditingController();
  late List<WorkoutTemplate> _localTestTemplates;

  @override
  void initState() {
    super.initState();
    _localTestTemplates = List<WorkoutTemplate>.from(
      widget.templatesOverride ?? const <WorkoutTemplate>[],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  /// Ermittelt die echte aktuelle Nutzer-UID aus Firebase Auth (mit sicherem Test-Fallback).
  String _resolveOwnerUid() {
    if (Firebase.apps.isNotEmpty) {
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) return uid;
      } catch (e) {
        debugPrint('[WorkoutTemplateLibraryScreen] Auth-UID Fallback: $e');
      }
    }
    return widget.coachId ?? widget.athleteId ?? 'me';
  }

  /// Filtert die Vorlagenliste per `WorkoutTemplateRepository.filterTemplatesInMemory`.
  List<WorkoutTemplate> _applyFilters(
    List<WorkoutTemplate> source, {
    required String ownerUid,
  }) {
    return WorkoutTemplateRepository.filterTemplatesInMemory(
      source,
      sport: _selectedSport,
      searchQuery: _searchQuery,
      onlyFavorites: _onlyFavorites,
      sourceFilter: _sourceFilter,
      currentUserId: ownerUid,
    );
  }

  /// Prüft, ob die gegebene Vorlage vom aktuellen Nutzer gelöscht werden darf.
  bool _canDeleteTemplate(WorkoutTemplate template, String currentUid) {
    return !template.isSystemTemplate && template.ownerId == currentUid;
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
    final isDesktop = MediaQuery.of(context).size.width >= 960;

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
                        ? 'Search code (R 14, L 27), title, tag...'
                        : 'Suche nach Code (R 14, L 27), Titel, Tag...',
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
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: accent, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onChanged: (val) => setState(() => _searchQuery = val),
                ),
                const SizedBox(height: 10),
                // Zeile 1: Sportart-Filterchips + Favoriten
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
                        'BIKE',
                        AppStrings.sportLabel('BIKE', lang: isEn ? 'en' : 'de'),
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'RUN',
                        AppStrings.sportLabel('RUN', lang: isEn ? 'en' : 'de'),
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'SWIM',
                        AppStrings.sportLabel('SWIM', lang: isEn ? 'en' : 'de'),
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'TRIATHLON',
                        AppStrings.sportLabel(
                          'TRIATHLON',
                          lang: isEn ? 'en' : 'de',
                        ),
                        isDark: isDark,
                      ),
                      _buildSportFilterChip(
                        'STRENGTH',
                        AppStrings.sportLabel(
                          'STRENGTH',
                          lang: isEn ? 'en' : 'de',
                        ),
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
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
                const SizedBox(height: 8),
                // Zeile 2: Quellen-Filterchips (Alle / ORBIT Katalog (R & L) / Eigene)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildSourceFilterChip(
                        'ALL',
                        isEn ? 'All Sources' : 'Alle',
                        isDark: isDark,
                      ),
                      _buildSourceFilterChip(
                        'CATALOG',
                        isEn
                            ? 'ORBIT Catalog (R & L)'
                            : 'ORBIT Katalog (R & L)',
                        isDark: isDark,
                      ),
                      _buildSourceFilterChip(
                        'CUSTOM',
                        isEn ? 'My Templates' : 'Eigene',
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: borderColor),

          // Reaktive Vorlagen-Liste (Test-Override oder workoutTemplatesProvider)
          Expanded(
            child: widget.templatesOverride != null
                ? _buildResponsiveContent(
                    _applyFilters(_localTestTemplates, ownerUid: ownerUid),
                    ownerUid: ownerUid,
                    isDark: isDark,
                    isEn: isEn,
                    isDesktop: isDesktop,
                  )
                : ref.watch(workoutTemplatesProvider).when(
                      data: (allTemplates) => _buildResponsiveContent(
                        _applyFilters(allTemplates, ownerUid: ownerUid),
                        ownerUid: ownerUid,
                        isDark: isDark,
                        isEn: isEn,
                        isDesktop: isDesktop,
                      ),
                      loading: () => Center(
                        child: CircularProgressIndicator(color: accent),
                      ),
                      error: (err, _) => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            isEn
                                ? 'Could not load templates: $err'
                                : 'Vorlagen konnten nicht geladen werden: $err',
                            style: TextStyle(color: secondaryText),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
          ),
        ],
      ),
      // Auf Desktop (>= 900 px) links platzieren, damit der FAB niemals die
      // rechte 380-px-Live-Vorschau überlappt.
      floatingActionButtonLocation: MediaQuery.of(context).size.width >= 900
          ? FloatingActionButtonLocation.startFloat
          : FloatingActionButtonLocation.endFloat,
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('library_new_workout_fab'),
        elevation: 0,
        backgroundColor: accent,
        foregroundColor: onAccent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        icon: const Icon(Icons.add),
        label: Text(isEn ? 'New Workout' : 'Neues Workout'),
        onPressed: () {
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => WorkoutBuilderScreen(
                athleteId: widget.athleteId,
                targetLocalDate: widget.targetLocalDate,
              ),
            ),
          );
        },
      ),
    );
  }

  /// Rendert je nach Bildschirmbreite entweder das Desktop-Split-Layout (2-Spalten-Grid +
  /// 380px Live-Vorschau) oder die Mobile-1-Spalten-Liste.
  Widget _buildResponsiveContent(
    List<WorkoutTemplate> templates, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
    required bool isDesktop,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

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
                    ? 'Create a structured workout in the Builder or adjust your filters.'
                    : 'Erstelle eine strukturierte Einheit im Workout-Builder oder passe die Filter an.',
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

    if (!isDesktop) {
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
            isSelected: false,
            onCardTap: () => _showMobileDetailBottomSheet(
              template,
              ownerUid: ownerUid,
              isDark: isDark,
              isEn: isEn,
            ),
          );
        },
      );
    }

    // Desktop (>= 960px): 2-Spalten-Grid links + 380px Live-Vorschau-Seitenleiste rechts
    final selectedTemplate = templates.firstWhere(
      (t) => t.id == _selectedTemplateId,
      orElse: () => templates.first,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: GridView.builder(
            key: const Key('library_desktop_grid'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: 286,
            ),
            itemCount: templates.length,
            itemBuilder: (context, index) {
              final template = templates[index];
              final isSelected = template.id == selectedTemplate.id;
              return _buildTemplateCard(
                template,
                ownerUid: ownerUid,
                isDark: isDark,
                isEn: isEn,
                isSelected: isSelected,
                compactForGrid: true,
                onCardTap: () =>
                    setState(() => _selectedTemplateId = template.id),
              );
            },
          ),
        ),
        VerticalDivider(width: 1, color: borderColor),
        SizedBox(
          width: 380,
          child: _buildDesktopPreviewSidebar(
            selectedTemplate,
            ownerUid: ownerUid,
            isDark: isDark,
            isEn: isEn,
          ),
        ),
      ],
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

  /// Rendert einen Quellen-Filterchip (`Alle` / `ORBIT Katalog (R & L)` / `Eigene`).
  Widget _buildSourceFilterChip(
    String sourceCode,
    String label, {
    required bool isDark,
  }) {
    final isSelected = _sourceFilter == sourceCode;
    final accent = AppColors.primaryAccent(isDark: isDark);
    return Padding(
      padding: const EdgeInsets.only(right: 6.0),
      child: ChoiceChip(
        key: Key('library_source_$sourceCode'),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isSelected ? accent : AppColors.primaryText(isDark: isDark),
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
        selected: isSelected,
        backgroundColor: AppColors.subtleSurface(isDark: isDark),
        selectedColor: accent.withValues(alpha: isDark ? 0.22 : 0.12),
        side: BorderSide(
          color: isSelected ? accent : AppColors.cardBorderFor(isDark: isDark),
        ),
        onSelected: (val) {
          if (val) setState(() => _sourceFilter = sourceCode);
        },
      ),
    );
  }

  /// Rendert eine Vorlagen-Karte inkl. prominentem Code-Badge (`R 14`, `L 27`),
  /// `WorkoutProfileChart`, Favoriten-Herz und geschützten Aktionen.
  Widget _buildTemplateCard(
    WorkoutTemplate template, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
    required bool isSelected,
    required VoidCallback onCardTap,
    bool compactForGrid = false,
  }) {
    final sportColor =
        AppColors.resolveSportColor(template.sport, isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor =
        isSelected ? accent : AppColors.cardBorderFor(isDark: isDark);
    final durationMin = (template.effectiveDurationSec / 60).round();
    final canDelete = _canDeleteTemplate(template, ownerUid);

    return InkWell(
      onTap: onCardTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        key: Key('library_template_card_${template.id}'),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: borderColor,
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Zeile 1: Sportart-Badge (lokalisiert), sprechender Titel, Dauer & Favorit (ohne Legacy-Code-Präfixe)
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: sportColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: sportColor.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    AppStrings.sportLabel(
                      template.sport,
                      lang: isEn ? 'en' : 'de',
                    ),
                    style: TextStyle(
                      color: sportColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                if (template.normalizedCode != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    key: Key('library_card_code_${template.id}'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.cardBorderFor(isDark: isDark),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.insert_drive_file_outlined,
                          size: 12,
                          color: secondaryText,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          template.normalizedCode!,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: primaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    template.title,
                    style: AppTypography.title.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: primaryText,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (durationMin > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$durationMin min',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: secondaryText,
                      ),
                    ),
                  ),
                ],
                IconButton(
                  key: Key('library_card_edit_${template.id}'),
                  icon: Icon(
                    Icons.edit_outlined,
                    color: accent,
                    size: 19,
                  ),
                  padding: const EdgeInsets.only(left: 4),
                  constraints: const BoxConstraints(),
                  tooltip: isEn ? 'Edit' : 'Bearbeiten',
                  onPressed: () => _openInBuilder(template),
                ),
                IconButton(
                  icon: Icon(
                    template.isFavorite
                        ? Icons.favorite
                        : Icons.favorite_border,
                    color: template.isFavorite
                        ? AppColors.statusError(isDark: isDark)
                        : secondaryText,
                    size: 20,
                  ),
                  padding: const EdgeInsets.only(left: 4),
                  constraints: const BoxConstraints(),
                  tooltip: isEn ? 'Favorite' : 'Favorit',
                  onPressed: () => _toggleFavorite(template, ownerUid),
                ),
              ],
            ),

            if (template.description != null &&
                template.description!.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                template.description!,
                style: TextStyle(color: secondaryText, fontSize: 12),
                maxLines: compactForGrid ? 2 : 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],

            const SizedBox(height: 10),

            // Proportionale Z1–Z7 Balkenvorschau
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: WorkoutProfileChart(
                structure: template.structure,
                height: 60,
                showLabels: false,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
            ),

            if (!compactForGrid &&
                template.nutrition != null &&
                template.nutrition!.hasContent) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.cardBorderFor(isDark: isDark),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.local_drink_outlined, size: 14, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        template.nutrition!.formattedSummary(isEn: isEn),
                        style: TextStyle(fontSize: 11.5, color: primaryText),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (template.tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: template.tags.take(compactForGrid ? 3 : 6).map((tag) {
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(fontSize: 11.5, color: secondaryText),
                    ),
                  );
                }).toList(),
              ),
            ],

            if (compactForGrid) const Spacer() else const SizedBox(height: 12),

            // Aktionsleiste: Bei System-/fremden Vorlagen kein Löschen, stattdessen Duplizieren & anpassen
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 6,
              children: [
                TextButton.icon(
                  key: Key('library_duplicate_${template.id}'),
                  icon: const Icon(Icons.copy_outlined, size: 15),
                  label: Text(
                    canDelete
                        ? (isEn ? 'Duplicate' : 'Duplizieren')
                        : (isEn ? 'Copy & edit' : 'Duplizieren & anpassen'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () =>
                      _duplicateTemplate(template, ownerUid, isEn: isEn),
                ),
                if (canDelete) ...[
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
                    onPressed: () =>
                        _confirmDeleteTemplate(template, isEn: isEn),
                  ),
                  OutlinedButton.icon(
                    key: Key('library_edit_${template.id}'),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: Text(
                      isEn ? 'Edit' : 'Bearbeiten',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => _openInBuilder(template),
                  ),
                ],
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
                    isEn ? 'Schedule' : 'Einplanen',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () =>
                      _scheduleTemplateForAthlete(template, isEn: isEn),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Rendert die 380px Live-Vorschau-Seitenleiste am Desktop für die ausgewählte Vorlage.
  Widget _buildDesktopPreviewSidebar(
    WorkoutTemplate template, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
  }) {
    return Container(
      key: const Key('library_desktop_preview_sidebar'),
      color: AppColors.cardBg(isDark: isDark),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: _buildTemplateDetailBody(
          template,
          ownerUid: ownerUid,
          isDark: isDark,
          isEn: isEn,
        ),
      ),
    );
  }

  /// Öffnet auf Mobile (`< 960px`) ein Detail-BottomSheet mit allen Intervall-Schritten.
  void _showMobileDetailBottomSheet(
    WorkoutTemplate template, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          isDark ? AppColors.darkElevatedSurface : AppColors.lightCardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.cardBorderFor(isDark: isDark),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                _buildTemplateDetailBody(
                  template,
                  ownerUid: ownerUid,
                  isDark: isDark,
                  isEn: isEn,
                  closeSheetBeforeAction: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Gemeinsamer Detail-Inhalt für Desktop-Seitenleiste und Mobile-BottomSheet.
  Widget _buildTemplateDetailBody(
    WorkoutTemplate template, {
    required String ownerUid,
    required bool isDark,
    required bool isEn,
    bool closeSheetBeforeAction = false,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final sportColor =
        AppColors.resolveSportColor(template.sport, isDark: isDark);
    final durationMin = (template.effectiveDurationSec / 60).round();
    final cadenceUnit = template.sport.toUpperCase() == 'RUN' ? 'spm' : 'rpm';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kopfzeile mit Sportart-Badge & Dauer (ohne Legacy-Code-Präfixe)
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: sportColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: sportColor.withValues(alpha: 0.45)),
              ),
              child: Text(
                AppStrings.sportLabel(
                  template.sport,
                  lang: isEn ? 'en' : 'de',
                ),
                style: TextStyle(
                  color: sportColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 11.5,
                ),
              ),
            ),
            if (template.normalizedCode != null) ...[
              const SizedBox(width: 8),
              Container(
                key: Key('library_detail_code_${template.id}'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.insert_drive_file_outlined,
                      size: 13,
                      color: secondaryText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      template.normalizedCode!,
                      style: TextStyle(
                        color: primaryText,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Spacer(),
            if (durationMin > 0)
              Text(
                '~ $durationMin min',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: secondaryText,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          template.title,
          style: AppTypography.headline.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: primaryText,
          ),
        ),
        if (template.description != null &&
            template.description!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            template.description!.trim(),
            style: TextStyle(fontSize: 13, color: secondaryText),
          ),
        ],
        const SizedBox(height: 14),

        // Großes Live-Profil-Chart
        WorkoutProfileChart(
          structure: template.structure,
          height: 140,
        ),
        const SizedBox(height: 14),

        // Intervall-Details
        Text(
          isEn ? 'Interval Structure' : 'Intervall-Aufbau',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: primaryText,
          ),
        ),
        const SizedBox(height: 8),
        ..._buildBlockDetailRows(
          template.structure.blocks,
          cadenceUnit: cadenceUnit,
          isDark: isDark,
          subtleBg: subtleBg,
          borderColor: borderColor,
          primaryText: primaryText,
          secondaryText: secondaryText,
          accent: accent,
        ),
        const SizedBox(height: 16),

        // Primäre Aktionen: Einplanen & Als Kopie im Builder öffnen
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: onAccent,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          label: Text(
            isEn ? 'Schedule Workout' : 'Einplanen',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          onPressed: () {
            if (closeSheetBeforeAction) Navigator.of(context).pop();
            _scheduleTemplateForAthlete(template, isEn: isEn);
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: Key('library_edit_template_${template.id}'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: const Icon(Icons.edit_outlined, size: 16),
          label: Text(
            isEn ? 'Edit in Builder' : 'Im Builder bearbeiten',
          ),
          onPressed: () {
            if (closeSheetBeforeAction) Navigator.of(context).pop();
            // Auch offizielle R- und L-Katalog-Einheiten direkt inkl. Code, Nutzen,
            // Verpflegung & Materialwahl im Builder bearbeitbar öffnen.
            _openInBuilder(template);
          },
        ),
      ],
    );
  }

  /// Baut die strukturierten Intervall-Zeilen für Vorschau & BottomSheet.
  List<Widget> _buildBlockDetailRows(
    List<WorkoutBlock> blocks, {
    required String cadenceUnit,
    required bool isDark,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
    int indentLevel = 0,
  }) {
    final rows = <Widget>[];
    for (final block in blocks) {
      if (block is RepeatBlock) {
        rows.add(
          Container(
            margin: EdgeInsets.only(left: indentLevel * 12.0, bottom: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${block.count}× Serie',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 6),
                ..._buildBlockDetailRows(
                  block.blocks,
                  cadenceUnit: cadenceUnit,
                  isDark: isDark,
                  subtleBg: AppColors.cardBg(isDark: isDark),
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  accent: accent,
                  indentLevel: indentLevel + 1,
                ),
              ],
            ),
          ),
        );
      } else if (block is StepBlock) {
        final cadence = block.cadence?.formattedDisplay(unit: cadenceUnit);
        rows.add(
          Container(
            margin: EdgeInsets.only(left: indentLevel * 8.0, bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      block.target.formattedDisplay,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        block.intensity.formattedDisplay,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 11.5,
                          color: accent,
                        ),
                      ),
                    ),
                    if (cadence != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        cadence,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: secondaryText,
                        ),
                      ),
                    ],
                  ],
                ),
                if (block.note != null && block.note!.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    block.note!.trim(),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: secondaryText,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }
    }
    return rows;
  }

  /// Öffnet eine Vorlage im [WorkoutBuilderScreen].
  void _openInBuilder(WorkoutTemplate template) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutBuilderScreen(
          sport: template.sport,
          initialStructure: template.structure,
          initialTemplate: template,
          athleteId: widget.athleteId,
          targetLocalDate: widget.targetLocalDate,
        ),
      ),
    );
  }

  /// Schaltet den Favoritenstatus reaktiv über das Repository um.
  Future<void> _toggleFavorite(
    WorkoutTemplate template,
    String ownerUid,
  ) async {
    if (widget.templatesOverride != null) {
      setState(() {
        final idx =
            _localTestTemplates.indexWhere((t) => t.id == template.id);
        if (idx >= 0) {
          _localTestTemplates[idx] = template.copyWith(
            isFavorite: !template.isFavorite,
          );
        }
      });
      return;
    }
    try {
      final repo = ref.read(workoutTemplateRepositoryProvider);
      await repo.toggleFavorite(
        template.id,
        template.isFavorite,
        template: template,
        ownerId: ownerUid,
      );
    } catch (e) {
      debugPrint('[WorkoutTemplateLibraryScreen] Favorit-Toggle Fehler: $e');
    }
  }

  /// Lädt die Startvorlagen in Firestore, falls der Nutzer noch keine eigenen hat.
  Future<void> _seedInitialTemplates(
    String userId, {
    required bool isEn,
  }) async {
    final repo = ref.read(workoutTemplateRepositoryProvider);
    final count = await repo.seedInitialTemplatesIfEmpty(userId);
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
    }
  }

  /// Dupliziert eine Vorlage (auch System-Katalogvorlagen) als eigene editierbare Kopie.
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
            ownerId: ownerUid,
            isSystemTemplate: false,
            title: '${template.title}${isEn ? ' (Copy)' : ' (Kopie)'}',
          ),
        );
      });
      return;
    }
    final repo = ref.read(workoutTemplateRepositoryProvider);
    final copy = await repo.duplicateTemplate(
      template,
      ownerId: ownerUid,
      suffix: isEn ? ' (Copy)' : ' (Kopie)',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Duplicated "${template.displayTitleWithCode}".'
                : '„${template.displayTitleWithCode}“ dupliziert.',
          ),
        ),
      );
      if (template.isSystemTemplate || template.ownerId != ownerUid) {
        _openInBuilder(copy);
      }
    }
  }

  /// Fragt vor dem Löschen einer eigenen Vorlage nach und entfernt sie aus Firestore.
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

    final repo = ref.read(workoutTemplateRepositoryProvider);
    await repo.deleteTemplate(template.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn ? 'Template deleted.' : 'Vorlage gelöscht.',
          ),
        ),
      );
    }
  }

  /// Öffnet den Planungsdialog und übergibt `templateCode: template.code` beim Erstellen.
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
      onCreateOverride: (planned) => ref
          .read(plannedWorkoutRepositoryProvider)
          .create(planned.copyWith(templateCode: template.code)),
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
                ? '"${template.displayTitleWithCode}" scheduled for ${result.athleteName} ($formattedDate).'
                : '„${template.displayTitleWithCode}“ für ${result.athleteName} eingeplant ($formattedDate).',
          ),
        ),
      );
    }
  }
}
