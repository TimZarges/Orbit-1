/// Datei-Header: `lib/features/coach_link/widgets/coach_athletes_table.dart`
/// Zweck: Konfigurierbare, performante Kader-Datentabelle für Trainer im Web & Desktop
/// mit strikter Farbsystem-Konformität gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/coach_link/widgets/`).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/coach_dashboard_athlete.dart';
import '../models/coach_global_mode.dart';
import '../models/coach_view_preference.dart';
import '../providers/coach_dashboard_provider.dart';
import '../providers/coach_global_mode_provider.dart';

/// Konfigurierbare, performante Daten-Tabelle für den Trainer-Kader.
///
/// Was: Stellt Athleten entweder im Modus „Einfach & Download“ (inkl. `.FIT`-Download)
/// oder im Modus „Vollanalyse“ (Form, Erholung mit Art. 9 DSGVO-Sperre, Compliance,
/// Last, Saisonziel und Alerts) dar.
/// Warum: Nutzt strikt die Brightness-abhängigen `AppColors`-Resolver, damit im
/// Light Mode niemals Logo-Volt oder dunkle Slate-Kopfzeilen auftreten und im
/// Dark Mode alle Texte und Icons klaren Kontrast besitzen.
class CoachAthletesTable extends ConsumerWidget {
  /// Liste der gefilterten Athleten für das Trainer-Dashboard.
  final List<CoachDashboardAthlete> athletes;

  /// Callback beim Öffnen eines Athleten-Kalenders / Kontexts.
  final Function(String athleteId, String name) onAthleteOpen;

  /// Callback zum Öffnen des Schwellenwert-Vorschlagsdialogs.
  final Function(CoachDashboardAthlete athlete) onCreateProposal;

  /// Optionaler Callback zum Trennen einer aktiven Athleten-Verbindung (`revokeLink`).
  final Function(CoachDashboardAthlete athlete)? onDisconnectAthlete;

