/// Datei-Header: `lib/features/settings/providers/settings_provider.dart`
/// Zweck: Riverpod-Controller zur reaktiven und persistenten Verwaltung der
/// Benutzereinstellungen (Sprache DE/EN, Wohnland `countryCode`, ThemeMode
/// Hell/Dunkel/System, Einheitensystem und Erfahrungsstufe).
/// Architektur-Einordnung: Geschäftslogik-Schicht (`lib/features/settings/providers/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/metrics/term_resolver.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../../coach_link/models/coach_global_mode.dart';
import '../models/app_settings.dart';

/// Controller für die globalen App-Einstellungen ([AppSettings]).
///
/// Was: Verwaltet Sprachwechsel (`de`/`en`), Darstellungsmodus (`ThemeMode`),
/// Wohnland (`countryCode`), Einheitensystem und Erfahrungsstufe im Speicher
/// und synchronisiert Änderungen für eingeloggte Nutzer nicht-blockierend mit Firestore.
/// Warum: Sofortiges lokales State-Update garantiert ruckelfreie 120-Hz-Umschaltung
/// ohne Warten auf Netzwerk-Roundtrips (`AGENTS.md` Regel 10).
class SettingsController extends Notifier<AppSettings> {
  /// Zuletzt hydratisierte Nutzer-UID zur sicheren Erkennung von Logout und Account-Wechsel.
  String? _activeUid;

  /// Lokal geänderte Einstellungs-Schlüssel der aktuellen Session (für `_activeUid`),
  /// damit ein verzögerter Firestore-Snapshot eine bewusste lokale Änderung nicht überschreibt.
  final Set<String> _locallyMutatedKeys = <String>{};

  @override
  AppSettings build() {
    _activeUid = null;
    _locallyMutatedKeys.clear();

    // 1. Reaktiv auf Auth-Wechsel (Logout oder Athlet <-> Trainer im selben Browser) hören
    ref.listen<AsyncValue<User?>>(authStateChangesProvider, (_, next) {
      final uid = next.valueOrNull?.uid;
      if (uid == null) {
        if (_activeUid != null) {
          _resetForAccountChange(null);
        }
        return;
      }
      if (_activeUid != uid) {
        _resetForAccountChange(uid);
        final currentDoc = ref.read(userDocumentProvider).valueOrNull;
        if (currentDoc != null) {
          _applyUserDocument(currentDoc, fallbackUid: uid);
        } else {
          Future.microtask(() => _hydrateFromFirestore(expectedUid: uid));
        }
      }
    });

    // 2. Reaktiv auf das Firestore-Nutzerdokument hören (löst die Web-Reload-Race-Condition!)
    ref.listen<AsyncValue<Map<String, dynamic>?>>(
      userDocumentProvider,
      (prev, next) {
        final data = next.valueOrNull;
        if (data == null) {
          if (prev?.valueOrNull != null || _activeUid != null) {
            _resetForAccountChange(null);
          }
          return;
        }
        _applyUserDocument(data);
      },
    );

    // 3. Initialen Zustand sofort übernehmen, falls Nutzerdokument bereits geladen ist
    final initialDoc = ref.read(userDocumentProvider).valueOrNull;
    if (initialDoc != null) {
      final hydrated = _buildStateFromUserDocument(
        const AppSettings(),
        initialDoc,
      );
      _activeUid = _extractUid(initialDoc);
      return hydrated;
    }

    // Fallback-Hydration für sofort verfügbare Auth-Sessions
    Future.microtask(_hydrateFromFirestore);
    // Initialisiert die Standard-Einstellungen (DE, Wohnland DE, System-Theme, DSGVO-Karten aus)
    return const AppSettings();
  }

  /// Extrahiert eine konsistente Nutzer-UID aus dem Dokument oder der aktiven Auth-Session.
  String? _extractUid(Map<String, dynamic> data, {String? fallbackUid}) {
    final docUid = (data['uid'] as String?)?.trim();
    if (docUid != null && docUid.isNotEmpty) return docUid;
    if (fallbackUid != null && fallbackUid.isNotEmpty) return fallbackUid;
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (_) {}
    return null;
  }

  /// Setzt den lokalen Settings-State bei Logout oder Account-Wechsel sauber zurück,
  /// damit niemals Level, Coach-Modus oder `mapTilesConsentGranted` vom vorigen Konto hängen bleiben.
  void _resetForAccountChange(String? nextUid) {
    _activeUid = nextUid;
    _locallyMutatedKeys.clear();
    state = const AppSettings();
  }

  /// Wendet ein geladenes `users/{uid}`-Dokument reaktiv auf den Settings-State an.
  void _applyUserDocument(Map<String, dynamic> data, {String? fallbackUid}) {
    final docUid = _extractUid(data, fallbackUid: fallbackUid);
    if (docUid != null && _activeUid != null && docUid != _activeUid) {
      // Account-Wechsel über neuen Dokument-Stream erkannt: erst vollständig zurücksetzen
      _resetForAccountChange(docUid);
    } else if (docUid != null && _activeUid == null) {
      _activeUid = docUid;
    }

    final nextState = _buildStateFromUserDocument(state, data);
    if (nextState != state) {
      state = nextState;
    }
  }

