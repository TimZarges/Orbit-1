/// Datei-Header: `lib/core/config/feature_flags.dart`
/// Zweck: Zentrale, sprechende Feature-Flags für schrittweise Release-Freischaltungen
/// (z. B. V3/V4-Kalender-Import/-Export).
/// Architektur-Einordnung: Core-Konfigurationsschicht (`lib/core/config/`).
library;

/// Zentrale Feature-Flags für die ORBIT-Applikation.
///
/// Was: Steuert das gezielte Ein- und Ausblenden noch nicht für V2.0.0 freigegebener
/// Komfortfunktionen im UI, während die zugehörigen Services und Tests vollständig
/// erhalten bleiben.
/// Warum: Ermöglicht ein fokussiertes, aufgeräumtes V2.0.0-Release und direkte
/// Reaktivierung für V3/V4 über einen einzigen zentralen Schalter.
class FeatureFlags {
  /// Privater Konstruktor zur Verhinderung direkter Instanziierung.
  const FeatureFlags._();

  /// Steuert UI-Buttons und Menüpunkte für Kalender-Upload/-Download
  /// (`.ics`-Import, `.ics`-Export, Google-Kalender-Export).
  ///
  /// Für ORBIT V2.0.0 bewusst auf `false` gesetzt; wird für V3/V4 reaktiviert.
  static const bool enableCalendarTransfer = false;
}
