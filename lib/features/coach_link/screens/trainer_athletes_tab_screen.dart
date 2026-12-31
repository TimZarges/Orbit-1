/// Datei-Header: `lib/features/coach_link/screens/trainer_athletes_tab_screen.dart`
/// Zweck: Professionelles Coach-Desktop- und Web-Dashboard für Trainer im V2-Modus
/// (Kader-Tabelle, Mehrathleten-Wochenraster, Tastaturkürzel, Massenzuweisung) mit
/// vollständiger Farbsystem-Treue gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/coach_link/screens/`).
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_spacing.dart';
import '../../../core/design/app_typography.dart';
import '../../auth/providers/auth_provider.dart';
import '../../calendar/screens/calendar_screen.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/coach_dashboard_athlete.dart';
import '../models/coach_global_mode.dart';
import '../models/coach_view_preference.dart';
import '../models/v1_coach_athlete_link.dart';
import '../providers/coach_dashboard_provider.dart';
import '../providers/coach_global_mode_provider.dart';
import '../providers/v1_coach_connection_provider.dart';
import '../widgets/batch_assign_dialog.dart';
import '../widgets/coach_athletes_table.dart';
import '../widgets/create_threshold_proposal_dialog.dart';
import '../widgets/keyboard_shortcuts_dialog.dart';
import '../widgets/multi_athlete_week_grid.dart';
import 'athlete_context_wrapper.dart';
import 'v1_coach_athletes_tab.dart';

/// Ansichtsmodus im Trainer-Kader-Dashboard (Tabelle vs. Wochenraster).
enum CoachViewMode {
  /// Tabellarische Kader-Übersicht mit Sortierung, Status & Downloads.
  table,

  /// Mehrathleten-Wochenraster mit Drag & Drop.
  weekGrid,
}

/// Professionelles Coach-Desktop- und Web-Dashboard für Trainer.
///
/// Was: Rendert im V1-Modus die schlanke [V1CoachAthletesTab] und im V2-Modus das
/// vollständige Coach-Dashboard mit O(1)-Reads über `coachDashboard/{coachId}/athletes`,
/// Umschaltung zwischen Tabelle und Wochenraster, Massenzuweisung und Tastaturkürzeln.
/// Warum: Verbindet Web- und Desktop-Produktivität mit strikter `COLOR_SYSTEM_V1`-Treue
/// (Light Mode = Logo-Navy `#001F47`, kein Volt; Dark Mode = Logo-Volt `#CDFB17`).
class TrainerAthletesTabScreen extends ConsumerStatefulWidget {
  /// Erstellt das Trainer-Kader-Dashboard.
  const TrainerAthletesTabScreen({super.key});

  @override
  ConsumerState<TrainerAthletesTabScreen> createState() =>
      _TrainerAthletesTabScreenState();
}

