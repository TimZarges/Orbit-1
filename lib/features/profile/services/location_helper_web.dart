/// Datei-Header: `lib/features/profile/services/location_helper_web.dart`
/// Zweck: Web-Implementierung der nutzerinitiierten Standort-Ortung über `navigator.geolocation`.
/// Architektur-Einordnung: Plattform-Adapter (`lib/features/profile/services/`).
library;

import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'location_helper.dart';

/// Fragt im Browser einmalig `navigator.geolocation.getCurrentPosition` ab (Timeout 10s).
/// Wird ausschließlich nach explizitem Klick des Nutzers aufgerufen (DSGVO-Opt-in).
Future<DetectedLocation?> detectCurrentLocationImpl() async {
  final completer = Completer<DetectedLocation?>();
  try {
    final geolocation = web.window.navigator.geolocation;
    geolocation.getCurrentPosition(
      ((web.GeolocationPosition pos) {
        if (!completer.isCompleted) {
          completer.complete(
            DetectedLocation(
              lat: pos.coords.latitude.toDouble(),
              lng: pos.coords.longitude.toDouble(),
            ),
          );
        }
      }).toJS,
      ((web.GeolocationPositionError _) {
        if (!completer.isCompleted) completer.complete(null);
      }).toJS,
      web.PositionOptions(
        enableHighAccuracy: false,
        timeout: 10000,
        maximumAge: 300000,
      ),
    );
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future.timeout(
    const Duration(seconds: 12),
    onTimeout: () => null,
  );
}
