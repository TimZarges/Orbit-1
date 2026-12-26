/// Datei-Header: `lib/features/calendar/services/ics_download_helper_web.dart`
/// Zweck: Browser-Download einer RFC-5545-`.ics`-Kalenderdatei über `Blob` und `HTMLAnchorElement`.
library;

import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Erzeugt im Browser einen `text/calendar`-Blob und startet den direkten `.ics`-Download.
Future<bool> downloadIcsFileImpl({
  required String filename,
  required String icsContent,
}) async {
  try {
    final blob = web.Blob(
      <JSAny>[icsContent.toJS].toJS,
      web.BlobPropertyBag(type: 'text/calendar;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = filename;
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
    return true;
  } catch (_) {
    return false;
  }
}
