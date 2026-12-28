# PHASE 03 — Sportwissenschaftliche Wahrheit & „Keine Blackbox“ (P0)

**Gate-In:** Freigabe von Phase 02 (`phase-a2-cost-done`).
**Ziel:** Alle methodischen Widersprüche, Fake-Zahlen und PMC-/PR-Rechenfehler aus `03_Deep_Research_und_Sportwissenschaft.md` beseitigen; Server-TS und Client-Dart 100 % über gemeinsame Testvektoren synchronisieren.
**Out of Scope:** V2.1-Features (90–180d-P95-TRIMP-Anker, GAP/TRIMPexp-PMC-Fallback), V3.0-Health-Umbau (`strain.ts`), optisches UI-Redesign (Phase 5).

## Regeln
- **Server-TS ist autoritativ.** Keine geschützten Drittmarken (`TSS®`, `IF®`, `NP®`, `Whoop Strain`) neu einführen, kein GPL-Code (GoldenCheetah).
- Wo Messwerte fehlen, zeigt ORBIT einen **ehrlichen Leerzustand / Hinweis** — niemals ausgedachte Defaults.

## Aufgaben & Atomare Commits

### Block 3.1 — Eine kanonische HF-Zonentabelle & VDOT-Lücken schließen
- Vereinheitliche die 5 widersprüchlichen HF-Zonentabellen auf **eine einzige kanonische Definition** über:
  - `functions/src/metrics/zones.ts` (autoritativ)
  - `zone_calculator.dart`, `v2_activity_analytics.dart`, `v2_lap_blocks_card.dart`, `workout_block_extractor.dart`, `training_zones_model.dart` (per Live-Suche alle weiteren Zonen-Dateien prüfen!)
- Schließe die VDOT-Lücken (`88–95 %` und `100–105 %`) und prüfe den `1 km`-Sonderfall sauber.
- Synchronisiere `testvectors/*.json` zwischen TS und Dart. Dokumentiere geänderte Erwartungswerte knapp (für die spätere sportwissenschaftliche Experten-Abnahme).
- **Pflicht-Test:** Paritäts-Tests in TS und Dart bestehen gegen identische `testvectors/*.json` ohne Rundungs- oder Grenzlücken.
- **Commit:** `fix(metrics): unify canonical hr zones and close vdot gaps`

### Block 3.2 — Alle Fake-Zahlen & ungekapselten V3-Teaser entfernen
- Entferne alle hartcodierten Dummy-/Fake-Messwerte:
  - `recompute.ts`: Fake-NP (`avgWatts * 1.05`) entfernen → echte 30s-Rolling-4th-Power oder `null`/ehrlicher Fallback.
  - `lib/features/analysis/screens/analysis_tab_screen.dart` & `lib/features/activities/screens/activity_cockpit_screen.dart`: Hartcodierte `cpWatts: 280`, `wPrimeKj: 20.4`, `pMaxWatts: 980` entfernen → echte Nutzer-/Diagnostikdaten oder ehrlicher Empty-State mit CTA zur Diagnostik.
  - `activity_detail_screen.dart`: Mock-TSS `45` entfernen.
  - `three_rings_hero_card.dart`: Default-Scores & V3-Launcher strikt hinter `isV3Enabled` kapseln.
- **Pflicht-Guard:** Live-`grep` über `lib/` und `functions/src/` liefert **0 Treffer** für `cpWatts: 280`, `wPrimeKj: 20.4`, `pMaxWatts: 980`, `* 1.05` Fake-NP und Mock-TSS `45`.
- **Commit:** `fix(metrics): remove hardcoded fake metrics and gate v3 teaser`

### Block 3.3 — TSB-Off-by-one, Coach-Ampel, Watt-Pausen & PR-Push-Bug
- `functions/src/metrics/activityTrigger.ts`:
  - TSB-Off-by-one korrigieren (`TSB_heute = CTL_gestern - ATL_gestern`).
  - `NO_HR` / fehlende Last nicht als `0`-Trainingstag in den PMC verfälschen, wenn echte Aktivität ohne Sensor vorliegt (sauber markieren/behandeln).
  - PR-Push-Bug (`bestWatt` nahm fälschlich NP statt Peak-/Intervall-Leistung, ca. Zeile 185) beheben.
- `functions/src/dashboard.ts`: Coach-Form-Ampel auf exakt dieselbe `FormCalculator`-Logik (`TSB`/`CTL`) umstellen wie im Athleten-Screen.
- `functions/src/import/activityParser.ts`: Pausen-Records ohne Leistung als `null` behandeln, nicht als `0 W` in Durchschnittswerte einrechnen (wo nicht explizit Zero-Inclusion gefordert).
- **Pflicht-Tests:** Unit-Tests für TSB-Zeitversatz, Coach-vs-Athlet-Ampel-Identität, Pausen-`null`-Handling und korrekten `bestWatt`-PR.
- **Commit:** `fix(metrics): fix tsb off-by-one coach form parity pause watts and pr bug`

### Block 3.4 — Schwellen an `V2LapBlocksCard` durchreichen
- `v2_activity_detail_cockpit_screen.dart`: Echte `ftpWatts` / `lthrBpm` / Pace-Schwelle an `V2LapBlocksCard` übergeben.
- `v2_lap_blocks_card.dart`: Künstliche Min-Max-Pace-Zonenfärbung (Fake-Z1–Z5) entfernen; fehlen Schwellenwerte, Runden neutral darstellen statt falsche Zonen zu raten.
- **Pflicht-Test:** Widget-Tests für `V2LapBlocksCard` mit gesetzten Schwellen vs. ohne Schwellen (neutral).
- **Commit:** `fix(metrics): pass real thresholds to lap blocks and drop fake zone colors`

## Verifikation (Definition of Done)
- [ ] `npm run build` + `npm run lint` + `npm test` grün.
- [ ] `flutter analyze` (`0/0/0`) + `flutter test` grün.
- [ ] Fake-Wert-`grep` liefert `0` Treffer.
- [ ] Tag setzen: `git tag phase-a3-metrics-done`.
- [ ] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht (inkl. kurzer Liste geänderter Testvektoren für die Experten-Abnahme) aus und **stoppe**. Warte auf meine Freigabe für `PHASE_04_RECHT_UND_DSGVO_P0.md`.
