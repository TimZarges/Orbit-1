/// Datei-Header: `lib/features/coach_link/screens/athlete_coach_tab_screen.dart`
/// Zweck: Trainer-Verknüpfung aus Athleten-Sicht mit Einlösen von Einladungscodes,
/// Auflösung des echten Trainer-Namens, direktem Einstieg in den 1:1-Chat,
/// Live-Steuerung der granularen DSGVO-Datenfreigaben und sofortigem Widerruf
/// gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light = Logo-Navy `#001F47`, kein Volt;
/// Dark = Logo-Volt `#CDFB17`) und vollständiger DE/EN-Lokalisierung.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/coach_link/screens/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/widgets/responsive_content_frame.dart';
import '../../auth/providers/user_provider.dart';
import '../../profile/widgets/v1_athlete_coach_connection_card.dart';
import '../../settings/providers/settings_provider.dart';
import '../providers/coach_link_provider.dart';
import '../providers/v1_coach_connection_provider.dart';

/// Löst den echten Anzeigenamen des aktiv verknüpften Trainers aus `coachLinks`
/// bzw. `users/{coachId}` auf, damit niemals hartcodiert `'Trainer'` erscheint.
final _resolvedCoachNameProvider = StreamProvider.autoDispose
    .family<String?, ({String athleteId, String coachId})>((ref, args) {
  if (Firebase.apps.isEmpty || args.coachId.isEmpty || args.athleteId.isEmpty) {
    return Stream.value(null);
  }
  final firestore = FirebaseFirestore.instance;
  final linkId = '${args.athleteId}_${args.coachId}';

  return firestore
      .collection('coachLinks')
      .doc(linkId)
      .snapshots()
      .asyncMap((linkSnap) async {
    final linkMap = linkSnap.data();
    final denormName = (linkMap?['coachName'] as String? ?? '').trim();
    if (denormName.isNotEmpty) {
      return denormName;
    }

    try {
      final coachDoc =
          await firestore.collection('users').doc(args.coachId).get();
      if (coachDoc.exists) {
        final data = coachDoc.data() ?? const <String, dynamic>{};
        final profile = data['profile'] as Map<String, dynamic>? ??
            const <String, dynamic>{};
        final displayName = (profile['displayName'] as String? ?? '').trim();
        if (displayName.isNotEmpty) {
          return displayName;
        }
        final firstName = (profile['firstName'] as String? ?? '').trim();
        final lastName = (profile['lastName'] as String? ?? '').trim();
        final fullName =
            [firstName, lastName].where((s) => s.isNotEmpty).join(' ');
        if (fullName.isNotEmpty) {
          return fullName;
        }
        final email = (data['email'] as String? ?? '').trim();
        if (email.isNotEmpty) {
          return email;
        }
      }
    } catch (e) {
      debugPrint(
        'Trainername konnte nicht aus Profil geladen werden: ${e.runtimeType}',
      );
    }
    return null;
  });
});

/// Screen für die Trainer-Verknüpfung und Datenfreigaben aus Athleten-Sicht.
class AthleteCoachTabScreen extends ConsumerStatefulWidget {
  /// Erstellt den [AthleteCoachTabScreen].
  const AthleteCoachTabScreen({super.key});

  @override
  ConsumerState<AthleteCoachTabScreen> createState() =>
      _AthleteCoachTabScreenState();
}

