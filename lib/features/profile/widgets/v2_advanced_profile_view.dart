/// Datei-Header: `lib/features/profile/widgets/v2_advanced_profile_view.dart`
/// Zweck: V2.0.0 „Profil Fortgeschritten“ (Phase 2.1) für Athleten (editierbar)
/// und Coaches (schreibgeschützte bzw. pflegbare Ansicht) mit Ruhepuls, Maximalpuls
/// (Profilwert vs. 10-Sekunden-Messreihe), Schwellenwerten inkl. Messdatum
/// (LTHR, Lauf-/Schwimm-Schwellentempo, FTP) sowie Persönlichen Bestleistungen
/// (400m bis Marathon inkl. Datum & Quelle Gerät vs. ORBIT berechnet).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/profile/widgets/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light: Navy `#001F47`, kein Volt
/// auf Hell; Dark: Volt `#CDFB17`), DE/EN-lokalisiert, granulare Riverpod-Selektoren.
library;

import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/app_config.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/metrics/term_resolver.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../../../core/widgets/term_info_icon.dart';
import '../../activities/screens/v2_bulk_import_and_garmin_history_screen.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../../beta_feedback/widgets/beta_bug_reporter_sheet.dart';
import '../../coach_link/models/coach_global_mode.dart';
import 'v1_athlete_coach_connection_card.dart';
import '../../diagnostics/screens/v2_zones_diagnostics_screen.dart';
import '../../integrations/models/garmin_status.dart';
import '../../integrations/providers/garmin_provider.dart';
import '../../legal/widgets/legal_documents_sheet.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/advanced_profile_data.dart';
import '../models/athlete_training_context.dart';
import '../services/profile_avatar_service.dart';
import 'user_avatar_circle.dart';
import 'v2_training_context_card.dart';

/// V2.0.0-Ansicht „Profil Fortgeschritten“ für Athleten und Coaches.
///
/// Was:
/// - Zeigt und bearbeitet optionale sportwissenschaftliche Basiswerte:
///   Ruhepuls, Maximalpuls (mit Quelle: Profilwert vs. 10-Sek.-Messreihe),
///   Schwellenwerte (LTHR, Lauf-/Schwimm-Schwellentempo, Rad-FTP) jeweils mit
///   Messdatum sowie Persönliche Bestleistungen (`400m` bis `Marathon`) inkl.
///   Datum und Herkunft (`Gerät` vs. `ORBIT berechnet`).
/// - Unterstützt sowohl den eigenen Athleten-Editiermodus (`readOnly: false`)
///   als auch die Coach-Ansicht für verbundene Athleten (`readOnly: true`).
/// Warum: Trennt V2.0.0-Funktionen sauber hinter `ReleaseConfig.isV2Enabled`,
/// sodass V1.0.3 (`V1SimpleProfileView`) vollständig unberührt bleibt.
class V2AdvancedProfileView extends ConsumerStatefulWidget {
  /// Optionale Ziel-Athleten-ID (z. B. wenn ein Coach das Profil einsieht).
  final String? targetAthleteId;

  /// Optionaler Anzeigename des betrachteten Athleten für die AppBar im Coach-Modus.
  final String? targetAthleteName;

  /// Steuert, ob die Ansicht schreibgeschützt ist (z. B. Coach-Einsicht).
  final bool readOnly;

  /// Optionale Testdaten (für isolierte Widget-Tests ohne Firestore).
  final Map<String, dynamic>? initialUserDocOverride;

  /// Optionaler Test-Callback beim Speichern (für isolierte Widget-Tests).
  final Future<void> Function(Map<String, dynamic> savedPayload)?
      onSaveOverride;

  /// Optionaler injizierter [ProfileAvatarService] für isolierte Avatar-Tests.
  final ProfileAvatarService? avatarServiceOverride;

  /// Optionaler Picker-Override für isolierte Upload-Tests ohne nativen Dateidialog.
  final Future<Uint8List?> Function()? onPickAvatarBytesOverride;

  /// Erstellt die [V2AdvancedProfileView].
  const V2AdvancedProfileView({
    super.key,
    this.targetAthleteId,
    this.targetAthleteName,
    this.readOnly = false,
    this.initialUserDocOverride,
    this.onSaveOverride,
    this.avatarServiceOverride,
    this.onPickAvatarBytesOverride,
  });

  @override
  ConsumerState<V2AdvancedProfileView> createState() =>
      _V2AdvancedProfileViewState();
}

class _V2AdvancedProfileViewState extends ConsumerState<V2AdvancedProfileView> {
  final _formKey = GlobalKey<FormState>();

  // Persönliche Stammdaten-Controller (read-only E-Mail + editierbare Basisdaten)
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();

  // Physiologie- & Schwellenwert-Controller
  final _restingHrCtrl = TextEditingController();
  final _maxHrCtrl = TextEditingController();
  final _lthrCtrl = TextEditingController();
  final _runPaceCtrl = TextEditingController();
  final _swimPaceCtrl = TextEditingController();
  final _ftpCtrl = TextEditingController();

  String? _gender;
  DateTime? _birthDate;
  String? _loadedAvatarUrl;
  bool _avatarExplicitlyRemoved = false;
  Uint8List? _avatarPreviewBytes;
  bool _isUploadingAvatar = false;
  String? _avatarErrorText;

  MaxHrSource _maxHrSource = MaxHrSource.profile;
  DateTime? _lthrMeasuredAt;
  DateTime? _runThresholdMeasuredAt;
  DateTime? _swimThresholdMeasuredAt;
  DateTime? _ftpMeasuredAt;
  Map<PrDistance, PersonalBestEntry> _personalBests = {};
  AthleteTrainingContext _trainingContext = AthleteTrainingContext.defaults();

