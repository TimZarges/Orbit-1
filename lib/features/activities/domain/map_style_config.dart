/// Datei-Header: `lib/features/activities/domain/map_style_config.dart`
/// Zweck: EU-/DSGVO-konforme Dual-Provider-Kartenkonfiguration für `V2GpxTrackCard`
/// auf Strava-Outdoor-Niveau (Retina `@2x`, Light & Dark Mode, explizit OHNE
/// Satelliten-/Hybrid-Modus und OHNE US-Tracking-Telemetrie).
/// Architektur-Einordnung: Domain-Konfigurationsschicht (`lib/features/activities/domain/`),
/// trennt Kachel-URLs, Retina-Flags und transparente Quellen-Attribution sauber vom Widget.
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../settings/models/app_settings.dart';

/// Optionaler Compile-Time-API-Key für MapTiler (EU/Schweiz, Zero-Telemetry):
/// `--dart-define=MAPTILER_API_KEY=...`. Ist er leer, greift der kostenlose
/// Qualitäts-Fallback (CARTO Voyager / Dark Matter `@2x` + OpenTopoMap).
const String kMapTilerApiKeyFromEnv = String.fromEnvironment(
  'MAPTILER_API_KEY',
  defaultValue: '',
);

/// Unveränderliche Spezifikation für einen aktiven Karten-Kachellayer.
class ResolvedMapTileSpec {
  /// URL-Template für `flutter_map` (`TileLayer.urlTemplate`).
  final String urlTemplate;

  /// Fallback-URL bei temporärem Kachel-Ausfall.
  final String fallbackUrl;

  /// Aktiviert HiDPI-/Retina-Rendering (`@2x` 512-px-Kacheln) auf scharfen Displays.
  final bool retinaMode;

  /// Maximaler nativer Zoom-Level des Kachel-Anbieters.
  final int maxNativeZoom;

  /// Ruhige Hintergrundfarbe während Kacheln nachgeladen werden.
  final Color backgroundColor;

  /// Liste der tatsächlich aktiven Datenquellen für den Info-Dialog (DE/EN).
  final List<String> attributionSources;

  /// Gibt an, ob MapTiler als aktiver Produktions-Provider verwendet wird.
  final bool usesMapTiler;

  /// Erstellt eine unveränderliche [ResolvedMapTileSpec].
  const ResolvedMapTileSpec({
    required this.urlTemplate,
    required this.fallbackUrl,
    required this.retinaMode,
    required this.maxNativeZoom,
    required this.backgroundColor,
    required this.attributionSources,
    required this.usesMapTiler,
  });
}

/// Zentrale Auflösung für DSGVO-konforme, kontrastoptimierte Outdoor-/Dark-Kartenstile.
///
/// Was: Löst den aktiven [MapTileStyle] abhängig von Light/Dark Mode und optionalem
/// `MAPTILER_API_KEY` auf gestochen scharfe `@2x`-Kacheln (oder `null` für Offline-Minimal) auf.
/// Warum: Garantiert volle Schärfe auf MacBook Retina & Smartphones ohne Satelliten-Modus
/// und ohne harte Abhängigkeit von einem API-Key im lokalen/Beta-Betrieb.
class MapStyleConfig {
  const MapStyleConfig._();

  /// Kostenloser Retina-Light-Fallback: CARTO Voyager `@2x` (ruhige, kontrastarme Outdoor-/Straßenkarte).
  static const String cartoVoyagerRetinaUrl =
      'https://a.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}@2x.png';

  /// Kostenloser Retina-Dark-Fallback: CARTO Dark Matter `@2x` (dunkle Karte mit maximalem Volt-Kontrast).
  static const String cartoDarkMatterRetinaUrl =
      'https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}@2x.png';

  /// Kostenloser Gelände-/Höhenlinien-Fallback: OpenTopoMap.
  static const String openTopoMapUrl =
      'https://tile.opentopomap.org/{z}/{x}/{y}.png';

  /// Prüft, ob ein gültiger MapTiler-API-Key konfiguriert ist.
  static bool hasMapTilerKey({String? apiKeyOverride}) {
    final key = (apiKeyOverride ?? kMapTilerApiKeyFromEnv).trim();
    return key.isNotEmpty;
  }