/// Zustandsklasse für [AthleteCoachTabScreen].
class _AthleteCoachTabScreenState extends ConsumerState<AthleteCoachTabScreen> {
  bool _isActionInProgress = false;

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Im V1.0.0-Standardbetrieb ausschließlich die schlanke DSGVO-Coach-Verbindung zeigen
    final isV2Enabled = ref.watch(
      releaseConfigProvider.select((cfg) => cfg.isV2Enabled),
    );
    if (!isV2Enabled) {
      return Scaffold(
        body: SafeArea(
          child: ResponsiveContentFrame(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: V1AthleteCoachConnectionCard(lang: lang),
            ),
          ),
        ),
      );
    }

    final userDoc = ref.watch(userDocumentProvider).valueOrNull;
    final v1Links = Firebase.apps.isNotEmpty
        ? (ref.watch(v1AthleteCoachLinksStreamProvider).valueOrNull ?? const [])
        : const [];
    final pendingLinks = v1Links.where((l) => l.isPending).toList();
    final activeV1Links = v1Links.where((l) => l.isActive).toList();

    // Primär userDoc['coachId'], mit V1-Fallback auf einen aktiven coachLinks-Eintrag
    final rawCoachId = userDoc?['coachId'] as String?;
    final coachId = (rawCoachId != null && rawCoachId.isNotEmpty)
        ? rawCoachId
        : (activeV1Links.isNotEmpty ? activeV1Links.first.coachId : null);

    // Eingehende PENDING-Anfragen zuerst sichtbar machen, auch wenn noch kein aktiver Trainer gesetzt ist
    if (coachId == null || coachId.isEmpty) {
      if (pendingLinks.isNotEmpty) {
        return Scaffold(
          appBar: AppBar(title: Text(isEn ? 'Your Coach' : 'Dein Coach')),
          body: SafeArea(
            child: ResponsiveContentFrame(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    V1AthleteCoachConnectionCard(lang: lang),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _isActionInProgress
                          ? null
                          : () => _showEnterCodeDialog(context, isEn: isEn),
                      icon: const Icon(Icons.vpn_key_outlined),
                      label: Text(
                        isEn
                            ? 'Enter invite code instead'
                            : 'Alternativ Einladungscode eingeben',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return _buildEmptyState(context, isDark: isDark, isEn: isEn);
    }

    final athleteId = Firebase.apps.isNotEmpty
        ? (FirebaseAuth.instance.currentUser?.uid ?? '')
        : '';
    final linkId = '${athleteId}_$coachId';
    final linkAsync = ref.watch(coachLinkStreamProvider(linkId));
    final accent = AppColors.primaryAccent(isDark: isDark);
    final errorColor = AppColors.statusError(isDark: isDark);

    // Echten Trainer-Namen aus Stream oder V1-Link-Enrichment auflösen
    String? resolvedName = ref
        .watch(
          _resolvedCoachNameProvider(
            (athleteId: athleteId, coachId: coachId),
          ),
        )
        .valueOrNull;
    if ((resolvedName == null || resolvedName.isEmpty) &&
        Firebase.apps.isNotEmpty) {
      final v1Links = ref.watch(v1AthleteCoachLinksStreamProvider).valueOrNull;
      if (v1Links != null) {
        for (final link in v1Links) {
          if (link.coachId == coachId && link.coachName.trim().isNotEmpty) {
            resolvedName = link.coachName.trim();
            break;
          }
        }
      }
    }
    final effectiveCoachName =
        (resolvedName != null && resolvedName.trim().isNotEmpty)
            ? resolvedName.trim()
            : (isEn ? 'Coach' : 'Trainer');

    return linkAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(isEn ? 'Your Coach' : 'Dein Coach')),
        body: Center(child: CircularProgressIndicator(color: accent)),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: Text(isEn ? 'Your Coach' : 'Dein Coach')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Text(
              isEn
                  ? 'Failed to load coach connection: $err'
                  : 'Fehler beim Laden der Verknüpfung: $err',
              style: TextStyle(color: errorColor),
            ),
          ),
        ),
      ),
      data: (linkData) => _buildCoachDetails(
        context,
        athleteId: athleteId,
        coachId: coachId,
        coachName: effectiveCoachName,
        linkId: linkId,
        linkData: linkData,
        isDark: isDark,
        isEn: isEn,
      ),
    );
  }

  /// Rendert den Leerzustand ohne aktiven Trainer inkl. Einladungscode-Button.
  Widget _buildEmptyState(
    BuildContext context, {
    required bool isDark,
    required bool isEn,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    return Scaffold(
      appBar: AppBar(title: Text(isEn ? 'Your Coach' : 'Dein Coach')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.group_add,
                size: 64,
                color: secondaryText,
              ),
              const SizedBox(height: 16),
              Text(
                isEn ? 'No coach connected yet' : 'Noch kein Trainer verknüpft',
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                isEn
                    ? 'Enter your coach invite code here or ask your coach for an invitation link.'
                    : 'Gib hier den Einladungscode deines Trainers ein oder lasse dir einen Einladungslink senden.',
                textAlign: TextAlign.center,
                style: TextStyle(color: secondaryText),
              ),
              const SizedBox(height: 32),
              ElevatedButton.icon(
                onPressed: _isActionInProgress
                    ? null
                    : () => _showEnterCodeDialog(context, isEn: isEn),
                icon: const Icon(Icons.vpn_key_outlined),
                label: Text(
                  isEn ? 'Enter invite code' : 'Einladungscode eingeben',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Öffnet den Dialog zur Eingabe eines 6-stelligen Trainer-Einladungscodes.
  Future<void> _showEnterCodeDialog(
    BuildContext context, {
    required bool isEn,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EnterInviteCodeDialog(
        isEn: isEn,
        onRedeem: (code) async {
          setState(() => _isActionInProgress = true);
          try {
            await ref.read(coachLinkServiceProvider).redeemInvite(code);
            ref.invalidate(userDocumentProvider);
            if (!context.mounted) return;
            final isDark = Theme.of(context).brightness == Brightness.dark;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isEn
                      ? 'Successfully connected with your coach!'
                      : 'Erfolgreich mit deinem Trainer verknüpft!',
                ),
                backgroundColor: AppColors.statusSuccess(isDark: isDark),
              ),
            );
          } finally {
            if (mounted) {
              setState(() => _isActionInProgress = false);
            }
          }
        },
      ),
    );
  }

  /// Öffnet den Bestätigungsdialog zum sofortigen Trennen der Trainer-Verknüpfung.
  void _showRevokeDialog(
    BuildContext context,
    String linkId, {
    required bool isDark,
    required bool isEn,
  }) {
    final errorColor = AppColors.statusError(isDark: isDark);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isEn ? 'End coach connection?' : 'Trainer-Verknüpfung beenden?',
        ),
        content: Text(
          isEn
              ? 'Your coach will immediately lose access to your activities, calendar, and shared health data. Past chat messages remain archived in read-only mode.'
              : 'Der Trainer verliert sofort den Zugriff auf deine Aktivitäten, deinen Kalender und freigegebene Gesundheitsdaten. Der bisherige Chatverlauf bleibt archiviert, es können aber keine neuen Nachrichten mehr gesendet werden.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isEn ? 'Cancel' : 'Abbrechen'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              setState(() => _isActionInProgress = true);

              try {
                await ref.read(coachLinkServiceProvider).revokeLink(linkId);
                ref.invalidate(userDocumentProvider);

                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isEn
                            ? 'Connection ended. Coach access revoked immediately.'
                            : 'Verknüpfung wurde erfolgreich beendet. Trainerzugriff entzogen.',
                      ),
                      backgroundColor: errorColor,
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isEn
                            ? 'Failed to disconnect: $e'
                            : 'Fehler beim Trennen: $e',
                      ),
                      backgroundColor: errorColor,
                    ),
                  );
                }
              } finally {
                if (mounted) {
                  setState(() => _isActionInProgress = false);
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: errorColor,
              foregroundColor: AppColors.white,
            ),
            child: Text(isEn ? 'Disconnect' : 'Verknüpfung lösen'),
          ),
        ],
      ),
    );
  }

  /// Aktualisiert die granularen DSGVO-Datenfreigaben und zeigt eine lokalisierte Rückmeldung.
  Future<void> _updatePermission(
    BuildContext context, {
    required String coachId,
    required bool shareActivities,
    required bool shareCalendar,
    required bool shareHealth,
    required bool shareBodyWeightAndNotes,
    required String labelDe,
    required String labelEn,
    required bool enabled,
    required bool isDark,
    required bool isEn,
  }) async {
    try {
      await ref.read(coachLinkServiceProvider).updatePermissions(
            coachId: coachId,
            shareActivities: shareActivities,
            shareCalendar: shareCalendar,
            shareHealth: shareHealth,
            shareBodyWeightAndNotes: shareBodyWeightAndNotes,
          );
      if (context.mounted) {
        final stateText = isEn
            ? (enabled ? 'Enabled' : 'Disabled')
            : (enabled ? 'Aktiviert' : 'Deaktiviert');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${isEn ? labelEn : labelDe}: $stateText',
            ),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Failed to update: $e' : 'Fehler beim Aktualisieren: $e',
            ),
            backgroundColor: AppColors.statusError(isDark: isDark),
          ),
        );
      }
    }
  }

  /// Rendert die Detailansicht des aktiv verknüpften Trainers samt 1:1-Chat-Button und Freigaben.
  Widget _buildCoachDetails(
    BuildContext context, {
    required String athleteId,
    required String coachId,
    required String coachName,
    required String linkId,
    required CoachLinkData? linkData,
    required bool isDark,
    required bool isEn,
  }) {
    final shareActivities = linkData?.shareActivities ?? true;
    final shareCalendar = linkData?.shareCalendar ?? true;
    final shareHealth = linkData?.shareHealth ?? false;
    final shareBodyWeightAndNotes = linkData?.shareBodyWeightAndNotes ?? false;

    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final errorColor = AppColors.statusError(isDark: isDark);
    final rawStatus = (linkData?.status ?? 'ACTIVE').toUpperCase();
    final localizedStatus = rawStatus == 'ACTIVE'
        ? (isEn ? 'Active' : 'Aktiv')
        : (rawStatus == 'REVOKED' ? (isEn ? 'Ended' : 'Beendet') : rawStatus);

    return Scaffold(
      appBar: AppBar(title: Text(isEn ? 'Your Coach' : 'Dein Coach')),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: accent.withValues(alpha: 0.14),
                child: Text(
                  coachName.isNotEmpty ? coachName[0].toUpperCase() : 'C',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ),
              title: Text(
                coachName,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                isEn
                    ? 'Your connected coach · Status: $localizedStatus'
                    : 'Dein aktueller Trainer · Status: $localizedStatus',
              ),
              trailing: IconButton(
                icon: Icon(Icons.link_off, color: errorColor),
                tooltip: isEn ? 'Disconnect coach' : 'Verknüpfung lösen',
                onPressed: _isActionInProgress
                    ? null
                    : () => _showRevokeDialog(
                          context,
                          linkId,
                          isDark: isDark,
                          isEn: isEn,
                        ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            key: const Key('athlete_open_coach_chat_button'),
            onPressed: () {
              final chatId = '${athleteId}_$coachId';
              context.push(
                '/chat/$chatId?athleteId=$athleteId&name=${Uri.encodeComponent(coachName)}',
              );
            },
            icon: const Icon(Icons.chat_bubble_outline),
            label: Text(
              isEn ? 'Open chat with $coachName' : 'Chat mit $coachName öffnen',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            isEn
                ? 'Data sharing with your coach'
                : 'Datenfreigaben für deinen Trainer',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            isEn
                ? 'Choose which data your coach is allowed to view. Changes take effect immediately.'
                : 'Lege fest, welche Daten dein Trainer einsehen darf. Jede Änderung aktualisiert die Berechtigung sofort in Echtzeit.',
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            activeThumbColor: accent,
            title: Text(
              isEn
                  ? 'Training activities & performance data'
                  : 'Trainingsaktivitäten & Leistungsdaten',
            ),
            subtitle: Text(
              isEn
                  ? 'Completed sessions, power, pace, and heart rate data'
                  : 'Absolvierte Einheiten, Watt-, Pace- und Pulsdaten',
            ),
            value: shareActivities,
            onChanged: _isActionInProgress
                ? null
                : (val) => _updatePermission(
                      context,
                      coachId: coachId,
                      shareActivities: val,
                      shareCalendar: shareCalendar,
                      shareHealth: shareHealth,
                      shareBodyWeightAndNotes: shareBodyWeightAndNotes,
                      labelDe: 'Freigabe Aktivitäten',
                      labelEn: 'Activity sharing',
                      enabled: val,
                      isDark: isDark,
                      isEn: isEn,
                    ),
          ),
          SwitchListTile(
            activeThumbColor: accent,
            title: Text(
              isEn
                  ? 'Calendar & training schedule'
                  : 'Kalender & Trainingsplanung',
            ),
            subtitle: Text(
              isEn
                  ? 'Planned workouts and availability'
                  : 'Geplante Workouts und Verfügbarkeit',
            ),
            value: shareCalendar,
            onChanged: _isActionInProgress
                ? null
                : (val) => _updatePermission(
                      context,
                      coachId: coachId,
                      shareActivities: shareActivities,
                      shareCalendar: val,
                      shareHealth: shareHealth,
                      shareBodyWeightAndNotes: shareBodyWeightAndNotes,
                      labelDe: 'Freigabe Kalender',
                      labelEn: 'Calendar sharing',
                      enabled: val,
                      isDark: isDark,
                      isEn: isEn,
                    ),
          ),
          SwitchListTile(
            activeThumbColor: accent,
            title: Text(
              isEn
                  ? 'Health, sleep & recovery data'
                  : 'Gesundheits-, Schlaf- & Erholungsdaten',
            ),
            subtitle: Text(
              isEn
                  ? 'Sleep, HRV, resting heart rate (strict purpose limitation)'
                  : 'Schlaf, HRV, Ruhepuls (strikte Zweckbindung)',
            ),
            value: shareHealth,
            onChanged: _isActionInProgress
                ? null
                : (val) => _updatePermission(
                      context,
                      coachId: coachId,
                      shareActivities: shareActivities,
                      shareCalendar: shareCalendar,
                      shareHealth: val,
                      shareBodyWeightAndNotes: shareBodyWeightAndNotes,
                      labelDe: 'Freigabe Gesundheitsdaten',
                      labelEn: 'Health data sharing',
                      enabled: val,
                      isDark: isDark,
                      isEn: isEn,
                    ),
          ),
          SwitchListTile(
            activeThumbColor: accent,
            title: Text(
              isEn
                  ? 'Body weight & personal notes'
                  : 'Körpergewicht & persönliche Notizen',
            ),
            subtitle: Text(
              isEn
                  ? 'Weight trend, body composition, and personal notes'
                  : 'Gewichtsverlauf, Körperfettanteil und persönliche Notizen',
            ),
            value: shareBodyWeightAndNotes,
            onChanged: _isActionInProgress
                ? null
                : (val) => _updatePermission(
                      context,
                      coachId: coachId,
                      shareActivities: shareActivities,
                      shareCalendar: shareCalendar,
                      shareHealth: shareHealth,
                      shareBodyWeightAndNotes: val,
                      labelDe: 'Freigabe Körpergewicht/Notizen',
                      labelEn: 'Body weight & notes sharing',
                      enabled: val,
                      isDark: isDark,
                      isEn: isEn,
                    ),
          ),
        ],
      ),
    );
  }
}