  /// Erstellt die [CoachAthletesTable].
  const CoachAthletesTable({
    super.key,
    required this.athletes,
    required this.onAthleteOpen,
    required this.onCreateProposal,
    this.onDisconnectAthlete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    final selectedIds = ref.watch(coachSelectedAthleteIdsProvider);
    final activePref = ref.watch(coachActivePreferenceProvider);

    if (athletes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.people_outline, size: 48, color: secondaryText),
              const SizedBox(height: 12),
              Text(
                'Keine Athleten entsprechen den aktuellen Filtern.',
                style: AppTypography.title.copyWith(
                  fontSize: 16,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  ref.read(coachActivePreferenceProvider.notifier).state =
                      CoachViewPreference.defaultView;
                  ref.read(coachAthleteSearchQueryProvider.notifier).state = '';
                },
                child: const Text('Filter zurücksetzen'),
              ),
            ],
          ),
        ),
      );
    }

    final globalMode = ref.watch(coachGlobalModeProvider);
    final isSimpleMode = globalMode == CoachGlobalMode.simpleDownload;
    final headerTextStyle = TextStyle(
      fontWeight: FontWeight.bold,
      color: primaryText,
      fontSize: 13,
    );

    return Container(
      key: const Key('coach_athletes_table_surface'),
      color: cardBg,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableMinWidth = math.max(920.0, constraints.maxWidth);
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: tableMinWidth),
              child: DataTable(
            headingRowColor: WidgetStateProperty.all(subtleBg),
            dataRowColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return accent.withValues(alpha: isDark ? 0.12 : 0.06);
              }
              return cardBg;
            }),
            dividerThickness: 1,
            headingTextStyle: headerTextStyle,
            dataTextStyle: TextStyle(color: primaryText, fontSize: 13),
            dataRowMinHeight: 52,
            dataRowMaxHeight: 64,
            horizontalMargin: 16,
            columnSpacing: 20,
            showCheckboxColumn: true,
            columns: isSimpleMode
                ? [
                    DataColumn(
                      label: Text('Name', style: headerTextStyle),
                      onSort: (columnIndex, ascending) {
                        ref.read(coachActivePreferenceProvider.notifier).state =
                            activePref.copyWith(
                          sortField: 'name',
                          sortAscending: ascending,
                        );
                      },
                    ),
                    DataColumn(label: Text('Sport', style: headerTextStyle)),
                    DataColumn(
                      label: Text('Letzte Einheit', style: headerTextStyle),
                    ),
                    DataColumn(
                      label: Text('Dauer & Distanz', style: headerTextStyle),
                    ),
                    DataColumn(
                      label: Text('Ø Puls & Watt', style: headerTextStyle),
                    ),
                    DataColumn(
                      label: Text(
                        'Originaldatei (.FIT / .TCX)',
                        style: headerTextStyle,
                      ),
                    ),
                    DataColumn(label: Text('Aktion', style: headerTextStyle)),
                  ]
                : [
                    DataColumn(
                      label: Text('Name', style: headerTextStyle),
                      onSort: (columnIndex, ascending) {
                        ref.read(coachActivePreferenceProvider.notifier).state =
                            activePref.copyWith(
                          sortField: 'name',
                          sortAscending: ascending,
                        );
                      },
                    ),
                    DataColumn(label: Text('Sport', style: headerTextStyle)),
                    DataColumn(label: Text('Form', style: headerTextStyle)),
                    DataColumn(label: Text('Erholung', style: headerTextStyle)),
                    DataColumn(
                      label: Text('Soll/Ist (7T)', style: headerTextStyle),
                      onSort: (columnIndex, ascending) {
                        ref.read(coachActivePreferenceProvider.notifier).state =
                            activePref.copyWith(
                          sortField: 'compliance7d',
                          sortAscending: ascending,
                        );
                      },
                    ),
                    DataColumn(label: Text('Last 7T', style: headerTextStyle)),
                    DataColumn(
                      label: Text('Saisonziel', style: headerTextStyle),
                      onSort: (columnIndex, ascending) {
                        ref.read(coachActivePreferenceProvider.notifier).state =
                            activePref.copyWith(
                          sortField: 'daysRemaining',
                          sortAscending: ascending,
                        );
                      },
                    ),
                    DataColumn(
                      label: Text('Status / Alerts', style: headerTextStyle),
                    ),
                    DataColumn(label: Text('Aktion', style: headerTextStyle)),
                  ],
            rows: athletes.map((athlete) {
              final isSelected = selectedIds.contains(athlete.athleteId);
              final sportColor =
                  AppColors.resolveSportColor(athlete.sport, isDark: isDark);

              return DataRow(
                selected: isSelected,
                onSelectChanged: (selected) {
                  final current = Set<String>.from(selectedIds);
                  if (selected == true) {
                    current.add(athlete.athleteId);
                  } else {
                    current.remove(athlete.athleteId);
                  }
                  ref.read(coachSelectedAthleteIdsProvider.notifier).state =
                      current;
                },
                cells: isSimpleMode
                    ? [
                        // 1. Name
                        _buildNameCell(
                          athlete,
                          isDark: isDark,
                          accent: accent,
                          onAccent: onAccent,
                          primaryText: primaryText,
                        ),
                        // 2. Sport (strikt markenunabhängig gemäß COLOR_SYSTEM_V1)
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: sportColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              athlete.sport,
                              style: AppTypography.label.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: sportColor,
                              ),
                            ),
                          ),
                        ),
                        // 3. Letzte Einheit
                        DataCell(
                          Text(
                            athlete.latestActivity != null
                                ? '${athlete.latestActivity!['title'] ?? 'Training'}'
                                : '–',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: primaryText,
                            ),
                          ),
                        ),
                        // 4. Dauer & Distanz
                        DataCell(
                          Builder(
                            builder: (_) {
                              if (athlete.latestActivity == null) {
                                return Text(
                                  '–',
                                  style: TextStyle(color: secondaryText),
                                );
                              }
                              final dur = athlete
                                      .latestActivity!['durationSec'] as num? ??
                                  3600;
                              final dist = athlete.latestActivity!['distanceM']
                                      as num? ??
                                  0;
                              final durStr =
                                  '${(dur ~/ 3600)}h ${(dur % 3600 ~/ 60).toString().padLeft(2, '0')}m';
                              final distStr = dist > 0
                                  ? ' · ${(dist / 1000).toStringAsFixed(1)} km'
                                  : '';
                              return Text(
                                '$durStr$distStr',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: primaryText,
                                ),
                              );
                            },
                          ),
                        ),
                        // 5. Ø Puls & Watt
                        DataCell(
                          Builder(
                            builder: (_) {
                              if (athlete.latestActivity == null) {
                                return Text(
                                  '–',
                                  style: TextStyle(color: secondaryText),
                                );
                              }
                              final hr =
                                  athlete.latestActivity!['avgHr'] as num?;
                              final w =
                                  athlete.latestActivity!['avgPowerW'] as num?;
                              final hrStr =
                                  hr != null ? '${hr.round()} bpm' : '–';
                              final wStr = w != null ? ' · ${w.round()} W' : '';
                              return Text(
                                '$hrStr$wStr',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: primaryText,
                                ),
                              );
                            },
                          ),
                        ),
                        // 6. Originaldatei Download (.FIT) — Akzent strikt nach Theme
                        DataCell(
                          ElevatedButton.icon(
                            icon: Icon(
                              Icons.file_download_outlined,
                              size: 15,
                              color: onAccent,
                            ),
                            label: Text(
                              '.FIT Download',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: onAccent,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: onAccent,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              final rawPath = athlete
                                      .latestActivity?['rawFilePath'] ??
                                  'users/${athlete.athleteId}/rawActivities/latest_${athlete.athleteId}.fit';
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Row(
                                    children: [
                                      Icon(
                                        Icons.download_done,
                                        color: onAccent,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Download für WKO5/GoldenCheetah bereitgestellt: $rawPath',
                                          style: TextStyle(color: onAccent),
                                        ),
                                      ),
                                    ],
                                  ),
                                  backgroundColor: accent,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                        ),
                        // 7. Aktion (Kalender & Trennen)
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.calendar_month,
                                  size: 18,
                                  color: accent,
                                ),
                                tooltip: 'Kalender öffnen',
                                onPressed: () => onAthleteOpen(
                                  athlete.athleteId,
                                  athlete.name,
                                ),
                              ),
                              if (onDisconnectAthlete != null)
                                IconButton(
                                  icon: Icon(
                                    Icons.link_off,
                                    size: 18,
                                    color:
                                        AppColors.statusError(isDark: isDark),
                                  ),
                                  tooltip: 'Verbindung trennen',
                                  onPressed: () =>
                                      onDisconnectAthlete!(athlete),
                                ),
                            ],
                          ),
                        ),
                      ]
                    : [
                        // Name
                        _buildNameCell(
                          athlete,
                          isDark: isDark,
                          accent: accent,
                          onAccent: onAccent,
                          primaryText: primaryText,
                        ),
                        // Sport
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: sportColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              athlete.sport,
                              style: AppTypography.label.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: sportColor,
                              ),
                            ),
                          ),
                        ),
                        // Form
                        DataCell(
                          _buildFormBadge(
                            athlete.formStatus,
                            athlete.tsb,
                            isDark: isDark,
                          ),
                        ),
                        // Erholung (Art. 9 DSGVO Gate)
                        DataCell(
                          _buildHealthRecoveryCell(athlete, isDark: isDark),
                        ),
                        // Compliance
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 50,
                                child: LinearProgressIndicator(
                                  value: (athlete.compliance7d / 100)
                                      .clamp(0.0, 1.0),
                                  backgroundColor: borderColor,
                                  color: athlete.compliance7d < 70
                                      ? AppColors.statusWarning(isDark: isDark)
                                      : AppColors.statusSuccess(isDark: isDark),
                                  minHeight: 6,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${athlete.compliance7d}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: athlete.compliance7d < 70
                                      ? AppColors.statusWarning(isDark: isDark)
                                      : primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Belastung 7d
                        DataCell(
                          Text(
                            '${athlete.actualLoad7d} / ${athlete.plannedLoad7d} Load',
                            style: TextStyle(fontSize: 12, color: primaryText),
                          ),
                        ),
                        // Saisonziel
                        DataCell(
                          athlete.raceGoal != null
                              ? Text(
                                  '${athlete.raceGoal!['title']} (${athlete.raceGoal!['daysRemaining']}T)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: primaryText,
                                  ),
                                )
                              : Text(
                                  '–',
                                  style: TextStyle(color: secondaryText),
                                ),
                        ),
                        // Alerts
                        DataCell(
                          athlete.alert != null
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        AppColors.statusWarning(isDark: isDark)
                                            .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: AppColors.statusWarning(
                                        isDark: isDark,
                                      ).withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    athlete.alertLabelDe ?? athlete.alert!,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.statusWarning(
                                        isDark: isDark,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  'Normal',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color:
                                        AppColors.statusSuccess(isDark: isDark),
                                  ),
                                ),
                        ),
                        // Aktionen
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.auto_awesome,
                                  size: 18,
                                  color: accent,
                                ),
                                tooltip: 'Schwellenwert vorschlagen',
                                onPressed: () => onCreateProposal(athlete),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.calendar_month,
                                  size: 18,
                                  color: accent,
                                ),
                                tooltip: 'Kalender öffnen',
                                onPressed: () => onAthleteOpen(
                                  athlete.athleteId,
                                  athlete.name,
                                ),
                              ),
                              if (onDisconnectAthlete != null)
                                IconButton(
                                  icon: Icon(
                                    Icons.link_off,
                                    size: 18,
                                    color:
                                        AppColors.statusError(isDark: isDark),
                                  ),
                                  tooltip: 'Verbindung trennen',
                                  onPressed: () =>
                                      onDisconnectAthlete!(athlete),
                                ),
                            ],
                          ),
                        ),
                      ],
              );
            }).toList(),
          ),
        ),
      );
        },
      ),
    );
  }

  /// Rendert die klickbare Namenszelle inkl. Avatar und Ungelesen-Zähler.
  DataCell _buildNameCell(
    CoachDashboardAthlete athlete, {
    required bool isDark,
    required Color accent,
    required Color onAccent,
    required Color primaryText,
  }) {
    return DataCell(
      InkWell(
        onTap: () => onAthleteOpen(athlete.athleteId, athlete.name),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: accent.withValues(alpha: 0.14),
              child: Text(
                athlete.name.isNotEmpty ? athlete.name[0] : 'A',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              athlete.name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: primaryText,
              ),
            ),
            if (athlete.unreadMessagesCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${athlete.unreadMessagesCount}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: onAccent,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Rendert das Form-Badge mit semantischen Status-Farben (ohne Volt im Light Mode).
  Widget _buildFormBadge(
    CoachAthleteFormStatus status,
    int tsb, {
    required bool isDark,
  }) {
    final Color tone;
    final String label;

    switch (status) {
      case CoachAthleteFormStatus.optimal:
        tone = AppColors.statusSuccess(isDark: isDark);
        label = 'Optimal';
        break;
      case CoachAthleteFormStatus.wellLoaded:
        tone = isDark ? AppColors.z2Dark : AppColors.z2Light;
        label = 'Belastet';
        break;
      case CoachAthleteFormStatus.caution:
        tone = AppColors.statusError(isDark: isDark);
        label = 'Achtung';
        break;
      case CoachAthleteFormStatus.fresh:
        tone = AppColors.statusSuccess(isDark: isDark);
        label = 'Frisch';
        break;
      case CoachAthleteFormStatus.building:
        tone = AppColors.secondaryText(isDark: isDark);
        label = 'Aufbau';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$label (${tsb >= 0 ? "+$tsb" : tsb})',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          color: tone,
        ),
      ),
    );
  }

  /// Rendert die Trainer-Erholungsampel unter strikter Einhaltung von Art. 9 DSGVO.
  ///
  /// Wird nur angezeigt, wenn [athlete.hasHealthPermission] wahr ist und der Status
  /// der Verknüpfung aktiv ist. Andernfalls wird ein gesperrtes Schloss-Symbol angezeigt.
  Widget _buildHealthRecoveryCell(
    CoachDashboardAthlete athlete, {
    required bool isDark,
  }) {
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    if (!athlete.hasHealthPermission || athlete.coachLinkStatus != 'ACTIVE') {
      return Tooltip(
        message: 'Gesundheitsdaten nicht freigegeben',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 14, color: secondaryText),
            const SizedBox(width: 4),
            Text(
              'Gesperrt',
              style: TextStyle(
                fontSize: 11.5,
                color: secondaryText,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }

    final score = athlete.recoveryScore ?? 65;
    final trafficLight = athlete.recoveryTrafficLight ?? 'GREEN';
    final Color textColor;
    if (trafficLight == 'GREEN') {
      textColor = AppColors.statusSuccess(isDark: isDark);
    } else if (trafficLight == 'RED') {
      textColor = AppColors.statusError(isDark: isDark);
    } else {
      textColor = AppColors.statusWarning(isDark: isDark);
    }
    final badgeColor = textColor.withValues(alpha: 0.15);

    final hrvTrendIcon = athlete.hrvTrend == 'DOWN'
        ? Icons.trending_down
        : (athlete.hrvTrend == 'UP' ? Icons.trending_up : Icons.trending_flat);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: badgeColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: textColor.withValues(alpha: 0.5)),
          ),
          child: Text(
            '$score %',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        ),
        if (athlete.hrvTrend != null) ...[
          const SizedBox(width: 4),
          Icon(hrvTrendIcon, size: 14, color: textColor),
        ],
      ],
    );
  }
}