  bool _isSaving = false;
  bool _isLoading = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialUserDocOverride != null) {
      _applyUserDoc(widget.initialUserDocOverride!);
    } else {
      _loadFromFirestore();
    }
  }

  @override
  void dispose() {
    // Konsequente Speicherfreigabe aller Eingabe-Controller (AGENTS.md 8.3)
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    _restingHrCtrl.dispose();
    _maxHrCtrl.dispose();
    _lthrCtrl.dispose();
    _runPaceCtrl.dispose();
    _swimPaceCtrl.dispose();
    _ftpCtrl.dispose();
    super.dispose();
  }

  /// Lädt das Benutzerdokument sicher aus Firestore (`users/{uid}`).
  Future<void> _loadFromFirestore() async {
    String? uid = widget.targetAthleteId;
    try {
      if (uid == null && Firebase.apps.isNotEmpty) {
        uid = FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (e) {
      debugPrint('[V2AdvancedProfile] Auth-UID beim Laden nicht verfügbar: $e');
    }
    if (uid == null) return;

    if (mounted) setState(() => _isLoading = true);
    try {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      if (doc.exists && mounted) {
        _applyUserDoc(doc.data() ?? const {});
      }
    } catch (_) {
      // In Offline-/Test-Umgebungen ohne Firebase-Initialisierung still abfangen
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Übernimmt die geparsten Werte aus einem Firestore-Nutzerdokument in das Formular.
  void _applyUserDoc(Map<String, dynamic> userDoc) {
    if (_initialized) return;
    _initialized = true;

    final profileMap = userDoc['profile'] is Map
        ? Map<String, dynamic>.from(userDoc['profile'] as Map)
        : const <String, dynamic>{};

    // Persönliche Stammdaten konsistent aus Top-Level & `profile` übernehmen
    final displayName = (profileMap['displayName'] as String? ??
            userDoc['displayName'] as String? ??
            '')
        .trim();
    final nameParts = displayName.isNotEmpty
        ? displayName.split(RegExp(r'\s+'))
        : const <String>[];
    final firstName = (profileMap['firstName'] as String? ??
            userDoc['firstName'] as String? ??
            (nameParts.isNotEmpty ? nameParts.first : ''))
        .trim();
    final lastName = (profileMap['lastName'] as String? ??
            userDoc['lastName'] as String? ??
            (nameParts.length > 1 ? nameParts.sublist(1).join(' ') : ''))
        .trim();

    _firstNameCtrl.text = firstName;
    _lastNameCtrl.text = lastName;

    String email = (userDoc['email'] as String? ?? '').trim();
    if (email.isEmpty && widget.targetAthleteId == null) {
      try {
        if (Firebase.apps.isNotEmpty) {
          email = FirebaseAuth.instance.currentUser?.email?.trim() ?? '';
        }
      } catch (_) {}
    }
    _emailCtrl.text = email;

    final rawGender = (profileMap['gender'] as String? ?? '').trim().toLowerCase();
    _gender = const {'male', 'female', 'diverse'}.contains(rawGender)
        ? rawGender
        : null;

    final birthDateRaw = (profileMap['birthDate'] as String? ?? '').trim();
    _birthDate =
        birthDateRaw.isNotEmpty ? DateTime.tryParse(birthDateRaw) : null;

    final rawHeight = profileMap['heightCm'];
    _heightCtrl.text = rawHeight != null ? rawHeight.toString() : '';

    final rawWeight = profileMap['weightKg'];
    _weightCtrl.text = rawWeight != null ? rawWeight.toString() : '';

    User? authUser;
    try {
      if (Firebase.apps.isNotEmpty && widget.targetAthleteId == null) {
        authUser = FirebaseAuth.instance.currentUser;
      }
    } catch (_) {}
    _loadedAvatarUrl = ProfileAvatarService.resolveAvatarUrl(
      userDoc,
      authUser: authUser,
    );

    final data = AdvancedProfileData.fromUserDoc(userDoc);
    _restingHrCtrl.text = data.restingHrBpm?.toString() ?? '';
    _maxHrCtrl.text = data.maxHrBpm?.toString() ?? '';
    _maxHrSource = data.maxHrSource;
    _lthrCtrl.text = data.lthrBpm?.toString() ?? '';
    _lthrMeasuredAt = data.lthrMeasuredAt;
    _runPaceCtrl.text =
        AdvancedProfileValidator.formatPace(data.runThresholdPaceSecPerKm);
    _runThresholdMeasuredAt = data.runThresholdMeasuredAt;
    _swimPaceCtrl.text =
        AdvancedProfileValidator.formatPace(data.swimThresholdPaceSecPer100m);
    _swimThresholdMeasuredAt = data.swimThresholdMeasuredAt;
    _ftpCtrl.text = data.ftpWatts?.toString() ?? '';
    _ftpMeasuredAt = data.ftpMeasuredAt;
    _personalBests = Map<PrDistance, PersonalBestEntry>.from(
      data.personalBests,
    );
    _trainingContext = AthleteTrainingContext.fromMap(
      userDoc['trainingContext'] as Map<String, dynamic>?,
    );
  }

  /// Ermittelt die aktive UID für Profil- und Avatar-Aktionen.
  String? _resolveCurrentUid() {
    if (widget.targetAthleteId != null && widget.targetAthleteId!.isNotEmpty) {
      return widget.targetAthleteId;
    }
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (_) {}
    return widget.initialUserDocOverride?['uid'] as String?;
  }

  /// Wählt ein neues Profilbild aus, komprimiert es und lädt es über [ProfileAvatarService] hoch.
  Future<void> _handleUploadAvatar({required bool isEn}) async {
    if (widget.readOnly || _isUploadingAvatar) return;
    final uid = _resolveCurrentUid();
    if (uid == null && widget.avatarServiceOverride == null) return;

    final ProfileAvatarService service = widget.avatarServiceOverride ??
        ref.read(profileAvatarServiceProvider);

    setState(() {
      _isUploadingAvatar = true;
      _avatarErrorText = null;
    });

    try {
      final bytes = widget.onPickAvatarBytesOverride != null
          ? await widget.onPickAvatarBytesOverride!()
          : await service.pickAndCompressAvatarBytes();
      if (bytes == null || bytes.isEmpty) {
        if (mounted) setState(() => _isUploadingAvatar = false);
        return;
      }

      if (mounted) {
        setState(() {
          _avatarPreviewBytes = bytes;
          _avatarExplicitlyRemoved = false;
        });
      }

      final newUrl = await service.uploadAndPersistAvatar(
        uid: uid ?? 'test_uid',
        bytes: bytes,
      );

      ref.invalidate(userDocumentProvider);

      if (mounted) {
        setState(() {
          _loadedAvatarUrl = newUrl;
          _avatarPreviewBytes = null;
          _avatarExplicitlyRemoved = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Profile photo updated.' : 'Profilbild aktualisiert.',
            ),
          ),
        );
      }
    } catch (e) {
      final isTooLarge = e.toString().contains('AVATAR_TOO_LARGE');
      final msg = isTooLarge
          ? (isEn
              ? 'The selected image exceeds 2 MB. Please choose a smaller photo.'
              : 'Das ausgewählte Bild ist größer als 2 MB. Bitte wähle ein kleineres Foto.')
          : (isEn
              ? 'Could not upload profile photo. Please try again.'
              : 'Profilbild konnte nicht hochgeladen werden. Bitte versuche es erneut.');
      if (mounted) {
        setState(() {
          _avatarPreviewBytes = null;
          _avatarErrorText = msg;
        });
      }
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  /// Entfernt das aktuelle Profilbild sauber und stellt sofort den Initialen-Fallback her.
  Future<void> _handleRemoveAvatar({required bool isEn}) async {
    if (widget.readOnly || _isUploadingAvatar) return;
    final uid = _resolveCurrentUid();
    if (uid == null && widget.avatarServiceOverride == null) return;

    final ProfileAvatarService service = widget.avatarServiceOverride ??
        ref.read(profileAvatarServiceProvider);

    setState(() {
      _isUploadingAvatar = true;
      _avatarErrorText = null;
    });

    try {
      await service.removeAvatar(uid: uid ?? 'test_uid');
      ref.invalidate(userDocumentProvider);

      if (mounted) {
        setState(() {
          _loadedAvatarUrl = null;
          _avatarPreviewBytes = null;
          _avatarExplicitlyRemoved = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Profile photo removed.' : 'Profilbild entfernt.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _avatarErrorText = isEn
              ? 'Could not remove profile photo. Please try again.'
              : 'Profilbild konnte nicht entfernt werden. Bitte versuche es erneut.';
        });
      }
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  /// Öffnet einen Datums-Dialog zur Auswahl eines optionalen Messdatums.
  Future<void> _pickDate({
    required DateTime? current,
    required ValueChanged<DateTime?> onSelected,
  }) async {
    if (widget.readOnly) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) {
      setState(() => onSelected(picked));
    }
  }

  /// Öffnet den Editor-Dialog für eine einzelne Persönliche Bestleistung (PR).
  Future<void> _editPersonalBest(
    PrDistance distance, {
    required bool isEn,
    required String countryCode,
  }) async {
    if (widget.readOnly) return;
    final existing = _personalBests[distance];
    final result = await showDialog<_PrEditResult>(
      context: context,
      builder: (_) => _PrEditDialog(
        distance: distance,
        initialEntry: existing,
        isEn: isEn,
        countryCode: countryCode,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.deleted || result.entry == null) {
        _personalBests.remove(distance);
      } else {
        _personalBests[distance] = result.entry!;
      }
    });
  }

  /// Validiert alle optionalen Eingaben und speichert ausschließlich die editierbaren
  /// Profil- und Physiologiefelder (niemals gesperrte Server-Felder wie `role`, `coachId`,
  /// `authorizedCoachIds`, `isAdmin`, `metrics` oder `email`) in Firestore.
  Future<void> _saveAdvancedProfile(bool isEn) async {
    if (widget.readOnly) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final uid = _resolveCurrentUid();
    if (uid == null && widget.onSaveOverride == null) return;

    setState(() => _isSaving = true);
    try {
      final firstName = _firstNameCtrl.text.trim();
      final lastName = _lastNameCtrl.text.trim();
      final displayName = '$firstName $lastName'.trim();
      final heightCm = int.tryParse(_heightCtrl.text.trim());
      final weightText = _weightCtrl.text.trim().replaceAll(',', '.');
      final weightKg = double.tryParse(weightText);
      final birthDateIso = _birthDate != null
          ? '${_birthDate!.year.toString().padLeft(4, '0')}-'
              '${_birthDate!.month.toString().padLeft(2, '0')}-'
              '${_birthDate!.day.toString().padLeft(2, '0')}'
          : null;

      final model = AdvancedProfileData(
        restingHrBpm: int.tryParse(_restingHrCtrl.text.trim()),
        maxHrBpm: int.tryParse(_maxHrCtrl.text.trim()),
        maxHrSource: _maxHrSource,
        lthrBpm: int.tryParse(_lthrCtrl.text.trim()),
        lthrMeasuredAt: _lthrMeasuredAt,
        runThresholdPaceSecPerKm:
            AdvancedProfileValidator.parsePaceToSeconds(_runPaceCtrl.text),
        runThresholdMeasuredAt: _runThresholdMeasuredAt,
        swimThresholdPaceSecPer100m:
            AdvancedProfileValidator.parsePaceToSeconds(_swimPaceCtrl.text),
        swimThresholdMeasuredAt: _swimThresholdMeasuredAt,
        ftpWatts: int.tryParse(_ftpCtrl.text.trim()),
        ftpMeasuredAt: _ftpMeasuredAt,
        personalBests: Map<PrDistance, PersonalBestEntry>.unmodifiable(
          _personalBests,
        ),
      );

      final advPayload = model.toFirestorePayload();
      final advProfileMap = advPayload['profile'] is Map
          ? Map<String, dynamic>.from(advPayload['profile'] as Map)
          : <String, dynamic>{};

      final personalProfileMap = <String, dynamic>{
        ...advProfileMap,
        'firstName': firstName,
        'lastName': lastName,
        'displayName': displayName,
        'gender': _gender,
        'birthDate': birthDateIso,
        'heightCm': heightCm,
        'weightKg': weightKg,
      };

      // Strukturiertes Payload (für Tests & konsistente Struktur, strikt ohne Server-Felder)
      final payload = <String, dynamic>{
        ...advPayload,
        'firstName': firstName,
        'lastName': lastName,
        'displayName': displayName,
        'profile': personalProfileMap,
        'trainingContext': _trainingContext.toMap(),
      };

      if (widget.onSaveOverride != null) {
        await widget.onSaveOverride!(payload);
      } else {
        // Explizites update() mit Dot-Notation schont unberührte profile-Subfelder
        // (z. B. photoUrl, experienceLevel) und sendet niemals Server-Felder mit.
        final updateMap = <String, dynamic>{
          'firstName': firstName,
          'lastName': lastName,
          'displayName': displayName,
          'trainingContext': _trainingContext.toMap(),
          if (advPayload.containsKey('thresholds'))
            'thresholds': advPayload['thresholds'],
          if (advPayload.containsKey('personalBests'))
            'personalBests': advPayload['personalBests'],
          for (final entry in personalProfileMap.entries)
            'profile.${entry.key}': entry.value,
        };
        final docRef = FirebaseFirestore.instance.collection('users').doc(uid);
        try {
          await docRef.update(updateMap);
        } on FirebaseException catch (e) {
          if (e.code == 'not-found') {
            await docRef.set(payload, SetOptions(merge: true));
          } else {
            rethrow;
          }
        }
        ref.invalidate(userDocumentProvider);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Profile saved!' : 'Profil gespeichert!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Error saving profile: $e'
                  : 'Fehler beim Speichern: $e',
            ),
            backgroundColor: AppColors.statusError(isDark: isDark),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Granulare Selektoren gemäß Effizienz-Gebot (AGENTS.md Regel 10)
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final countryCode = ref.watch(
      settingsControllerProvider.select((s) => s.countryCode),
    );
    final experienceLevel = ref.watch(
      settingsControllerProvider.select((s) => s.experienceLevel),
    );
    final themeMode = ref.watch(
      settingsControllerProvider.select((s) => s.themeMode),
    );
    final measurementSystem = ref.watch(
      settingsControllerProvider.select((s) => s.measurementSystem),
    );

    final showThresholds =
        widget.readOnly || experienceLevel != ExperienceLevel.beginner;
    final showPrsAndExpert =
        widget.readOnly || experienceLevel == ExperienceLevel.expert;

    final isEn = lang == 'en';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Strikt nach COLOR_SYSTEM_V1.md: Light = Logo-Navy, Dark = Logo-Volt
    final accentColor = isDark ? AppColors.volt : AppColors.navy;
    final onAccentColor = isDark ? AppColors.navy : AppColors.white;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    final appBarTitle = widget.targetAthleteName != null &&
            widget.targetAthleteName!.trim().isNotEmpty
        ? (isEn
            ? '${widget.targetAthleteName} • Profile'
            : '${widget.targetAthleteName} • Profil')
        : (isEn ? 'Profile & Settings' : 'Profil & Einstellungen');

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(appBarTitle),
      ),
      body: SafeArea(
        child: _isLoading
            ? Center(
                child: CircularProgressIndicator(color: accentColor),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1280.0),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 0a. Profilbild-Sektion ganz oben (Option A+, gemeinsames UserAvatarCircle)
                          _buildAvatarHeaderSection(
                            isDark: isDark,
                            isEn: isEn,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            primaryText: primaryText,
                            secondaryText: secondaryText,
                            accentColor: accentColor,
                            onAccentColor: onAccentColor,
                          ),
                          const SizedBox(height: 16),

                          // 0b. Persönliche Daten (Vorname, Nachname, read-only E-Mail & optionale Stammdaten)
                          _buildPersonalDataSection(
                            isDark: isDark,
                            isEn: isEn,
                            countryCode: countryCode,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            primaryText: primaryText,
                            secondaryText: secondaryText,
                            accentColor: accentColor,
                          ),
                          const SizedBox(height: 16),

                          // Ruhiger Hinweis zu freiwilligen Angaben & Coach-Ansicht
                          _InfoBanner(
                            icon: widget.readOnly
                                ? Icons.visibility_outlined
                                : Icons.science_outlined,
                            text: widget.readOnly
                                ? (isEn
                                    ? 'Read-only coach view of athlete physiology and personal bests.'
                                    : 'Schreibgeschützte Coach-Ansicht der physiologischen Basiswerte und Bestleistungen.')
                                : (isEn
                                    ? 'All fields are optional — you decide what to store. ORBIT never replaces your real max HR with a blind 220 − age formula.'
                                    : 'Alle Angaben sind freiwillig — du entscheidest, was du hinterlegst. ORBIT ersetzt deinen Maximalpuls niemals blind durch 220 − Alter.'),
                            accentColor: accentColor,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            secondaryText: secondaryText,
                          ),
                          const SizedBox(height: 16),

                          // 0. EINZIGE zentrale Niveau- / Coach-Modus-Auswahl
                          if (!widget.readOnly) ...[
                            Builder(
                              builder: (context) {
                                final isTrainerRole = ref.watch(
                                      userDocumentProvider.select(
                                        (d) => d.valueOrNull?['role'],
                                      ),
                                    ) ==
                                    'TRAINER';
                                final coachMode = ref.watch(
                                  settingsControllerProvider
                                      .select((s) => s.coachMode),
                                );

                                if (isTrainerRole) {
                                  return _SectionCard(
                                    key: const Key('v2_profile_coach_mode_section'),
                                    title: isEn
                                        ? 'Coach View Mode'
                                        : 'Coach-Ansichtsmodus',
                                    cardBg: cardBg,
                                    borderColor: borderColor,
                                    primaryText: primaryText,
                                    children: [
                                      SegmentedButton<CoachGlobalMode>(
                                        key: const Key(
                                          'v2_profile_coach_mode_selector',
                                        ),
                                        segments: [
                                          ButtonSegment<CoachGlobalMode>(
                                            value:
                                                CoachGlobalMode.simpleDownload,
                                            label: Text(
                                              AppStrings.coachModeLabel(
                                                CoachGlobalMode.simpleDownload,
                                                lang: lang,
                                              ),
                                            ),
                                          ),
                                          ButtonSegment<CoachGlobalMode>(
                                            value: CoachGlobalMode.fullAnalysis,
                                            label: Text(
                                              AppStrings.coachModeLabel(
                                                CoachGlobalMode.fullAnalysis,
                                                lang: lang,
                                              ),
                                            ),
                                          ),
                                        ],
                                        selected: {coachMode},
                                        onSelectionChanged: (sel) {
                                          if (sel.isNotEmpty) {
                                            ref
                                                .read(
                                                  settingsControllerProvider
                                                      .notifier,
                                                )
                                                .setCoachMode(sel.first);
                                          }
                                        },
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        AppStrings.coachModeDescription(
                                          coachMode,
                                          lang: lang,
                                        ),
                                        style: AppTypography.bodySmall.copyWith(
                                          color: secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  );
                                }

                                return _SectionCard(
                                  key: const Key('v2_profile_level_section'),
                                  title: isEn
                                      ? 'Experience Level'
                                      : 'Dein Trainings-Niveau',
                                  cardBg: cardBg,
                                  borderColor: borderColor,
                                  primaryText: primaryText,
                                  children: [
                                    SegmentedButton<ExperienceLevel>(
                                      key: const Key(
                                        'v2_profile_level_selector',
                                      ),
                                      segments: [
                                        ButtonSegment<ExperienceLevel>(
                                          value: ExperienceLevel.beginner,
                                          label: Text(
                                            AppStrings.experienceLevelLabel(
                                              ExperienceLevel.beginner,
                                              lang: lang,
                                            ),
                                          ),
                                        ),
                                        ButtonSegment<ExperienceLevel>(
                                          value: ExperienceLevel.advanced,
                                          label: Text(
                                            AppStrings.experienceLevelLabel(
                                              ExperienceLevel.advanced,
                                              lang: lang,
                                            ),
                                          ),
                                        ),
                                        ButtonSegment<ExperienceLevel>(
                                          value: ExperienceLevel.expert,
                                          label: Text(
                                            AppStrings.experienceLevelLabel(
                                              ExperienceLevel.expert,
                                              lang: lang,
                                            ),
                                          ),
                                        ),
                                      ],
                                      selected: {experienceLevel},
                                      onSelectionChanged: (sel) {
                                        if (sel.isNotEmpty) {
                                          ref
                                              .read(
                                                settingsControllerProvider
                                                    .notifier,
                                              )
                                              .setExperienceLevel(sel.first);
                                        }
                                      },
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      AppStrings.experienceLevelDescription(
                                        experienceLevel,
                                        lang: lang,
                                      ),
                                      style: AppTypography.bodySmall.copyWith(
                                        color: secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 16),
                          ],

                          // 1. Herzfrequenz-Basiswerte (Ruhepuls & Maximalpuls inkl. Quelle)
                          _SectionCard(
                            key: const Key('v2_profile_hr_section'),
                            title: isEn
                                ? 'Heart Rate Baseline'
                                : 'Herzfrequenz-Basis',
                            cardBg: cardBg,
                            borderColor: borderColor,
                            primaryText: primaryText,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key(
                                        'v2_profile_resting_hr_field',
                                      ),
                                      controller: _restingHrCtrl,
                                      readOnly: widget.readOnly,
                                      keyboardType: TextInputType.number,
                                      validator: (v) => AdvancedProfileValidator
                                          .validateRestingHr(
                                        v,
                                        isEn: isEn,
                                      ),
                                      decoration: InputDecoration(
                                        labelText: isEn
                                            ? 'Resting HR (bpm)'
                                            : 'Ruhepuls (bpm)',
                                        hintText: '48',
                                        suffixIcon: TermInfoIcon(
                                          term: OrbitTermKey.restingHr,
                                          isEn: isEn,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key('v2_profile_max_hr_field'),
                                      controller: _maxHrCtrl,
                                      readOnly: widget.readOnly,
                                      keyboardType: TextInputType.number,
                                      validator: (v) => AdvancedProfileValidator
                                          .validateMaxHr(
                                        v,
                                        restingHrRaw: _restingHrCtrl.text,
                                        isEn: isEn,
                                      ),
                                      decoration: InputDecoration(
                                        labelText: isEn
                                            ? 'Max HR (bpm)'
                                            : 'Maximalpuls (bpm)',
                                        hintText: '192',
                                        suffixIcon: TermInfoIcon(
                                          term: OrbitTermKey.maxHr,
                                          isEn: isEn,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                isEn
                                    ? 'Max HR Source'
                                    : 'Quelle des Maximalpulses',
                                style: AppTypography.bodySmall.copyWith(
                                  color: secondaryText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ChoiceChip(
                                    key: const Key(
                                      'v2_profile_max_hr_source_profile',
                                    ),
                                    label: Text(
                                      isEn ? 'Profile value' : 'Profilwert',
                                    ),
                                    selected:
                                        _maxHrSource == MaxHrSource.profile,
                                    selectedColor: accentColor,
                                    labelStyle: TextStyle(
                                      color: _maxHrSource == MaxHrSource.profile
                                          ? onAccentColor
                                          : primaryText,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    onSelected: widget.readOnly
                                        ? null
                                        : (selected) {
                                            if (selected) {
                                              setState(
                                                () => _maxHrSource =
                                                    MaxHrSource.profile,
                                              );
                                            }
                                          },
                                  ),
                                  ChoiceChip(
                                    key: const Key(
                                      'v2_profile_max_hr_source_10s',
                                    ),
                                    label: Text(
                                      isEn
                                          ? 'Measured (10s series)'
                                          : 'Aus 10-Sek.-Reihe gemessen',
                                    ),
                                    selected:
                                        _maxHrSource == MaxHrSource.measured10s,
                                    selectedColor: accentColor,
                                    labelStyle: TextStyle(
                                      color: _maxHrSource ==
                                              MaxHrSource.measured10s
                                          ? onAccentColor
                                          : primaryText,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    onSelected: widget.readOnly
                                        ? null
                                        : (selected) {
                                            if (selected) {
                                              setState(
                                                () => _maxHrSource =
                                                    MaxHrSource.measured10s,
                                              );
                                            }
                                          },
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // 2. Schwellenwerte inkl. Messdatum (ab Fortgeschritten / Coach-Ansicht)
                          if (showThresholds) ...[
                            _SectionCard(
                              key: const Key('v2_profile_thresholds_section'),
                              title: isEn
                                  ? 'Thresholds & Test Dates'
                                  : 'Schwellenwerte & Messdaten',
                              cardBg: cardBg,
                              borderColor: borderColor,
                              primaryText: primaryText,
                              children: [
                                _ThresholdRow(
                                fieldKey: const Key('v2_profile_lthr_field'),
                                dateButtonKey:
                                    const Key('v2_profile_lthr_date_button'),
                                controller: _lthrCtrl,
                                readOnly: widget.readOnly,
                                keyboardType: TextInputType.number,
                                label: 'LTHR (bpm)',
                                hint: '172',
                                termKey: OrbitTermKey.lthr,
                                validator: (v) =>
                                    AdvancedProfileValidator.validateLthr(
                                  v,
                                  maxHrRaw: _maxHrCtrl.text,
                                  restingHrRaw: _restingHrCtrl.text,
                                  isEn: isEn,
                                ),
                                measuredAt: _lthrMeasuredAt,
                                countryCode: countryCode,
                                isEn: isEn,
                                secondaryText: secondaryText,
                                onPickDate: () => _pickDate(
                                  current: _lthrMeasuredAt,
                                  onSelected: (d) => _lthrMeasuredAt = d,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _ThresholdRow(
                                fieldKey:
                                    const Key('v2_profile_run_pace_field'),
                                dateButtonKey: const Key(
                                  'v2_profile_run_pace_date_button',
                                ),
                                controller: _runPaceCtrl,
                                readOnly: widget.readOnly,
                                keyboardType: TextInputType.datetime,
                                label: isEn
                                    ? 'Run Threshold (min/km)'
                                    : 'Lauf-Schwelle (min/km)',
                                hint: '4:15',
                                termKey: OrbitTermKey.threshold,
                                validator: (v) => AdvancedProfileValidator
                                    .validateRunThresholdPace(v, isEn: isEn),
                                measuredAt: _runThresholdMeasuredAt,
                                countryCode: countryCode,
                                isEn: isEn,
                                secondaryText: secondaryText,
                                onPickDate: () => _pickDate(
                                  current: _runThresholdMeasuredAt,
                                  onSelected: (d) =>
                                      _runThresholdMeasuredAt = d,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _ThresholdRow(
                                fieldKey:
                                    const Key('v2_profile_swim_pace_field'),
                                dateButtonKey: const Key(
                                  'v2_profile_swim_pace_date_button',
                                ),
                                controller: _swimPaceCtrl,
                                readOnly: widget.readOnly,
                                keyboardType: TextInputType.datetime,
                                label: isEn
                                    ? 'Swim CSS (min/100m)'
                                    : 'Schwimm-CSS (min/100m)',
                                hint: '1:35',
                                validator: (v) => AdvancedProfileValidator
                                    .validateSwimThresholdPace(v, isEn: isEn),
                                measuredAt: _swimThresholdMeasuredAt,
                                countryCode: countryCode,
                                isEn: isEn,
                                secondaryText: secondaryText,
                                onPickDate: () => _pickDate(
                                  current: _swimThresholdMeasuredAt,
                                  onSelected: (d) =>
                                      _swimThresholdMeasuredAt = d,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _ThresholdRow(
                                fieldKey: const Key('v2_profile_ftp_field'),
                                dateButtonKey:
                                    const Key('v2_profile_ftp_date_button'),
                                controller: _ftpCtrl,
                                readOnly: widget.readOnly,
                                termKey: OrbitTermKey.ftp,
                                keyboardType: TextInputType.number,
                                label: isEn
                                    ? 'Cycling FTP (Watts)'
                                    : 'FTP Radfahren (Watt)',
                                hint: '285',
                                validator: (v) =>
                                    AdvancedProfileValidator.validateFtpWatts(
                                  v,
                                  isEn: isEn,
                                ),
                                measuredAt: _ftpMeasuredAt,
                                countryCode: countryCode,
                                isEn: isEn,
                                secondaryText: secondaryText,
                                onPickDate: () => _pickDate(
                                  current: _ftpMeasuredAt,
                                  onSelected: (d) => _ftpMeasuredAt = d,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          ],

                          // 3. Persönliche Bestleistungen (PRs) — ab Experten-Niveau / Coach-Ansicht
                          if (showPrsAndExpert) ...[
                            _SectionCard(
                              key: const Key('v2_profile_prs_section'),
                              title: isEn
                                  ? 'Personal Bests (PRs)'
                                  : 'Persönliche Bestleistungen (PRs)',
                              cardBg: cardBg,
                              borderColor: borderColor,
                              primaryText: primaryText,
                              children: [
                                for (final distance in PrDistance.values)
                                  _PersonalBestRow(
                                    distance: distance,
                                    entry: _personalBests[distance],
                                    readOnly: widget.readOnly,
                                    isEn: isEn,
                                    countryCode: countryCode,
                                    accentColor: accentColor,
                                    borderColor: borderColor,
                                    primaryText: primaryText,
                                    secondaryText: secondaryText,
                                    onTap: () => _editPersonalBest(
                                      distance,
                                      isEn: isEn,
                                      countryCode: countryCode,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 16),
                          ],

                          // 3b. Verfügbarkeiten, Trainingsmöglichkeiten, Standort & .ics-Kalenderimport
                          V2TrainingContextCard(
                            initialContext: _trainingContext,
                            readOnly: widget.readOnly,
                            isEn: isEn,
                            onChanged: (next) =>
                                setState(() => _trainingContext = next),
                          ),
                          const SizedBox(height: 20),

                          // 4. Direktzugang zu Leistungsdiagnostik & Zonen (Phase 2.2)
                          OutlinedButton.icon(
                            key:
                                const Key('v2_profile_open_diagnostics_button'),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => V2ZonesDiagnosticsScreen(
                                    athleteId: widget.targetAthleteId,
                                    athleteName: widget.targetAthleteName,
                                  ),
                                ),
                              );
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            icon: const Icon(Icons.speed_rounded, size: 18),
                            label: Text(
                              isEn
                                  ? 'Diagnostics & Training Zones'
                                  : 'Leistungsdiagnostik & Trainingszonen',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (!widget.readOnly) ...[
                            const SizedBox(height: 10),
                            // 4b. Direktzugang zu Bulk-Upload (300+) & History Garmin Sync (Phase 2.3)
                            OutlinedButton.icon(
                              key: const Key(
                                'v2_profile_open_bulk_import_button',
                              ),
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const V2BulkImportAndGarminHistoryScreen(),
                                  ),
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                              ),
                              icon: const Icon(
                                Icons.upload_file_rounded,
                                size: 18,
                              ),
                              label: Text(
                                isEn
                                    ? 'Bulk Upload (300+) & History Garmin Sync'
                                    : 'Bulk-Upload (300+) & History Garmin Sync',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),

                          // 5. Speichern-Button (nur im bearbeitbaren Modus)
                          if (!widget.readOnly)
                            ElevatedButton(
                              key: const Key('v2_profile_save_button'),
                              onPressed: _isSaving
                                  ? null
                                  : () => _saveAdvancedProfile(isEn),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accentColor,
                                foregroundColor: onAccentColor,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                              ),
                              child: _isSaving
                                  ? SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: onAccentColor,
                                      ),
                                    )
                                  : Text(
                                      isEn
                                          ? 'Save Profile'
                                          : 'Profil speichern',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),

                          // 5b. Coach-Verbindung & offene Anfragen (Athleten, Deep-Link-Ziel `/profile`)
                          if (!widget.readOnly &&
                              ref.watch(
                                    userDocumentProvider.select(
                                      (asyncDoc) =>
                                          asyncDoc.valueOrNull?['role'],
                                    ),
                                  ) !=
                                  'TRAINER') ...[
                            const SizedBox(height: 20),
                            V1AthleteCoachConnectionCard(
                              key: const Key('v2_profile_coach_connection_card'),
                              lang: lang,
                            ),
                          ],

                          // 6. Integrierte App-Einstellungen & Konto (kein separater Umweg mehr)
                          if (!widget.readOnly) ...[
                            const SizedBox(height: 20),
                            _SectionCard(
                              key: const Key('v2_profile_app_settings_section'),
                              title: isEn
                                  ? 'App Settings & Account'
                                  : 'App-Einstellungen & Konto',
                              cardBg: cardBg,
                              borderColor: borderColor,
                              primaryText: primaryText,
                              children: [
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.language, size: 20),
                                  title: Text(
                                    AppStrings.settingsLanguageTitle(
                                      lang: lang,
                                    ),
                                  ),
                                  trailing: DropdownButton<String>(
                                    value: lang,
                                    underline: const SizedBox.shrink(),
                                    items: const [
                                      DropdownMenuItem(
                                        value: 'de',
                                        child: Text('DE'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'en',
                                        child: Text('EN'),
                                      ),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        ref
                                            .read(
                                              settingsControllerProvider
                                                  .notifier,
                                            )
                                            .setLanguage(val);
                                      }
                                    },
                                  ),
                                ),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading:
                                      const Icon(Icons.brightness_6, size: 20),
                                  title: Text(
                                    AppStrings.settingsThemeTitle(lang: lang),
                                  ),
                                  trailing: DropdownButton<ThemeMode>(
                                    value: themeMode,
                                    underline: const SizedBox.shrink(),
                                    items: [
                                      DropdownMenuItem(
                                        value: ThemeMode.system,
                                        child: Text(
                                          isEn ? 'System' : 'System',
                                        ),
                                      ),
                                      DropdownMenuItem(
                                        value: ThemeMode.light,
                                        child: Text(
                                          isEn ? 'Light' : 'Hell',
                                        ),
                                      ),
                                      DropdownMenuItem(
                                        value: ThemeMode.dark,
                                        child: Text(
                                          isEn ? 'Dark' : 'Dunkel',
                                        ),
                                      ),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        ref
                                            .read(
                                              settingsControllerProvider
                                                  .notifier,
                                            )
                                            .setThemeMode(val);
                                      }
                                    },
                                  ),
                                ),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading:
                                      const Icon(Icons.straighten, size: 20),
                                  title: Text(
                                    AppStrings.settingsUnitsTitle(lang: lang),
                                  ),
                                  trailing: DropdownButton<MeasurementSystem>(
                                    value: measurementSystem,
                                    underline: const SizedBox.shrink(),
                                    items: [
                                      DropdownMenuItem(
                                        value: MeasurementSystem.metric,
                                        child: Text(
                                          isEn ? 'Metric' : 'Metrisch',
                                        ),
                                      ),
                                      DropdownMenuItem(
                                        value: MeasurementSystem.imperial,
                                        child: Text(
                                          isEn ? 'Imperial' : 'Imperial',
                                        ),
                                      ),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        ref
                                            .read(
                                              settingsControllerProvider
                                                  .notifier,
                                            )
                                            .setMeasurementSystem(val);
                                      }
                                    },
                                  ),
                                ),
                                const Divider(),
                                Builder(
                                  builder: (context) {
                                    final garminStatus = ref
                                            .watch(garminStatusStreamProvider)
                                            .valueOrNull ??
                                        const GarminStatus();
                                    final isConnected = garminStatus.state ==
                                        GarminConnectionState.connected;
                                    final isLegacyOAuth1 = isConnected &&
                                        garminStatus.authVersion != 'OAUTH2';
                                    final badgeColor = isLegacyOAuth1
                                        ? AppColors.statusWarning(
                                            isDark: isDark,
                                          )
                                        : isConnected
                                            ? AppColors.statusSuccess(
                                                isDark: isDark,
                                              )
                                            : secondaryText;
                                    final badgeLabel = isLegacyOAuth1
                                        ? (isEn
                                            ? 'OAuth 2.0 Upgrade'
                                            : 'OAuth-2.0-Upgrade')
                                        : isConnected
                                            ? (isEn ? 'Connected' : 'Verbunden')
                                            : (isEn
                                                ? 'Not connected'
                                                : 'Nicht verbunden');

                                    return ListTile(
                                      key: const Key(
                                        'v2_profile_garmin_connect_tile',
                                      ),
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                        Icons.sync_alt,
                                        size: 20,
                                      ),
                                      title: Text(
                                        AppStrings.settingsGarminTitle(
                                          lang: lang,
                                        ),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: badgeColor.withValues(
                                                alpha: 0.14,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              border: Border.all(
                                                color: badgeColor.withValues(
                                                  alpha: 0.4,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              badgeLabel,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: badgeColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          const Icon(Icons.chevron_right),
                                        ],
                                      ),
                                      onTap: () =>
                                          context.push('/settings/garmin'),
                                    );
                                  },
                                ),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.privacy_tip_outlined,
                                    size: 20,
                                  ),
                                  title: Text(
                                    isEn
                                        ? 'Privacy, Export & Account Deletion'
                                        : 'Datenschutz, Export & Konto',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => context.push('/settings'),
                                ),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.gavel_outlined,
                                    size: 20,
                                  ),
                                  title: Text(
                                    isEn
                                        ? 'Privacy Policy & Legal Notice'
                                        : 'Datenschutz & Impressum',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => LegalDocumentsSheet.show(
                                    context,
                                    lang: lang,
                                  ),
                                ),
                                ListTile(
                                  key: const Key('profile_settings_bug_report_tile'),
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.bug_report_outlined,
                                    size: 20,
                                  ),
                                  title: Text(
                                    AppStrings.settingsBugReportTitle(
                                      lang: lang,
                                    ),
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => showBetaBugReporterSheet(
                                    context,
                                  ),
                                ),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.logout,
                                    size: 20,
                                    color: AppColors.statusError(
                                      isDark: isDark,
                                    ),
                                  ),
                                  title: Text(
                                    AppStrings.navLogout(lang: lang),
                                    style: TextStyle(
                                      color: AppColors.statusError(
                                        isDark: isDark,
                                      ),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onTap: () =>
                                      ref.read(authServiceProvider).signOut(),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 24),

                          // 5. Versions- & Serverstandort-Footer
                          Center(
                            child: Column(
                              children: [
                                Text(
                                  'ORBIT ${AppInfo.fullVersionString}',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: secondaryText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isEn
                                      ? 'Server region: ${AppInfo.region}'
                                      : 'Server-Region: ${AppInfo.region}',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: secondaryText,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// Baut die Profilbild-Sektion ganz oben im Profil-Tab (Option A+, 0 Drop-Shadows).
  ///
  /// Nutzt exakt das gemeinsame [UserAvatarCircle] (`radius: 40`), zeigt Initialen-Fallback,
  /// bietet Upload/Entfernen mit `>= 48x48 dp` Tippfläche sowie klaren Lade- & Fehlerstatus.
  Widget _buildAvatarHeaderSection({
    required bool isDark,
    required bool isEn,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
    required Color onAccentColor,
  }) {
    final liveDoc = ref.watch(
      userDocumentProvider.select((asyncDoc) => asyncDoc.valueOrNull),
    );
    final liveUrl = widget.targetAthleteId == null
        ? ProfileAvatarService.resolveAvatarUrl(liveDoc)
        : null;
    final effectiveAvatarUrl = _avatarExplicitlyRemoved
        ? ''
        : (_loadedAvatarUrl ?? liveUrl);
    final hasActivePhoto = (_avatarPreviewBytes != null &&
            _avatarPreviewBytes!.isNotEmpty) ||
        (effectiveAvatarUrl != null && effectiveAvatarUrl.trim().isNotEmpty);

    final fullName =
        '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim();

    return Container(
      key: const Key('v2_profile_avatar_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              UserAvatarCircle(
                key: const Key('v2_profile_avatar_circle'),
                radius: 40,
                previewBytes: _avatarPreviewBytes,
                photoUrlOverride:
                    widget.targetAthleteId != null || _avatarExplicitlyRemoved || _loadedAvatarUrl != null
                        ? (effectiveAvatarUrl ?? '')
                        : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fullName.isNotEmpty
                          ? fullName
                          : (isEn ? 'Your Profile' : 'Dein Profil'),
                      style: AppTypography.title.copyWith(
                        fontSize: 17,
                        color: primaryText,
                      ),
                    ),
                    if (_emailCtrl.text.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        _emailCtrl.text.trim(),
                        style: AppTypography.bodySmall.copyWith(
                          fontSize: 12.5,
                          color: secondaryText,
                        ),
                      ),
                    ],
                    if (!widget.readOnly) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            key: const Key('v2_profile_upload_avatar_btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: accentColor,
                              foregroundColor: onAccentColor,
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _isUploadingAvatar
                                ? null
                                : () => _handleUploadAvatar(isEn: isEn),
                            icon: _isUploadingAvatar
                                ? SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: onAccentColor,
                                    ),
                                  )
                                : const Icon(Icons.photo_camera_outlined, size: 18),
                            label: Text(
                              isEn ? 'Change photo' : 'Profilbild ändern',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (hasActivePhoto)
                            OutlinedButton.icon(
                              key: const Key('v2_profile_remove_avatar_btn'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: primaryText,
                                side: BorderSide(color: borderColor),
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _isUploadingAvatar
                                  ? null
                                  : () => _handleRemoveAvatar(isEn: isEn),
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: Text(
                                isEn ? 'Remove photo' : 'Bild entfernen',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (_avatarErrorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _avatarErrorText!,
              key: const Key('v2_profile_avatar_error'),
              style: TextStyle(
                fontSize: 12,
                color: AppColors.statusError(isDark: isDark),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Baut die ruhige Karte „Persönliche Daten“ / „Personal details“ (Option A+, DE/EN).
  ///
  /// Enthält Vorname, Nachname, schreibgeschützte Login-E-Mail sowie die bestehenden
  /// optionalen Profilfelder (Geburtsdatum, Geschlecht, Körpergröße, Gewicht).
  Widget _buildPersonalDataSection({
    required bool isDark,
    required bool isEn,
    required String countryCode,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
  }) {
    final birthDateLabel = _birthDate != null
        ? CountryDateTimeFormatter.formatDate(
            _birthDate!,
            countryCode: countryCode,
          )
        : (isEn ? 'Not set' : 'Nicht angegeben');

    return _SectionCard(
      key: const Key('v2_profile_personal_data_section'),
      title: isEn ? 'Personal details' : 'Persönliche Daten',
      cardBg: cardBg,
      borderColor: borderColor,
      primaryText: primaryText,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 520;
            final firstField = TextFormField(
              key: const Key('v2_profile_first_name_field'),
              controller: _firstNameCtrl,
              enabled: !widget.readOnly,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isEn ? 'First name' : 'Vorname',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              validator: (val) {
                if ((val ?? '').trim().length > 80) {
                  return isEn ? 'Max. 80 characters' : 'Max. 80 Zeichen';
                }
                return null;
              },
            );
            final lastField = TextFormField(
              key: const Key('v2_profile_last_name_field'),
              controller: _lastNameCtrl,
              enabled: !widget.readOnly,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isEn ? 'Last name' : 'Nachname',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              validator: (val) {
                if ((val ?? '').trim().length > 80) {
                  return isEn ? 'Max. 80 characters' : 'Max. 80 Zeichen';
                }
                return null;
              },
            );

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: firstField),
                  const SizedBox(width: 12),
                  Expanded(child: lastField),
                ],
              );
            }
            return Column(
              children: [
                firstField,
                const SizedBox(height: 12),
                lastField,
              ],
            );
          },
        ),
        const SizedBox(height: 12),

        // Schreibgeschützte Login-E-Mail-Adresse mit klarem Hinweis
        TextFormField(
          key: const Key('v2_profile_email_readonly_field'),
          controller: _emailCtrl,
          readOnly: true,
          enabled: false,
          decoration: InputDecoration(
            labelText: isEn ? 'Email address' : 'E-Mail-Adresse',
            helperText: isEn
                ? 'Your sign-in email address cannot be changed directly here.'
                : 'Deine Anmelde-E-Mail-Adresse kann hier nicht direkt geändert werden.',
            helperMaxLines: 2,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Geburtsdatum & Geschlecht (optional)
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 520;
            final birthField = InkWell(
              key: const Key('v2_profile_birthdate_picker'),
              borderRadius: BorderRadius.circular(10),
              onTap: widget.readOnly
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _birthDate ?? DateTime(1995, 6, 15),
                        firstDate: DateTime(1920),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null && mounted) {
                        setState(() => _birthDate = picked);
                      }
                    },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: isEn ? 'Date of birth (optional)' : 'Geburtsdatum (optional)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  suffixIcon: (!widget.readOnly && _birthDate != null)
                      ? IconButton(
                          tooltip: isEn ? 'Clear date' : 'Datum entfernen',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() => _birthDate = null),
                        )
                      : Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: secondaryText,
                        ),
                ),
                child: Text(
                  birthDateLabel,
                  style: TextStyle(
                    fontSize: 14,
                    color: _birthDate != null ? primaryText : secondaryText,
                  ),
                ),
              ),
            );

            final genderField = DropdownButtonFormField<String?>(
              key: const Key('v2_profile_gender_dropdown'),
              initialValue: _gender,
              decoration: InputDecoration(
                labelText: isEn ? 'Gender (optional)' : 'Geschlecht (optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(isEn ? 'Not specified' : 'Nicht angegeben'),
                ),
                DropdownMenuItem<String?>(
                  value: 'male',
                  child: Text(isEn ? 'Male' : 'Männlich'),
                ),
                DropdownMenuItem<String?>(
                  value: 'female',
                  child: Text(isEn ? 'Female' : 'Weiblich'),
                ),
                DropdownMenuItem<String?>(
                  value: 'diverse',
                  child: Text(isEn ? 'Diverse' : 'Divers'),
                ),
              ],
              onChanged: widget.readOnly
                  ? null
                  : (val) => setState(() => _gender = val),
            );

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: birthField),
                  const SizedBox(width: 12),
                  Expanded(child: genderField),
                ],
              );
            }
            return Column(
              children: [
                birthField,
                const SizedBox(height: 12),
                genderField,
              ],
            );
          },
        ),
        const SizedBox(height: 12),

        // Körpergröße (cm) & Gewicht (kg) — optional
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 520;
            final heightField = TextFormField(
              key: const Key('v2_profile_height_field'),
              controller: _heightCtrl,
              enabled: !widget.readOnly,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: isEn ? 'Height in cm (optional)' : 'Körpergröße in cm (optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              validator: (val) {
                final clean = (val ?? '').trim();
                if (clean.isEmpty) return null;
                final parsed = int.tryParse(clean);
                if (parsed == null || parsed < 100 || parsed > 250) {
                  return isEn ? 'Enter 100–250 cm' : 'Bitte 100–250 cm eingeben';
                }
                return null;
              },
            );

            final weightField = TextFormField(
              key: const Key('v2_profile_weight_field'),
              controller: _weightCtrl,
              enabled: !widget.readOnly,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: isEn ? 'Weight in kg (optional)' : 'Gewicht in kg (optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              validator: (val) {
                final clean = (val ?? '').trim().replaceAll(',', '.');
                if (clean.isEmpty) return null;
                final parsed = double.tryParse(clean);
                if (parsed == null || parsed < 30 || parsed > 250) {
                  return isEn ? 'Enter 30–250 kg' : 'Bitte 30–250 kg eingeben';
                }
                return null;
              },
            );

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: heightField),
                  const SizedBox(width: 12),
                  Expanded(child: weightField),
                ],
              );
            }
            return Column(
              children: [
                heightField,
                const SizedBox(height: 12),
                weightField,
              ],
            );
          },
        ),
        if (!widget.readOnly) ...[
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const Key('v2_profile_personal_save_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: isDark ? AppColors.navy : AppColors.white,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _isSaving ? null : () => _saveAdvancedProfile(isEn),
              icon: _isSaving
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: isDark ? AppColors.navy : AppColors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 18),
              label: Text(
                isEn ? 'Save personal details' : 'Persönliche Daten speichern',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Kompakter Hinweis-Container für Datenminimierung und Coach-Kontext.
class _InfoBanner extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color accentColor;
  final Color cardBg;
  final Color borderColor;
  final Color secondaryText;

  const _InfoBanner({
    required this.icon,
    required this.text,
    required this.accentColor,
    required this.cardBg,
    required this.borderColor,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accentColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(
                color: secondaryText,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Einheitliche Sektions-Karte im Clean Professional Design (`COLOR_SYSTEM_V1`).
class _SectionCard extends StatelessWidget {
  final String title;
  final Color cardBg;
  final Color borderColor;
  final Color primaryText;
  final List<Widget> children;

  const _SectionCard({
    super.key,
    required this.title,
    required this.cardBg,
    required this.borderColor,
    required this.primaryText,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AppTypography.title.copyWith(
              color: primaryText,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// Eingabezeile für einen Schwellenwert kombiniert mit optionalem Messdatum.
class _ThresholdRow extends StatelessWidget {
  final Key fieldKey;
  final Key dateButtonKey;
  final TextEditingController controller;
  final bool readOnly;
  final TextInputType keyboardType;
  final String label;
  final String hint;
  final String? Function(String?) validator;
  final DateTime? measuredAt;
  final String countryCode;
  final bool isEn;
  final Color secondaryText;
  final VoidCallback onPickDate;
  final OrbitTermKey? termKey;

  const _ThresholdRow({
    required this.fieldKey,
    required this.dateButtonKey,
    required this.controller,
    required this.readOnly,
    required this.keyboardType,
    required this.label,
    required this.hint,
    required this.validator,
    required this.measuredAt,
    required this.countryCode,
    required this.isEn,
    required this.secondaryText,
    required this.onPickDate,
    this.termKey,
  });

  @override
  Widget build(BuildContext context) {
    final formattedDate = measuredAt != null
        ? CountryDateTimeFormatter.formatDate(
            measuredAt!,
            countryCode: countryCode,
          )
        : (isEn ? 'Test date' : 'Messdatum');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: TextFormField(
            key: fieldKey,
            controller: controller,
            readOnly: readOnly,
            keyboardType: keyboardType,
            validator: validator,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              suffixIcon: termKey != null
                  ? TermInfoIcon(term: termKey!, isEn: isEn)
                  : null,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: OutlinedButton.icon(
            key: dateButtonKey,
            onPressed: readOnly ? null : onPickDate,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
            ),
            icon: const Icon(Icons.event_outlined, size: 16),
            label: Text(
              formattedDate,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: measuredAt != null ? null : secondaryText,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Einzelne Zeile einer Persönlichen Bestleistung (PR) inkl. Herkunfts-Badge.
class _PersonalBestRow extends StatelessWidget {
  final PrDistance distance;
  final PersonalBestEntry? entry;
  final bool readOnly;
  final bool isEn;
  final String countryCode;
  final Color accentColor;
  final Color borderColor;
  final Color primaryText;
  final Color secondaryText;
  final VoidCallback onTap;

  const _PersonalBestRow({
    required this.distance,
    required this.entry,
    required this.readOnly,
    required this.isEn,
    required this.countryCode,
    required this.accentColor,
    required this.borderColor,
    required this.primaryText,
    required this.secondaryText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final timeLabel = entry != null
        ? AdvancedProfileValidator.formatDuration(entry!.timeSec)
        : '—';
    final dateLabel = entry?.achievedAt != null
        ? CountryDateTimeFormatter.formatDate(
            entry!.achievedAt!,
            countryCode: countryCode,
          )
        : null;
    final sourceLabel = entry == null
        ? null
        : (entry!.source == MetricDataSource.device
            ? (isEn ? 'Device' : 'Gerät')
            : (isEn ? 'ORBIT calculated' : 'ORBIT berechnet'));

    return InkWell(
      key: Key('v2_profile_pr_row_${distance.key}'),
      onTap: readOnly ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 104,
              child: Text(
                distance.label(isEn: isEn),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    timeLabel,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: entry != null ? primaryText : secondaryText,
                    ),
                  ),
                  if (dateLabel != null || sourceLabel != null)
                    Text(
                      [
                        if (dateLabel != null) dateLabel,
                        if (sourceLabel != null) sourceLabel,
                      ].join(' • '),
                      style: TextStyle(fontSize: 11.5, color: secondaryText),
                    ),
                ],
              ),
            ),
            if (!readOnly)
              Icon(
                entry != null ? Icons.edit_outlined : Icons.add_circle_outline,
                size: 18,
                color: accentColor,
              ),
          ],
        ),
      ),
    );
  }
}

/// Ergebnis-Objekt des PR-Bearbeitungsdialogs.
class _PrEditResult {
  final PersonalBestEntry? entry;
  final bool deleted;

  const _PrEditResult({this.entry, this.deleted = false});
}

/// Dialog zum Erfassen oder Bearbeiten einer Persönlichen Bestleistung (PR).
///
/// Warum eigenes `StatefulWidget`: Kapselt den [TextEditingController], sodass
/// `dispose()` sauber erst nach Schließen des Dialogs ausgeführt wird.
class _PrEditDialog extends StatefulWidget {
  final PrDistance distance;
  final PersonalBestEntry? initialEntry;
  final bool isEn;
  final String countryCode;

  const _PrEditDialog({
    required this.distance,
    required this.initialEntry,
    required this.isEn,
    required this.countryCode,
  });

  @override
  State<_PrEditDialog> createState() => _PrEditDialogState();
}

class _PrEditDialogState extends State<_PrEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _timeCtrl;
  DateTime? _achievedAt;
  MetricDataSource _source = MetricDataSource.device;

  @override
  void initState() {
    super.initState();
    _timeCtrl = TextEditingController(
      text: AdvancedProfileValidator.formatDuration(
        widget.initialEntry?.timeSec,
      ),
    );
    _achievedAt = widget.initialEntry?.achievedAt;
    _source = widget.initialEntry?.source ?? MetricDataSource.device;
  }

  @override
  void dispose() {
    _timeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEn = widget.isEn;
    return AlertDialog(
      title: Text(
        '${widget.distance.label(isEn: isEn)} • ${isEn ? 'Personal Best' : 'Bestleistung'}',
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('v2_pr_dialog_time_field'),
              controller: _timeCtrl,
              keyboardType: TextInputType.datetime,
              validator: (v) {
                if ((v ?? '').trim().isEmpty) {
                  return isEn
                      ? 'Please enter a time.'
                      : 'Bitte eine Zeit eingeben.';
                }
                return AdvancedProfileValidator.validatePrDuration(
                  v,
                  isEn: isEn,
                );
              },
              decoration: InputDecoration(
                labelText: isEn
                    ? 'Time (mm:ss or h:mm:ss)'
                    : 'Zeit (mm:ss oder h:mm:ss)',
                hintText: '19:45',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _achievedAt ?? DateTime.now(),
                  firstDate: DateTime(1990),
                  lastDate: DateTime.now(),
                );
                if (picked != null && mounted) {
                  setState(() => _achievedAt = picked);
                }
              },
              icon: const Icon(Icons.event_outlined, size: 16),
              label: Text(
                _achievedAt != null
                    ? CountryDateTimeFormatter.formatDate(
                        _achievedAt!,
                        countryCode: widget.countryCode,
                      )
                    : (isEn
                        ? 'Select date (optional)'
                        : 'Datum wählen (optional)'),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MetricDataSource>(
              initialValue: _source,
              decoration: InputDecoration(
                labelText: isEn ? 'Source' : 'Herkunft',
              ),
              items: [
                DropdownMenuItem(
                  value: MetricDataSource.device,
                  child: Text(isEn ? 'Device' : 'Gerät'),
                ),
                DropdownMenuItem(
                  value: MetricDataSource.calculated,
                  child: Text(isEn ? 'ORBIT calculated' : 'ORBIT berechnet'),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _source = val);
              },
            ),
          ],
        ),
      ),
      actions: [
        if (widget.initialEntry != null)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const _PrEditResult(deleted: true)),
            child: Text(isEn ? 'Remove' : 'Entfernen'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isEn ? 'Cancel' : 'Abbrechen'),
        ),
        FilledButton(
          key: const Key('v2_pr_dialog_save_button'),
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            final sec =
                AdvancedProfileValidator.parseDurationToSeconds(_timeCtrl.text);
            if (sec == null) return;
            Navigator.of(context).pop(
              _PrEditResult(
                entry: PersonalBestEntry(
                  distance: widget.distance,
                  timeSec: sec,
                  achievedAt: _achievedAt,
                  source: _source,
                ),
              ),
            );
          },
          child: Text(isEn ? 'Apply' : 'Übernehmen'),
        ),
      ],
    );
  }
}