  /// Berechnet einen aktualisierten [AppSettings]-Zustand aus `users/{uid}` unter
  /// Respektierung von `_locallyMutatedKeys` (lokale Änderungen werden nicht überschrieben).
  AppSettings _buildStateFromUserDocument(
    AppSettings base,
    Map<String, dynamic> data,
  ) {
    final settingsMap = data['settings'] is Map
        ? Map<String, dynamic>.from(data['settings'] as Map)
        : const <String, dynamic>{};
    final profileMap = data['profile'] is Map
        ? Map<String, dynamic>.from(data['profile'] as Map)
        : const <String, dynamic>{};

    final consent = settingsMap['mapTilesConsentGranted'] as bool?;
    final styleRaw = settingsMap['preferredMapStyle'] as String?;
    final parsedLevel = _parseExperienceLevel(
      settingsMap['experienceLevel'] ??
          profileMap['experienceLevel'] ??
          data['experienceLevel'],
    );
    final parsedCoachMode = _parseCoachMode(
      settingsMap['coachMode'] ??
          profileMap['coachMode'] ??
          data['coachMode'],
    );

    return base.copyWith(
      experienceLevel: (!_locallyMutatedKeys.contains('experienceLevel') &&
              parsedLevel != null)
          ? parsedLevel
          : base.experienceLevel,
      coachMode: (!_locallyMutatedKeys.contains('coachMode') &&
              parsedCoachMode != null)
          ? parsedCoachMode
          : base.coachMode,
      mapTilesConsentGranted:
          (!_locallyMutatedKeys.contains('mapTilesConsentGranted') &&
                  consent != null)
              ? consent
              : base.mapTilesConsentGranted,
      preferredMapStyle: (!_locallyMutatedKeys.contains('preferredMapStyle') &&
              styleRaw != null)
          ? MapTileStyle.fromCode(styleRaw)
          : base.preferredMapStyle,
    );
  }

  /// Parst einen gespeicherten Erfahrungsstufen-String fehlertolerant auf [ExperienceLevel].
  static ExperienceLevel? _parseExperienceLevel(Object? raw) {
    if (raw is! String) return null;
    switch (raw.trim().toUpperCase()) {
      case 'BEGINNER':
      case 'SIMPLE':
      case 'BASIC':
        return ExperienceLevel.beginner;
      case 'ADVANCED':
      case 'INTERMEDIATE':
        return ExperienceLevel.advanced;
      case 'EXPERT':
        return ExperienceLevel.expert;
      default:
        return null;
    }
  }

  /// Parst einen gespeicherten Coach-Modus-String fehlertolerant auf [CoachGlobalMode].
  static CoachGlobalMode? _parseCoachMode(Object? raw) {
    if (raw is! String) return null;
    switch (raw.trim().toUpperCase()) {
      case 'SIMPLE_DOWNLOAD':
      case 'SIMPLEDOWNLOAD':
      case 'BASIC':
        return CoachGlobalMode.simpleDownload;
      case 'FULL_ANALYSIS':
      case 'FULLANALYSIS':
      case 'EXPERT':
        return CoachGlobalMode.fullAnalysis;
      default:
        return null;
    }
  }

  /// Lädt persistierte Benutzereinstellungen (Erfahrungsstufe, Coach-Modus,
  /// DSGVO-Karten-Opt-in & Kartenstil) nicht-blockierend aus `users/{uid}`,
  /// sofern Firebase aktiv ist.
  Future<void> _hydrateFromFirestore({String? expectedUid}) async {
    try {
      if (Firebase.apps.isEmpty) return;
      final uid = expectedUid ?? FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      // Abbrechen, falls während des Netzwerk-Roundtrips ein Logout/Account-Wechsel stattfand
      if (FirebaseAuth.instance.currentUser?.uid != uid) return;
      final data = doc.data();
      if (data == null) return;
      _applyUserDocument(data, fallbackUid: uid);
    } catch (_) {
      // Offline- oder Test-Umgebungen ohne Firebase still tolerieren
    }
  }

  /// Ändert die aktive App-Sprache (`'de'` oder `'en'`) sofort und persistiert sie.
  ///
  /// [code]: ISO-Sprachcode (`'de'` oder `'en'`).
  void setLanguage(String code) {
    // Aktualisiert den lokalen State unmittelbar für verzögerungsfreien UI-Rebuild
    final normalized = code.toLowerCase() == 'en' ? 'en' : 'de';
    state = state.copyWith(languageCode: normalized);
    _persistSetting({'language': normalized});
  }

  /// Ändert das Wohnland (ISO-Ländercode wie `'DE'`, `'AT'`, `'CH'`) für die
  /// Datums- (`dd.mm.yy`) und 24h-Zeitformatierung.
  ///
  /// [countryCode]: Zweistelliger ISO-Ländercode.
  void setCountryCode(String countryCode) {
    // Normalisiert den Ländercode über CountryDateTimeFormatter und aktualisiert den State
    final normalized =
        CountryDateTimeFormatter.normalizeCountryCode(countryCode);
    state = state.copyWith(countryCode: normalized);
    _persistSetting({'countryCode': normalized}, profilePatch: {
      'countryCode': normalized,
    },);
  }