/// Eigenständiger Dialog zum Einlösen eines Trainer-Einladungscodes mit sauberem `dispose()`.
class _EnterInviteCodeDialog extends StatefulWidget {
  /// Gibt an, ob die Oberfläche auf Englisch dargestellt wird.
  final bool isEn;

  /// Asynchroner Callback zum Einlösen des eingegebenen Codes.
  final Future<void> Function(String code) onRedeem;

  /// Erstellt den [_EnterInviteCodeDialog].
  const _EnterInviteCodeDialog({
    required this.isEn,
    required this.onRedeem,
  });

  @override
  State<_EnterInviteCodeDialog> createState() => _EnterInviteCodeDialogState();
}

/// Zustandsklasse für [_EnterInviteCodeDialog] inkl. Freigabe des `TextEditingController`.
class _EnterInviteCodeDialogState extends State<_EnterInviteCodeDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _isSubmitting = false;
  bool _gdprConsentAccepted = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Übermittelt den bereinigten 6-stelligen Einladungscode nach expliziter DSGVO-Einwilligung.
  Future<void> _submit() async {
    final code = _controller.text.trim().toUpperCase();
    if (code.isEmpty || _isSubmitting || !_gdprConsentAccepted) return;

    setState(() => _isSubmitting = true);
    try {
      await widget.onRedeem(code);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isEn
                ? 'Failed to redeem invite code: $e'
                : 'Fehler beim Einlösen des Codes: $e',
          ),
          backgroundColor: AppColors.statusError(isDark: isDark),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: Text(
          widget.isEn ? 'Coach Invite Code' : 'Trainer-Einladungscode',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.isEn
                  ? 'Enter the 6-character invite code provided by your coach.'
                  : 'Gib den Einladungscode ein, den du von deinem Trainer erhalten hast.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              decoration: InputDecoration(
                labelText: widget.isEn
                    ? '6-character invite code (e.g. 4A8F2C)'
                    : '6-stelliger Einladungscode (z. B. 4A8F2C)',
                border: const OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.characters,
              autofocus: true,
              enabled: !_isSubmitting,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            // Explizite DSGVO-Einwilligung vor dem Verknüpfen mit dem Trainer
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _gdprConsentAccepted,
              onChanged: _isSubmitting
                  ? null
                  : (val) =>
                      setState(() => _gdprConsentAccepted = val ?? false),
              title: Text(
                widget.isEn
                    ? 'I agree to share my training data with this coach. I can revoke access at any time.'
                    : 'Ich stimme zu, meine Trainingsdaten mit diesem Trainer zu teilen. Ich kann die Freigabe jederzeit widerrufen.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.secondaryText(isDark: isDark),
                ),
              ),
            ),
            if (_isSubmitting) ...[
              const SizedBox(height: 16),
              Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
            child: Text(widget.isEn ? 'Cancel' : 'Abbrechen'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed:
                (_isSubmitting || !_gdprConsentAccepted) ? null : _submit,
            child: Text(widget.isEn ? 'Connect' : 'Verknüpfen'),
          ),
        ],
      ),
    );
  }
}
