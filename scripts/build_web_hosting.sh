#!/usr/bin/env bash
# ==============================================================================
# ORBIT — Kanonischer Hosting-Web-Build (DSGVO-konform, lokales CanvasKit)
# Baut Flutter Web mit --no-web-resources-cdn (kein gstatic CanvasKit-CDN) und
# synchronisiert den fertigen Build sauber nach public/app/.
# ==============================================================================
set -euo pipefail

flutter build web \
  --no-web-resources-cdn \
  --no-tree-shake-icons \
  --base-href /app/

rm -rf public/app
mkdir -p public/app
cp -R build/web/* public/app/
rm -f public/app/.last_build_id

echo "✓ ORBIT Web-Build (lokales CanvasKit + lokales Inter) nach public/app/ synchronisiert."