  /// Liefert die im Stil-Umschalter verfügbaren Modi (explizit KEIN Satellit/Hybrid).
  ///
  /// - Mit `MAPTILER_API_KEY`: `Outdoor` (`lightMap`) und `Minimal` (`minimalOffline`).
  /// - Ohne `MAPTILER_API_KEY`: `Clean` (`lightMap`), `Topo` (`topography`) und `Minimal` (`minimalOffline`).
  static List<MapTileStyle> availableStyles({String? apiKeyOverride}) {
    if (hasMapTilerKey(apiKeyOverride: apiKeyOverride)) {
      return const [
        MapTileStyle.lightMap,
        MapTileStyle.minimalOffline,
      ];
    }
    return const [
      MapTileStyle.lightMap,
      MapTileStyle.topography,
      MapTileStyle.minimalOffline,
    ];
  }

  /// Liefert die kompakte Beschriftung eines Stils für den Karten-Umschalter (DE/EN).
  static String switcherLabel(
    MapTileStyle style, {
    required bool isEn,
    String? apiKeyOverride,
  }) {
    final hasKey = hasMapTilerKey(apiKeyOverride: apiKeyOverride);
    switch (style) {
      case MapTileStyle.lightMap:
        return hasKey ? 'Outdoor' : 'Clean';
      case MapTileStyle.topography:
        return 'Topo';
      case MapTileStyle.minimalOffline:
        return 'Minimal';
    }
  }

  /// Löst den aktiven [MapTileStyle] in eine [ResolvedMapTileSpec] auf.
  ///
  /// Gibt `null` zurück, wenn [style] gleich [MapTileStyle.minimalOffline] ist
  /// (garantiert 0 externe Kachel-Requests vor DSGVO-Opt-in oder im Offline-Modus).
  static ResolvedMapTileSpec? resolve({
    required MapTileStyle style,
    required bool isDark,
    required bool isEn,
    String? apiKeyOverride,
  }) {
    if (style == MapTileStyle.minimalOffline) {
      return null;
    }

    final osmLabel =
        isEn ? '© OpenStreetMap contributors' : '© OpenStreetMap-Mitwirkende';
    final apiKey = (apiKeyOverride ?? kMapTilerApiKeyFromEnv).trim();

    // 1. Produktions-Provider: MapTiler (EU/Schweiz, Zero-Telemetry, @2x Retina)
    if (apiKey.isNotEmpty) {
      final mapId = isDark ? 'streets-v2-dark' : 'outdoor-v2';
      return ResolvedMapTileSpec(
        urlTemplate:
            'https://api.maptiler.com/maps/$mapId/256/{z}/{x}/{y}@2x.png?key=$apiKey',
        fallbackUrl: isDark ? cartoDarkMatterRetinaUrl : cartoVoyagerRetinaUrl,
        retinaMode: true,
        maxNativeZoom: 19,
        backgroundColor:
            isDark ? AppColors.darkBackground : const Color(0xFFECEFE6),
        attributionSources: [
          '© MapTiler',
          osmLabel,
        ],
        usesMapTiler: true,
      );
    }

    // 2. Kostenloser Qualitäts-Fallback: Topo (OpenTopoMap)
    if (style == MapTileStyle.topography) {
      return ResolvedMapTileSpec(
        urlTemplate: openTopoMapUrl,
        fallbackUrl: cartoVoyagerRetinaUrl,
        retinaMode: false,
        maxNativeZoom: 17,
        backgroundColor: const Color(0xFFECEFE6),
        attributionSources: [
          '© OpenTopoMap (CC-BY-SA)',
          osmLabel,
        ],
        usesMapTiler: false,
      );
    }

    // 3. Kostenloser Qualitäts-Fallback (Standard nach Opt-in): CARTO Voyager / Dark Matter @2x
    return ResolvedMapTileSpec(
      urlTemplate: isDark ? cartoDarkMatterRetinaUrl : cartoVoyagerRetinaUrl,
      fallbackUrl: openTopoMapUrl,
      retinaMode: true,
      maxNativeZoom: 19,
      backgroundColor:
          isDark ? AppColors.darkBackground : const Color(0xFFF2F3F0),
      attributionSources: [
        '© CARTO',
        osmLabel,
      ],
      usesMapTiler: false,
    );
  }
}