  /// Ändert das Maßsystem (Metrisch vs. Imperial).
  ///
  /// [system]: Gewähltes [MeasurementSystem].
  void setMeasurementSystem(MeasurementSystem system) {
    // Aktualisiert das Einheitensystem im lokalen State und in Firestore
    state = state.copyWith(measurementSystem: system);
    _persistSetting({
      'units': system == MeasurementSystem.imperial ? 'IMPERIAL' : 'METRIC',
    });
  }

  /// Ändert den Darstellungsmodus ([ThemeMode.system], [ThemeMode.light], [ThemeMode.dark]).
  ///
  /// [mode]: Gewählter [ThemeMode].
  void setThemeMode(ThemeMode mode) {
    // Sofortiger Theme-Wechsel ohne Flackern
    state = state.copyWith(themeMode: mode);
    _persistSetting({'themeMode': mode.name});
  }

  /// Ändert die Erfahrungsstufe ([ExperienceLevel.beginner], `advanced`, `expert`).
  ///
  /// [level]: Gewählte [ExperienceLevel].
  void setExperienceLevel(ExperienceLevel level) {
    // Aktualisiert Erfahrungsstufe lokal und in Firestore (schützt gegen Snapshot-Race)
    _locallyMutatedKeys.add('experienceLevel');
    state = state.copyWith(experienceLevel: level);
    _persistSetting(
      {'experienceLevel': level.name},
      profilePatch: {'experienceLevel': level.name.toUpperCase()},
    );
  }

  /// Ändert den globalen Coach-Ansichtsmodus ([CoachGlobalMode.simpleDownload] vs.
  /// [CoachGlobalMode.fullAnalysis]) an der Single Source of Truth (`settings.coachMode`)
  /// und persistiert den Modus in Firestore (`settings.coachMode` & `profile.coachMode`).
  ///
  /// [mode]: Gewählter [CoachGlobalMode].
  void setCoachMode(CoachGlobalMode mode) {
    _locallyMutatedKeys.add('coachMode');
    state = state.copyWith(coachMode: mode);
    final wireCode = mode == CoachGlobalMode.simpleDownload
        ? 'SIMPLE_DOWNLOAD'
        : 'FULL_ANALYSIS';
    _persistSetting(
      {'coachMode': wireCode},
      profilePatch: {'coachMode': wireCode},
    );
  }

  /// Speichert die explizite DSGVO-Zustimmung für externe Kartenkacheln (jederzeit widerrufbar).
  ///
  /// [granted]: `true` aktiviert externe Kachel-Anfragen (Standardstil: Topografie),
  /// `false` widerruft die Zustimmung sofort und kehrt zur datensparsamen Offline-Ansicht zurück.
  void setMapTilesConsent(bool granted) {
    // Bei erneuter Aktivierung nach Widerruf standardmäßig den ruhigen Outdoor-/Clean-Stil wählen
    _locallyMutatedKeys.add('mapTilesConsentGranted');
    _locallyMutatedKeys.add('preferredMapStyle');
    final nextStyle = granted &&
            state.preferredMapStyle == MapTileStyle.minimalOffline
        ? MapTileStyle.lightMap
        : state.preferredMapStyle;
    state = state.copyWith(
      mapTilesConsentGranted: granted,
      preferredMapStyle: nextStyle,
    );
    _persistSetting({
      'mapTilesConsentGranted': granted,
      'preferredMapStyle': nextStyle.code,
    });
  }

  /// Ändert den bevorzugten GPX-Kartenstil (`Topografie`, `Karte (Hell)`, `Minimal (Offline)`).
  ///
  /// [style]: Gewählter [MapTileStyle].
  void setPreferredMapStyle(MapTileStyle style) {
    _locallyMutatedKeys.add('preferredMapStyle');
    state = state.copyWith(preferredMapStyle: style);
    _persistSetting({'preferredMapStyle': style.code});
  }

  /// Persistiert Einstellungsänderungen im Hintergrund in Firestore (`users/{uid}`),
  /// sofern eine aktive Firebase-Session existiert.
  void _persistSetting(
    Map<String, dynamic> settingsPatch, {
    Map<String, dynamic>? profilePatch,
  }) {
    // Nicht-blockierendes Speichern mit sicherem Catch für Offline-/Test-Umgebungen
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;
      final payload = <String, dynamic>{
        'settings': settingsPatch,
        if (profilePatch != null) 'profile': profilePatch,
      };
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set(payload, SetOptions(merge: true))
          .catchError((_) {});
    } catch (_) {
      // In reinen Widget-Tests ohne Firebase-Initialisierung still ignorieren
    }
  }
}

/// Primärer Provider für den [SettingsController] und den aktuellen [AppSettings]-Zustand.
final settingsControllerProvider =
    NotifierProvider<SettingsController, AppSettings>(() {
  return SettingsController();
});

/// Komfort-Alias für [settingsControllerProvider].
final settingsProvider = settingsControllerProvider;
