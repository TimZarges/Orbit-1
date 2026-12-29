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
import '../../coach_link/models/coach_global_mode.dart';
import '../../coach_link/providers/coach_global_mode_provider.dart';
import '../models/app_settings.dart';

/// Controller für die globalen App-Einstellungen ([AppSettings]).
///
/// Was: Verwaltet Sprachwechsel (`de`/`en`), Darstellungsmodus (`ThemeMode`),
/// Wohnland (`countryCode`), Einheitensystem und Erfahrungsstufe im Speicher
/// und synchronisiert Änderungen für eingeloggte Nutzer nicht-blockierend mit Firestore.
/// Warum: Sofortiges lokales State-Update garantiert ruckelfreie 120-Hz-Umschaltung
/// ohne Warten auf Netzwerk-Roundtrips (`AGENTS.md` Regel 10).
class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    // Hydratisiert gespeicherte Nutzer-Settings (z. B. Karten-Zustimmung) im Hintergrund
    Future.microtask(_hydrateFromFirestore);
    // Initialisiert die Standard-Einstellungen (DE, Wohnland DE, System-Theme, DSGVO-Karten aus)
    return const AppSettings();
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
  Future<void> _hydrateFromFirestore() async {
    try {
      if (Firebase.apps.isEmpty) return;
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = doc.data();
      if (data == null) return;
      final settingsMap = data['settings'] is Map
          ? Map<String, dynamic>.from(data['settings'] as Map)
          : const <String, dynamic>{};
      final profileMap = data['profile'] is Map
          ? Map<String, dynamic>.from(data['profile'] as Map)
          : const <String, dynamic>{};

      final consent = settingsMap['mapTilesConsentGranted'] as bool?;
      final styleRaw = settingsMap['preferredMapStyle'] as String?;
      final parsedLevel = _parseExperienceLevel(
        settingsMap['experienceLevel'] ?? profileMap['experienceLevel'],
      );
      final parsedCoachMode = _parseCoachMode(
        settingsMap['coachMode'] ?? profileMap['coachMode'],
      );

      if (consent != null ||
          styleRaw != null ||
          parsedLevel != null ||
          parsedCoachMode != null) {
        state = state.copyWith(
          experienceLevel: parsedLevel ?? state.experienceLevel,
          coachMode: parsedCoachMode ?? state.coachMode,
          mapTilesConsentGranted: consent ?? state.mapTilesConsentGranted,
          preferredMapStyle: styleRaw != null
              ? MapTileStyle.fromCode(styleRaw)
              : state.preferredMapStyle,
        );
        if (parsedCoachMode != null) {
          ref.read(coachGlobalModeProvider.notifier).state = parsedCoachMode;
        }
      }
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
    // Aktualisiert Erfahrungsstufe lokal und in Firestore
    state = state.copyWith(experienceLevel: level);
    _persistSetting(
      {'experienceLevel': level.name},
      profilePatch: {'experienceLevel': level.name.toUpperCase()},
    );
  }

  /// Ändert den globalen Coach-Ansichtsmodus ([CoachGlobalMode.simpleDownload] vs.
  /// [CoachGlobalMode.fullAnalysis]), synchronisiert `coachGlobalModeProvider`
  /// und persistiert den Modus in Firestore (`settings.coachMode` & `profile.coachMode`).
  ///
  /// [mode]: Gewählter [CoachGlobalMode].
  void setCoachMode(CoachGlobalMode mode) {
    state = state.copyWith(coachMode: mode);
    ref.read(coachGlobalModeProvider.notifier).state = mode;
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
    // Bei erneuter Aktivierung nach Widerruf standardmäßig die helle Topografie-Karte anbieten
    final nextStyle = granted &&
            state.preferredMapStyle == MapTileStyle.minimalOffline
        ? MapTileStyle.topography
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
