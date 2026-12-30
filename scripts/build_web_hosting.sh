#!/usr/bin/env bash
# ==============================================================================
# ORBIT — Kanonischer Hosting-Web-Build V2 (DSGVO-konform, lokales CanvasKit)
# Baut Flutter Web zwingend mit --dart-define=ENABLE_V2=true sowie
# --no-web-resources-cdn (kein gstatic CanvasKit-CDN), synchronisiert nach
# public/app/ und bricht ab, falls V2 nicht im Bundle kompiliert ist.
# ==============================================================================
set -euo pipefail

flutter build web \
  --dart-define=ENABLE_V2=true \
  --no-web-resources-cdn \
  --no-tree-shake-icons \
  --base-href /app/

rm -rf public/app
mkdir -p public/app
cp -R build/web/* public/app/
rm -f public/app/.last_build_id

# Harter V2-Build-Guard: verhindert versehentliche V1-Auslieferung durch Tree-Shaking
if ! grep -q "v2_activity_detail_cockpit_screen" public/app/main.dart.js; then
  echo "✗ FEHLER: V2-Cockpit fehlt in public/app/main.dart.js! Abbruch (kein V1-Build erlaubt)." >&2
  exit 1
fi
if ! grep -q "reprocessGarminFitStreams" public/app/main.dart.js; then
  echo "✗ FEHLER: V2 Auto-Heal (reprocessGarminFitStreams) fehlt in public/app/main.dart.js! Abbruch." >&2
  exit 1
fi

echo "✓ ORBIT Web-Build V2 (ENABLE_V2=true, lokales CanvasKit + lokales Inter, V2-Guard OK) nach public/app/ synchronisiert."
