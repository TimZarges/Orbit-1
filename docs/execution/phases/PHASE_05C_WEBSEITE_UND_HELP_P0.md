# PHASE 05C — Webseite `public/index.html` (Option A+) & `public/help.html` (P0)

**Gate-In:** Freigabe von Phase 05B (`phase-a5b-ui-done`) — erst nach Abschluss von Phase 4 (Recht) und Phase 5A/5B (SVGs & App-UI).
**Ziel:** Den Stilbruch zwischen Webseite und App schließen, Fake-Mockup (`🐛`), tote CSS-Variablen und falsche Hilfetexte beseitigen (`04_Brand_und_Farbsystem.md`).
**Out of Scope:** Newsletter-Formular/Backend (Phase 6 / V2.1), Store-Grafiken (`1024×500`, `1200×630` — separates Grafik-Asset).

## Aufgaben & Atomare Commits

### Block 5C.1 — Optimierte Hero-Screenshots (`.webp`) & `public/index.html` auf Option A+
1. **Bilder optimieren:** Erstelle aus den aktuellen App-Screenshots (`docs/screenshots/`, idealerweise frische nach Phase 5B) performante `.webp`-Dateien (Ziel: je Datei unter `200 KB`) unter `public/assets/` für ein **Desktop+Mobile Device-Duo**.
2. **`public/index.html` überarbeiten:**
   - Design-System angleichen: flache `1 px`-Karten (`16 px` Radius), `10 px` Buttons/Controls, **0 Drop-Shadows**.
   - Tote CSS-Variable `--brand-volt-hover` entfernen und **alle** Volt-Buttons / Volt-Fokus-Rahmen im Light Mode durch Logo-Navy (`#001F47` / `#003B82`) ersetzen (`var(--accent)` = `#001F47` Light / `#CDFB17` Dark).
   - Header-Logo auf `orbit-logo-horizontal-light.svg` / `-dark.svg` (Navy-Badge auf Hell, frei auf Dunkel).
   - Handcodiertes HTML-Mockup inkl. `🐛`-Emoji komplett löschen und durch eine dunkle `#0B0E14`-Hero-Bühne mit echtem **Desktop+Mobile Device-Duo** (`.webp`, `loading="eager"`, `width`/`height` gegen CLS) ersetzen.
   - Copy von V1.0.0 auf V2.0.0 aktualisieren: 1-Hz-Analyse, DSGVO-Topografie-Karte, Desktop-Workout-Studio, 1:1-Chat mit Einheitskarten; klares 2-Spalten-Bento-Grid (*Für Athleten* vs. *Für Vereinstrainer*).
   - Sämtlichen Juristen-Jargon (`Art. 9 DSGVO`, `Art. 17 DSGVO`, `Art. 6 Abs. 1 ...`) aus den Marketing-Sektionen entfernen — nur sachliche Footer-Links zu `/privacy.html`, `/imprint.html` und `/delete-account.html`.
   - Play-Store-/Beta-Status ehrlich formulieren (keine toten Store-Links).
- **Commit:** `feat(web): align landing page to option a+ design system and real device hero`

### Block 5C.2 — `public/help.html` korrigieren & finaler Phase-A-Gesamt-Check
1. Prüfe `public/help.html`:
   - Falsche Upload-Doku (z. B. alte Angaben um Zeile ~451) und veraltete Versions-/Workflow-Angaben auf realen V2.0.0-Stand korrigieren.
   - Design-Tokens (`16/10 px`, Navy Light / Volt Dark, SVG-Header-Logo) angleichen.
2. **Finaler Phase-A-Gesamt-Build:**
   - `flutter build web` (prüfe, ob Build-Output sauber mit `web/`-Icons und `Inter` in `FontManifest.json` läuft).
   - Hosting-Emulator starten und alle Routen (`/`, `/help.html`, `/imprint.html`, `/privacy.html`, `/delete-account.html`, `/app/`) auf `200 OK`, 0 Konsolen-/CSP-Fehler und responsive Darstellung (`390 px` & `1440 px`) prüfen.
- **Commit:** `fix(web): update help documentation and verify v2 release candidate build`

## Verifikation (Definition of Done)
- [x] `--brand-volt-hover` und `🐛` in `public/index.html` → `0` Treffer.
- [x] `Art. 9 DSGVO` / `Art. 17 DSGVO` / `Datenminimierung` in `public/index.html` & `public/help.html` → `0` Treffer.
- [x] Alle Backend-, Rules- & Flutter-Tests (`flutter analyze`, `flutter test`, `npm test`) komplett grün.
- [x] Tag setzen: `git tag phase-a5c-web-done`.
- [x] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP (Phase-A-Abnahme!)
Gib den **Phase-A-Gesamtabschlussbericht** aus (alle Phasen `00` bis `05C`, offene `TODO(LEGAL_BEFORE_DEPLOY)`-Punkte, noch zu erstellende Store-Grafiken `1024×500` / `1200×630` und Merge-Bereitschaft für `main`) und **stoppe**. Starte **Phase 6** erst nach dem V2.0.0-Launch und meiner ausdrücklichen Freigabe!
