# PHASE 05A — SVG-Brand-Kit (Option A+), App-Icons, `Inter` lokal & `WorkoutProfileChart`-Fix

**Gate-In:** Freigabe von Phase 04 (`phase-a4-legal-done`) und Vorhandensein von `./orbit-brand-kit-v2/` (13 SVGs).
**Ziel:** Das veraltete `300×300 px` `logo.png` sauber durch das Vektor-Brand-Kit ablösen, `Inter` lokal bündeln und die weißen Balken-Artefakte im `WorkoutProfileChart` beheben.
**Out of Scope:** Massen-Refactor der 200+ Volt-/Font-Stellen (Phase 5B), Landingpage-Neubau `public/index.html` (Phase 5C).

## Verbindliche Design-Leitplanken (Option A+)
- **Logo-Farbgesetz:** Die ORBIT-Bildmarke ist **immer Volt (`#CDFB17`) + Weiß (`#FFFFFF`)**. Auf dunklen Flächen (`#0B0E14`, `#141923`, `#001F47`) steht sie frei; auf hellen Flächen (`#FFFFFF`, `#F6F8FB`) steht sie **immer im Deep-Navy-Badge (`#001F47`)** (`orbit-logo-horizontal-light.svg` / `orbit-mark-badge-light.svg`).

## Aufgaben & Atomare Commits

### Block 5A.1 — SVG-Pre-Check, Ablage & `COLOR_SYSTEM_V1.md` aktualisieren
1. **SVG-Kompatibilitätscheck (`flutter_svg`):** Prüfe alle 13 SVGs in `./orbit-brand-kit-v2/` vor dem Kopieren auf problematische Elemente (`<text>`, `<image>`, `<filter>`, `<style>`, Base64). Melde Funde sofort; korrigiere nur triviale Attribute, verändere aber keine Logo-Geometrie ungefragt.
2. Kopiere alle SVGs nach `assets/brand/` und registriere `assets/brand/` in `pubspec.yaml` (ergänze `flutter_svg` sauber, falls noch nicht enthalten).
3. Kopiere die Web-SVGs nach `public/brand/`, `favicon.svg` nach `public/favicon.svg` und `web/favicon.svg` (**NICHT** manuell in `public/app/` editieren — `web/` ist die Flutter-Build-Quelle!).
4. Kopiere `orbit-logo-safezone-spec.svg` nach `docs/design/orbit-logo-safezone-spec.svg`.
5. Aktualisiere `docs/design/COLOR_SYSTEM_V1.md` um das verbindliche Option-A+-Logo-Farbgesetz (Navy-Badge auf Hell), damit Doku und Implementierung nicht widersprechen.
6. Entferne nach erfolgreicher Übernahme den doppelten Import-Ordner `./orbit-brand-kit-v2/` (oder verschiebe ihn nur nach Rückfrage — standardmäßig sauber entfernen, da Dateien in `assets/brand/` liegen).
- **Commit:** `feat(brand): integrate orbit svg brand kit v2 and update color system spec`

### Block 5A.2 — App-Icons, Manifeste & alle `logo.png`-Referenzen modernisieren
1. **Raster-Export aus `orbit-app-icon-1024.svg`** (textfrei, **ohne Alpha-Kanal** für iOS!):
   - Erzeuge mit dem lokal verfügbaren CLI-Tool (`rsvg-convert` / `resvg` / `inkscape` / `sharp` — Tool im Bericht nennen):
     - Alle iOS `AppIcon.appiconset`-PNGs (`20×20` bis `1024×1024`, undurchsichtig/kein Alpha)
     - `web/icons/Icon-192.png`, `web/icons/Icon-512.png`, `web/icons/Icon-maskable-192.png`, `web/icons/Icon-maskable-512.png`, `web/favicon.png`
     - `public/apple-touch-icon.png` (`180×180`), `public/favicon.ico` / `public/favicon.png`
2. **Android Adaptive Icons (wichtig — kein rohes SVG als XML!):**
   - Konvertiere `orbit-android-adaptive-fg.svg` & `orbit-android-adaptive-bg.svg` (66-%-Safe-Zone, `#001F47` Background) entweder sauber zu **Android VectorDrawable XML** (`108×108 dp`) oder rendere sie scharf in alle `mipmap-mdpi` bis `mipmap-xxxhdpi` PNGs (`ic_launcher_foreground.png` / `ic_launcher.png`).
3. **Manifeste & alle aktiven `logo.png`-Referenzen per Live-Suche umstellen:**
   - `web/manifest.json` & `public/manifest.json` auf die neuen Icons umstellen.
   - Flutter (`login_screen.dart` und alle weiteren Live-Treffer): Theme-abhängiges SVG (`orbit-logo-stacked-light.svg` / `orbit-logo-stacked-dark.svg` bzw. horizontal im Header).
   - Statische Web-Seiten (`public/index.html`, `help.html`, `imprint.html`, `privacy.html`, `delete-account.html`, `callback/garmin/index.html`): `<link rel="icon" type="image/svg+xml" href="/favicon.svg">` + `apple-touch-icon.png` + Header-Logo-SVG.
- **Commit:** `feat(brand): regenerate app icons manifests and migrate logo references to svg`

### Block 5A.3 — `Inter` lokal bündeln & `WorkoutProfileChart`-Bugfix
1. **Lokale `Inter`-Schrift (kein CDN):**
   - Bündle `Inter` (Regular 400, Medium 500, SemiBold 600, Bold 700, ExtraBold 800) unter `assets/fonts/inter/` und trage `family: Inter` in `pubspec.yaml` ein.
   - Prüfe `AppTypography`: `FontFeature.tabularFigures()` überall für KPI-, Tabellen- und Chart-Zahlen aktivieren.
2. **P0-Bugfix `WorkoutProfileChart`:**
   - Behebe in `lib/features/workout_builder/widgets/workout_profile_chart.dart` die weißen Rechteck-Artefakte oben in den Zonen-Balken (saubere kontraststarke Labels oder automatisches Ausblenden bei zu schmalen Balken).
- **Pflicht-Tests:** Widget-Test für `WorkoutProfileChart` (Light & Dark, schmale & breite Balken); `flutter build web` ausführen und prüfen, dass `FontManifest.json` `Inter` enthält und `flutter_svg` sauber rendert.
- **Commit:** `fix(ui): bundle local inter font and fix workout profile chart artifacts`

## Verifikation (Definition of Done)
- [x] `flutter analyze` (`0/0/0`) + `flutter test` grün.
- [x] `flutter build web` grün; `Inter` in `FontManifest.json` verifiziert; `logo.png`-Referenzen im produktiven Code = `0`.
- [x] Android-Build-Sanity-Check (`flutter build apk --debug` falls Android SDK lokal vorhanden, sonst Ressourcen-XML-Validierung).
- [x] Tag setzen: `git tag phase-a5a-brand-done`.
- [x] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht aus (inkl. Liste für meinen visuellen Schnellcheck von Logo, Icons, `Inter` & `WorkoutProfileChart` in Light & Dark) und **stoppe**. Warte auf meine Freigabe für `PHASE_05B_UI_UX_P0_KONTRAST_TOKENS_UND_TONALITAET.md`.
