/// Datei-Header: `lib/features/profile/services/location_helper.dart`
/// Zweck: Plattformübergreifender Einstiegspunkt für die optionale, nutzerinitiierte
/// Standort-Ortung (Web Geolocation API auf Web, sicherer Fallback auf Mobile/Tests).
/// Architektur-Einordnung: Service-Schicht (`lib/features/profile/services/`).
library;

import 'location_helper_stub.dart'
    if (dart.library.js_interop) 'location_helper_web.dart' as impl;

/// Ergebnis einer einmaligen, vom Nutzer aktiv ausgelösten Standort-Abfrage.
class DetectedLocation {
  /// Geografische Breite in Dezimalgrad.
  final double lat;

  /// Geografische Länge in Dezimalgrad.
  final double lng;

  /// Erstellt eine [DetectedLocation].
  const DetectedLocation({required this.lat, required this.lng});
}

/// Fragt einmalig den aktuellen Standort ab (nur auf expliziten Klick des Nutzers).
/// Gibt `null` zurück, wenn die Ortung abgelehnt wurde oder auf der Plattform nicht verfügbar ist.
Future<DetectedLocation?> detectCurrentLocation() =>
    impl.detectCurrentLocationImpl();
