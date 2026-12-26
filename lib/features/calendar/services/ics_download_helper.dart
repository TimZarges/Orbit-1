/// Datei-Header: `lib/features/calendar/services/ics_download_helper.dart`
/// Zweck: Plattformübergreifender Helfer zum Herunterladen einer generierten `.ics`-Datei
/// (Browser-Download im Web, lokale Rückmeldung auf Mobile/Tests).
library;

import 'ics_download_helper_stub.dart'
    if (dart.library.js_interop) 'ics_download_helper_web.dart' as impl;

/// Stößt den Download einer `.ics`-Kalenderdatei an.
/// Gibt `true` zurück, wenn der Browser-Download ausgelöst wurde.
Future<bool> downloadIcsFile({
  required String filename,
  required String icsContent,
}) =>
    impl.downloadIcsFileImpl(filename: filename, icsContent: icsContent);
