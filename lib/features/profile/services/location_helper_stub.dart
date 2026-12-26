/// Datei-Header: `lib/features/profile/services/location_helper_stub.dart`
/// Zweck: Nicht-Web-Stub für [detectCurrentLocation] (Mobile/Tests ohne Browser-Geolocation).
library;

import 'location_helper.dart';

/// Fallback-Implementierung ohne Browser-Geolocation (gibt `null` zurück, damit die
/// manuelle Orts-Eingabe ohne Fehler genutzt werden kann).
Future<DetectedLocation?> detectCurrentLocationImpl() async => null;
