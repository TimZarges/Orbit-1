# ORBIT Härtungs- & Refactoring-Runbook (Master-Orchestrator)

Verbindlicher Ausführungs-Leitfaden für den Google-Antigravity-Agenten.
Arbeite strikt nach `AGENTS.md`, `.agents/skills/orbit-advisory-board/SKILL.md` (inkl. `references/00`–`05`) und `docs/design/COLOR_SYSTEM_V1.md`.

## Unverhandelbare Global-Regeln

1. **Ein-Phasen-Prinzip & zwingender STOP:** Bearbeite pro Auftrag **ausschließlich die aktuell freigegebene Phase**. Starte **niemals** eigenmächtig mit der nächsten Phase. Nach dem Phasen-Abschlussbericht wartest du auf meine explizite Freigabe (z. B. *„Phase X abgenommen, weiter mit Phase Y“*) oder auf Zwischenkorrekturen.
2. **Branch- & Produktionsschutz:**
   - Arbeite für Phasen `00` bis `05C` auf dem Branch `fix/phase-a-hardening` (erstellt ab `main`).
   - Fasse `release/v1.0.0` und das Live-Firebase-Projekt `orbit-app-mvp` **niemals** an.
   - **Kein** `firebase deploy`, **kein** `git push --force`, **kein** ungefragter Merge in `main`.
3. **Atomare Commits:** Jeder logische Aufgabenblock innerhalb einer Phase wird erst nach grünem Testlauf mit einer klaren Conventional-Commit-Nachricht (`fix(security): ...`, `perf(functions): ...`, `fix(metrics): ...`, `fix(legal): ...`, `feat(brand): ...`, `fix(ui): ...`) committed.
4. **Live-Code vor Doku:** Zeilennummern und Trefferzahlen aus dem Audit (Stand `df6dfce`) sind Orientierung. Prüfe vor jedem Edit immer den realen aktuellen Code per Suche.
5. **Ehrliche Verifikation:** Melde nur echte Kommando-Ausgaben und gemessene Vorher→Nachher-Zahlen. Keine geschätzten oder angenommenen Testergebnisse.

## Phasen-Reihenfolge & Gates

| # | Datei | Inhalt | Abschluss-Tag | Status |
|---|---|---|---|---|
| 00 | `PHASE_00_BASELINE_UND_GIT.md` | Branch, Backup-Tag, grüne Baseline | `pre-phase-a-hardening` | [x] |
| 01 | `PHASE_01_SECURITY_P0.md` | Webhook-SSRF, Rules, Storage-IDOR, DoS, Header | `phase-a1-security-done` | [x] |
| 02 | `PHASE_02_KOSTEN_UND_STABILITAET_P0.md` | O(N²)-Fix, doppelte Trigger, Stream-Limits, Bulk/Cron | `phase-a2-cost-done` | [x] |
| 03 | `PHASE_03_SPORTWISSENSCHAFT_P0.md` | Kanonische HF/VDOT-Zonen, alle Fake-Werte weg, TSB/PR | `phase-a3-metrics-done` | [x] |
| 04 | `PHASE_04_RECHT_UND_DSGVO_P0.md` | Impressum, Datenschutz, Art. 17/20, HTML-Duplikate | `phase-a4-legal-done` | [x] |
| 05A | `PHASE_05A_BRAND_KIT_SVG_INTER_UND_CHART_FIX.md` | SVG-Brand-Kit, Icons, `Inter` lokal, `WorkoutProfileChart` | `phase-a5a-brand-done` | [x] |
| 05B | `PHASE_05B_UI_UX_P0_KONTRAST_TOKENS_UND_TONALITAET.md` | `#A15C00`, Volt-Brüche, 3 Radii, `>= 11.5 pt`, `1280 px`, Profil | `phase-a5b-ui-done` | [x] |
| 05C | `PHASE_05C_WEBSEITE_UND_HELP_P0.md` | `public/index.html` (Option A+), `.webp`-Hero, `help.html` | `phase-a5c-web-done` | [x] |
| 06 | `PHASE_06_V2_1_POST_LAUNCH.md` | Erst nach V2.0.0-Launch: UI P1, FCM, Newsletter, Cleanup, Metriken & Verfügbarkeit V2 (6.1–6.6) | Feature-Branches | [ ] |

## Meilenstein — März 2027: Production Gate & Marketing-Start

Verbindliche Reihenfolge nach dem V2.0.0-Closed-Test-Deploy (`docs/execution/GO_LIVE_V2_CHECKLIST.md`):

1. **Langzeittest & ausgewählte V2.1-Updates (Jan–Feb 2027):** Realer Dauerbetrieb im Testkreis und priorisierte V2.1-Tracks aus `PHASE_06_V2_1_POST_LAUNCH.md`.
2. **18 `TODO(LEGAL_BEFORE_DEPLOY)`-Stellen final ausfüllen & Hosting deployen (spätestens Anfang März 2027):** Finale GmbH-/Anbieterdaten in `public/imprint.html`, `public/privacy.html` und `lib/core/config/contact_config.dart` eintragen und Hosting deployen.
3. **2. Test-Account & Garmin Production Approval:** Zweiten Test-Account durch OAuth-2.0-Flow + Sync + Disconnect schicken, **Garmin Production Approval** beantragen und nach Freigabe neue Production Client ID / Secret im GCP Secret Manager tauschen.
4. **Marketing-Start & *Pioneer Club*-Rollout:** Direkt nach erteiltem Garmin Production Approval starten.

## Pflicht-Format für jeden Phasen-Abschlussbericht

Gib am Ende **jeder** Phase exakt diese 5 Abschnitte aus und **stoppe danach**:

1. **Abgehakte Aufgaben & Commits:** Commit-Hashes + Kurzbeschreibung.
2. **Testergebnisse (echte Ausgaben):** `flutter analyze`, `flutter test`, `npm run build/lint/test`, plus phasen-spezifische Guards.
3. **Vorher → Nachher Messwerte:** Konkrete Zahlen (z. B. Treffer, Read/Write-Counts, offene Blocker).
4. **Abweichungen / Offene Punkte / Manuelle Prüf-Checkliste für mich:** Was ich lokal im Browser/Emulator kurz anschauen soll.
5. **STOP-Bestätigung:** Gesetzter Git-Tag + Frage: *„Soll ich noch etwas in dieser Phase nachbessern, oder gibst du die nächste Phase (`PHASE_XX_...md`) frei?“*