/// Zustandsklasse für [TrainerAthletesTabScreen] mit Ressourcen-Freigabe (`dispose`).
class _TrainerAthletesTabScreenState
    extends ConsumerState<TrainerAthletesTabScreen> {
  CoachViewMode _viewMode = CoachViewMode.table;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String? _inviteCode;
  bool _isCreatingInvite = false;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// Erzeugt serverseitig über die Cloud Function `createInvite` einen Einladungscode.
  Future<void> _generateInvite() async {
    setState(() => _isCreatingInvite = true);
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'europe-west3')
          .httpsCallable('createInvite')
          .call();
      setState(() {
        _inviteCode = result.data['code'] as String?;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Fehler: $e')));
      }
    } finally {
      if (mounted) setState(() => _isCreatingInvite = false);
    }
  }

  /// Öffnet den Kalender eines verknüpften Athleten im [AthleteContextWrapper].
  void _openAthleteContext(String athleteId, String name) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AthleteContextWrapper(
          athleteId: athleteId,
          athleteName: name,
          child: CalendarScreen(athleteId: athleteId),
        ),
      ),
    );
  }

  /// Öffnet den Dialog zum Vorschlagen eines neuen Schwellenwerts für einen Athleten.
  void _openThresholdProposal(String coachId, CoachDashboardAthlete athlete) {
    CreateThresholdProposalDialog.show(
      context,
      coachId: coachId,
      athleteId: athlete.athleteId,
      athleteName: athlete.name,
    );
  }

  /// Öffnet die Massenzuweisung von Workouts für alle ausgewählten Athleten.
  void _openBatchAssign(String coachId, List<String> athleteIds) {
    BatchAssignDialog.show(
      context,
      coachId: coachId,
      athleteIds: athleteIds,
      onCompleted: () {
        ref.read(coachSelectedAthleteIdsProvider.notifier).state = {};
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Im V1.0.0-Standardbetrieb ausschließlich die aufgeräumte V1-Coach-Ansicht rendern
    final isV2Enabled = ref.watch(
      releaseConfigProvider.select((cfg) => cfg.isV2Enabled),
    );
    if (!isV2Enabled) {
      return const V1CoachAthletesTab();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final coachId = ref.watch(authStateChangesProvider).valueOrNull?.uid ?? '';
    final athletes = ref.watch(coachFilteredAthletesProvider(coachId));
    final selectedIds = ref.watch(coachSelectedAthleteIdsProvider);
    final activePref = ref.watch(coachActivePreferenceProvider);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.slash, shift: true): () {
          KeyboardShortcutsDialog.show(context);
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: AppColors.scaffoldBg(isDark: isDark),
          appBar: AppBar(
            backgroundColor: AppColors.cardBg(isDark: isDark),
            foregroundColor: AppColors.primaryText(isDark: isDark),
            title: const Text('Kader & Athleten'),
            actions: [
              // Einladungscode generieren
              IconButton(
                icon: const Icon(Icons.person_add_outlined),
                tooltip: 'Athleten einladen',
                onPressed: () => _showInviteDialog(context),
              ),
              // Tastaturkürzel-Übersicht
              IconButton(
                icon: const Icon(Icons.help_outline),
                tooltip: 'Tastaturkürzel (?)',
                onPressed: () => KeyboardShortcutsDialog.show(context),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final isWide =
                  constraints.maxWidth >= AppSpacing.breakpointCompact;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Toolbar: Suche, Filter & Ansichten-Umschalter
                  _buildToolbar(
                    context,
                    coachId,
                    selectedIds,
                    activePref,
                    isWide,
                    isDark: isDark,
                  ),
                  Divider(
                    height: 1,
                    color: AppColors.cardBorderFor(isDark: isDark),
                  ),
                  // Ausstehende Anfragen & offene E-Mail-Einladungen (PENDING)
                  _buildPendingRequestsBanner(context, isDark: isDark),
                  // Hauptansicht: Tabelle oder Wochenraster
                  Expanded(
                    child: _viewMode == CoachViewMode.table
                        ? CoachAthletesTable(
                            athletes: athletes,
                            onAthleteOpen: _openAthleteContext,
                            onCreateProposal: (athlete) =>
                                _openThresholdProposal(coachId, athlete),
                            onDisconnectAthlete: (athlete) =>
                                _confirmDisconnectAthlete(context, athlete),
                          )
                        : MultiAthleteWeekGrid(
                            athletes: athletes,
                            coachId: coachId,
                            onDrop: (
                              workout,
                              targetAthleteId,
                              targetDate,
                              isCopy,
                            ) {
                              // Drop-Aktion wird direkt vom Wochenraster verarbeitet
                            },
                            onAthleteClick: _openAthleteContext,
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Rendert die responsive Steuerungsleiste (Suche, Modus, Ansicht, Sportart, Filter).
  Widget _buildToolbar(
    BuildContext context,
    String coachId,
    Set<String> selectedIds,
    CoachViewPreference activePref,
    bool isWide, {
    required bool isDark,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final globalMode = ref.watch(coachGlobalModeProvider);

    return Container(
      key: const Key('coach_dashboard_toolbar'),
      color: AppColors.cardBg(isDark: isDark),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Sucheingabe mit Theme-gerechter Subtilfläche
          SizedBox(
            width: isWide ? 240 : double.infinity,
            height: 38,
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              style: TextStyle(color: primaryText, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Suche (/ oder ⌘K)...',
                hintStyle: TextStyle(color: secondaryText, fontSize: 13),
                prefixIcon: Icon(Icons.search, size: 18, color: secondaryText),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 16, color: secondaryText),
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(coachAthleteSearchQueryProvider.notifier)
                              .state = '';
                          setState(() {});
                        },
                      )
                    : null,
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 0, horizontal: 10),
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
              ),
              onChanged: (val) {
                ref.read(coachAthleteSearchQueryProvider.notifier).state = val;
                setState(() {});
              },
            ),
          ),

          // Globaler Modus-Umschalter (Einfach & Download vs. Vollanalyse)
          SegmentedButton<CoachGlobalMode>(
            segments: const [
              ButtonSegment(
                value: CoachGlobalMode.simpleDownload,
                icon: Icon(Icons.file_download_outlined, size: 16),
                label: Text(
                  'Einfach & Download',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
              ButtonSegment(
                value: CoachGlobalMode.fullAnalysis,
                icon: Icon(Icons.analytics_outlined, size: 16),
                label: Text(
                  'Vollanalyse',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
            selected: {globalMode},
            onSelectionChanged: (set) => ref
                .read(settingsControllerProvider.notifier)
                .setCoachMode(set.first),
            style: SegmentedButton.styleFrom(
              backgroundColor: subtleBg,
              foregroundColor: primaryText,
              selectedBackgroundColor: accent,
              selectedForegroundColor: onAccent,
              side: BorderSide(color: borderColor),
            ),
          ),

          // Ansichten-Segment (Tabelle vs. Wochenraster)
          SegmentedButton<CoachViewMode>(
            segments: const [
              ButtonSegment(
                value: CoachViewMode.table,
                icon: Icon(Icons.table_chart_outlined, size: 16),
                label: Text('Tabelle', style: TextStyle(fontSize: 12)),
              ),
              ButtonSegment(
                value: CoachViewMode.weekGrid,
                icon: Icon(Icons.calendar_view_week_outlined, size: 16),
                label: Text('Wochenraster', style: TextStyle(fontSize: 12)),
              ),
            ],
            selected: {_viewMode},
            onSelectionChanged: (set) => setState(() => _viewMode = set.first),
            style: SegmentedButton.styleFrom(
              backgroundColor: subtleBg,
              foregroundColor: primaryText,
              selectedBackgroundColor: accent,
              selectedForegroundColor: onAccent,
              side: BorderSide(color: borderColor),
            ),
          ),

          // Sportart-Filter mit sauberer Theme-Dropdown-Fläche
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: DropdownButton<String?>(
              value: activePref.filterSport,
              dropdownColor: AppColors.cardBg(isDark: isDark),
              style: TextStyle(fontSize: 12, color: primaryText),
              hint: Text(
                'Alle Sportarten',
                style: TextStyle(fontSize: 12, color: secondaryText),
              ),
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(
                  value: null,
                  child: Text('Alle Sportarten', style: TextStyle(fontSize: 12)),
                ),
                DropdownMenuItem(
                  value: 'TRIATHLON',
                  child: Text('Triathlon', style: TextStyle(fontSize: 12)),
                ),
                DropdownMenuItem(
                  value: 'RUN',
                  child: Text('Lauf', style: TextStyle(fontSize: 12)),
                ),
                DropdownMenuItem(
                  value: 'BIKE',
                  child: Text('Rad', style: TextStyle(fontSize: 12)),
                ),
                DropdownMenuItem(
                  value: 'SWIM',
                  child: Text('Schwimmen', style: TextStyle(fontSize: 12)),
                ),
              ],
              onChanged: (sport) {
                ref.read(coachActivePreferenceProvider.notifier).state =
                    activePref.copyWith(filterSport: sport);
              },
            ),
          ),

          // Alerts-Filter Chip (Light: Navy-Tint, Dark: Volt-Tint)
          FilterChip(
            label: Text(
              'Nur Auffälligkeiten',
              style: TextStyle(
                fontSize: 12,
                color: activePref.alertOnly ? accent : primaryText,
                fontWeight:
                    activePref.alertOnly ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            selected: activePref.alertOnly,
            backgroundColor: subtleBg,
            selectedColor: accent.withValues(alpha: isDark ? 0.22 : 0.12),
            checkmarkColor: accent,
            side: BorderSide(
              color: activePref.alertOnly ? accent : borderColor,
            ),
            onSelected: (val) {
              ref.read(coachActivePreferenceProvider.notifier).state =
                  activePref.copyWith(alertOnly: val);
            },
          ),

          // Massenzuweisungs-Button (wenn Athleten ausgewählt sind)
          if (selectedIds.isNotEmpty) ...[
            ElevatedButton.icon(
              onPressed: () => _openBatchAssign(coachId, selectedIds.toList()),
              icon: const Icon(Icons.group_add, size: 16),
              label: Text('Massenzuweisung (${selectedIds.length})'),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Zeigt ausstehende Verbindungsanfragen (`PENDING`) und offene E-Mail-Einladungen
  /// kompakt über dem Kader an und erlaubt das sofortige Zurückziehen.
  Widget _buildPendingRequestsBanner(
    BuildContext context, {
    required bool isDark,
  }) {
    final allLinks =
        ref.watch(v1CoachAthletesStreamProvider).valueOrNull ?? const [];
    final pendingLinks = allLinks.where((l) => l.isPending).toList();
    final pendingInvites =
        ref.watch(v1CoachPendingEmailInvitesStreamProvider).valueOrNull ??
            const [];

    if (pendingLinks.isEmpty && pendingInvites.isEmpty) {
      return const SizedBox.shrink();
    }

    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final warningColor = AppColors.statusWarning(isDark: isDark);

    return Container(
      key: const Key('coach_pending_requests_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: subtleBg,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.hourglass_top, size: 16, color: warningColor),
              const SizedBox(width: 6),
              Text(
                'Ausstehende Anfragen (${pendingLinks.length + pendingInvites.length})',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final link in pendingLinks)
                _buildPendingChip(
                  context,
                  label: link.athleteName.isNotEmpty
                      ? link.athleteName
                      : link.athleteEmail,
                  subtitle: 'Wartet auf Freigabe',
                  isDark: isDark,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  onWithdraw: () => _withdrawPendingLink(context, link),
                ),
              for (final invite in pendingInvites)
                _buildPendingChip(
                  context,
                  label: invite.athleteEmail,
                  subtitle: 'E-Mail-Einladung offen',
                  isDark: isDark,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  onWithdraw: () => _withdrawPendingEmailInvite(
                    context,
                    invite.inviteId,
                    invite.athleteEmail,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Rendert eine kompakte Option-A+-Kachel für eine ausstehende Einladung/Anfrage.
  Widget _buildPendingChip(
    BuildContext context, {
    required String label,
    required String subtitle,
    required bool isDark,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required VoidCallback onWithdraw,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: primaryText,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: secondaryText),
              ),
            ],
          ),
          const SizedBox(width: 8),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(
              Icons.close,
              size: 16,
              color: AppColors.statusError(isDark: isDark),
            ),
            tooltip: 'Zurückziehen',
            onPressed: onWithdraw,
          ),
        ],
      ),
    );
  }

  /// Zieht eine ausstehende Verbindungsanfrage (`coachLinks`) zurück.
  Future<void> _withdrawPendingLink(
    BuildContext context,
    V1CoachAthleteLink link,
  ) async {
    try {
      await ref.read(v1CoachConnectionServiceProvider).revokeLink(link.linkId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Anfrage zurückgezogen.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fehler beim Zurückziehen: $e')),
        );
      }
    }
  }

  /// Zieht eine offene E-Mail-Einladung (`coachInvites`) zurück.
  Future<void> _withdrawPendingEmailInvite(
    BuildContext context,
    String inviteId,
    String email,
  ) async {
    try {
      await ref
          .read(v1CoachConnectionServiceProvider)
          .revokePendingInvite(inviteId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Einladung an $email zurückgezogen.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fehler beim Zurückziehen: $e')),
        );
      }
    }
  }

  /// Bestätigt und trennt eine aktive Athleten-Verbindung (`revokeLink`).
  Future<void> _confirmDisconnectAthlete(
    BuildContext context,
    CoachDashboardAthlete athlete,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark
            ? AppColors.darkElevatedSurface
            : AppColors.lightCardSurface,
        title: Text(
          'Verbindung trennen?',
          style: TextStyle(color: AppColors.primaryText(isDark: isDark)),
        ),
        content: Text(
          'Möchtest du die Trainer-Verbindung zu ${athlete.name} wirklich beenden? Der Datenzugriff endet sofort.',
          style: TextStyle(color: AppColors.secondaryText(isDark: isDark)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Abbrechen'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.statusError(isDark: isDark),
              foregroundColor: AppColors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Trennen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      final linkId = '${athlete.athleteId}_${athlete.coachId}';
      await ref.read(v1CoachConnectionServiceProvider).revokeLink(linkId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Verbindung zu ${athlete.name} getrennt.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fehler beim Trennen: $e')),
        );
      }
    }
  }

  /// Zeigt den kombinierten Einladungs-Dialog: E-Mail-Einladung (`requestAthleteLinkByEmail`)
  /// sowie 7-Tage-Einladungscode (`createInvite`) im Option-A+ Design.
  void _showInviteDialog(BuildContext context) {
    final emailController = TextEditingController();
    bool isSendingEmail = false;
    String? emailFeedback;
    bool emailFeedbackIsError = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final accent = AppColors.primaryAccent(isDark: isDark);
          final onAccent = isDark ? AppColors.navy : AppColors.white;
          final borderColor = AppColors.cardBorderFor(isDark: isDark);

          return AlertDialog(
            backgroundColor: isDark
                ? AppColors.darkElevatedSurface
                : AppColors.lightCardSurface,
            title: Text(
              'Athleten einladen',
              style: TextStyle(color: AppColors.primaryText(isDark: isDark)),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Per E-Mail anfragen',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryText(isDark: isDark),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Sende eine Verbindungsanfrage direkt an die E-Mail-Adresse deines Athleten.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.secondaryText(isDark: isDark),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    enabled: !isSendingEmail,
                    decoration: InputDecoration(
                      labelText: 'E-Mail des Athleten',
                      hintText: 'athlet@beispiel.de',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: isSendingEmail
                          ? null
                          : () async {
                              final email = emailController.text.trim();
                              if (email.isEmpty || !email.contains('@')) {
                                setDialogState(() {
                                  emailFeedback =
                                      'Bitte gib eine gültige E-Mail-Adresse ein.';
                                  emailFeedbackIsError = true;
                                });
                                return;
                              }
                              setDialogState(() {
                                isSendingEmail = true;
                                emailFeedback = null;
                              });
                              try {
                                final result = await ref
                                    .read(v1CoachConnectionServiceProvider)
                                    .requestAthleteByEmail(email);
                                emailController.clear();
                                final msg =
                                    (result['message'] as String? ?? '').trim();
                                setDialogState(() {
                                  isSendingEmail = false;
                                  emailFeedback = msg.isNotEmpty
                                      ? msg
                                      : 'Anfrage erfolgreich gesendet.';
                                  emailFeedbackIsError = false;
                                });
                              } catch (e) {
                                setDialogState(() {
                                  isSendingEmail = false;
                                  emailFeedback = 'Fehler beim Senden: $e';
                                  emailFeedbackIsError = true;
                                });
                              }
                            },
                      icon: const Icon(Icons.mail_outline, size: 18),
                      label: isSendingEmail
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: onAccent,
                              ),
                            )
                          : const Text('Per E-Mail einladen'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: onAccent,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  if (emailFeedback != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      emailFeedback!,
                      style: TextStyle(
                        fontSize: 12,
                        color: emailFeedbackIsError
                            ? AppColors.statusError(isDark: isDark)
                            : AppColors.statusSuccess(isDark: isDark),
                      ),
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Divider(height: 1, color: borderColor),
                  ),
                  Text(
                    'Oder 7-Tage-Einladungscode',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryText(isDark: isDark),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Erzeuge einen 7 Tage gültigen Code, den dein Athlet im Coach-Tab eingibt.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.secondaryText(isDark: isDark),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_inviteCode != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.subtleSurface(isDark: isDark),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: borderColor),
                      ),
                      child: Center(
                        child: SelectableText(
                          _inviteCode!,
                          style: AppTypography.headline.copyWith(
                            fontWeight: FontWeight.bold,
                            letterSpacing: 4,
                            color: accent,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    OutlinedButton.icon(
                      onPressed: _isCreatingInvite
                          ? null
                          : () async {
                              setDialogState(() => _isCreatingInvite = true);
                              await _generateInvite();
                              setDialogState(() => _isCreatingInvite = false);
                            },
                      icon: const Icon(Icons.vpn_key_outlined, size: 18),
                      label: _isCreatingInvite
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Code generieren'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Schließen'),
              ),
            ],
          );
        },
      ),
    ).then((_) => emailController.dispose());
  }
}
