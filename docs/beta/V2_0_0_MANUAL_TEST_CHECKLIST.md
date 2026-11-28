# ORBIT Version 2.0.0 — Detaillierte Manuelle Test-Checkliste (Phasen 2.1–2.6)

> **Zweck:** Praxisnahe Schritt-für-Schritt-Prüfliste für den strukturierten End-to-End-Test auf deinem **Google Pixel 10 Pro (`ORBIT Dev`)** und in **Safari (`localhost:8085`)** gegen die lokale Firebase Emulator Suite.  
> **Produktionsschutz:** Deine Live-App (`app.orbit.training`, V1.0.3) und das Live-Projekt `orbit-app-mvp` bleiben zu 100 % unberührt.

---

## 0. Voraussetzungen, Test-Zugänge & Seed-Daten

| Rolle | Gerät / Browser | Paket / URL | E-Mail (Auto-Login aktiv) | Passwort |
|---|---|---|---|---|
| **Athlet** | Google Pixel 10 Pro (`58251FDCR00EQ2`) | **`ORBIT Dev`** (`app.orbit.training.dev`) | `athlet.dev@orbit-test.local` | `OrbitDev2026!` |
| **Coach** | Bestehender **Safari** (Mac) | `http://localhost:8085/` | `coach.dev@orbit-test.local` | `OrbitDev2026!` |

### Vorab-Check (lokale Testumgebung)
- [ ] **Bestanden** / [ ] **Fehler** — **V0.1 Emulator & Seed:** Auf dem Handy öffnet **`ORBIT Dev`** automatisch als **Lukas Testathlet** (ohne Login-Wand); in Safari öffnet `http://localhost:8085/` automatisch als **Katrin Testcoach**.  
  *Notiz:* _________________________________________________
- [ ] **Bestanden** / [ ] **Fehler** — **V0.2 Seed-Daten vorhanden:** Im Athleten-Kalender sind 4 Beispiel-Aktivitäten vorhanden (`Schwellen-Intervalle Rad (3×10 min)`, `Tempolauf mit Endbeschleunigung (10s-Peak)`, `Grundlagenlauf (mit Puls-Lücken > 5 %)`, `Laufband ohne Pulsgurt (NO_HR · ohne Höhe)`) sowie 3 geplante Einheiten (inkl. heute).  
  *Notiz:* _________________________________________________

---

## 1. Phase 2.1 — Profil Fortgeschritten & Datenqualität

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **2.1.1** | **Athlet [Handy]** | Avatar oben rechts → **Profil** | „Profil Fortgeschritten“ zeigt Ruhepuls (`46`), HFmax (`192`, Quelle `PROFILE`), LTHR (`172` + Messdatum `18.10.26`), Lauf-Schwelle (`4:10 /km`), Schwimm-CSS (`1:32 /100m`), FTP (`290 W` + `20.10.26`) und Bestleistungen (`5 km`, `10 km` = `Gerät`, `Halbmarathon` = `ORBIT berechnet`). Datumsformat überall `dd.mm.yy`. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.1.2** | **Athlet [Handy]** | **Profil** → Feld „Ruhepuls“ & „FTP“ komplett leeren → **Speichern** | **Datensparsamkeit (Randfall):** Leere Eingaben werden ohne Zwang akzeptiert und gespeichert; keine Fehlermeldung wegen Pflichtfeldern. Danach Werte wieder auf `46` / `290` setzen. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.1.3** | **Athlet [Handy]** | **Profil** → Ungültige Werte testen: Ruhepuls `200` (> HFmax `192`) oder LTHR `210` (> HFmax) → **Speichern** | **Randfall Plausibilität:** Klare, verständliche Validierungs-Fehlermeldung direkt am Feld; Speichern wird blockiert. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.1.4** | **Athlet [Handy]** | **Profil** → HFmax-Quelle auf **10s-Messwert (`MEASURED_10S`)** umstellen + neue PR (`1 km`, Quelle `Gerät` vs. `Berechnet`) eintragen → **Speichern** → App neu laden | Quelle und PR bleiben nach Neustart erhalten; Quellen-Badges (`Gerät` vs. `ORBIT berechnet`) klar lesbar. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.1.5** | **Athlet [Handy]** | **Kalender → Liste** → `Grundlagenlauf (mit Puls-Lücken > 5 %)` öffnen | Gelb/Amber-Datenqualitäts-Banner weist ehrlich auf **> 5 % fehlende Pulswerte (`10,0 %`)** hin; Bewegungszeit (`50:00`) vs. Gesamtzeit (`52:00`) getrennt sichtbar. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.1.6** | **Athlet [Handy]** | **Kalender → Liste** → `Laufband ohne Pulsgurt (NO_HR · ohne Höhe)` öffnen | **Randfall `NO_HR`:** Zeigt eindeutig **„ohne Puls“** — **NIEMALS** Belastung `0`! GAP-Feld bleibt ehrlich leer/ausgeblendet, da keine Höhendaten vorliegen. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 2. Phase 2.2 — Leistungsdiagnostik & Trainingszonen

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **2.2.1** | **Athlet [Handy]** | Avatar oben rechts → **Leistungsdiagnostik & Zonen** (oder aus Profil) | 4 Bereiche sauber sichtbar: **Herzfrequenz (Z1–Z5)**, **Lauf-Pace (VDOT)**, **Rad-Leistung (Coggan Z1–Z7)** und **3-Zonen-Modell (LIT / MIT / HIT)**. Alle Zonenfarben unabhängig von Navy/Volt (`COLOR_SYSTEM_V1`). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.2.2** | **Athlet [Handy]** | Tab **Herzfrequenz** prüfen | Anker ist **LTHR (`172 bpm`)** (Priorität vor `% HFmax`), kein blindes `220 − Alter`. **10s-Max-Plausibilität** (`188 bpm` vs. Profil `192 bpm`) wird sauber bewertet. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.2.3** | **Athlet [Handy]** | Tab **Lauf-Pace** → Bestzeiten prüfen | Aktuelle `5 km`/`10 km`-PR aus `2026` berechnet Daniels-VDOT. **Randfall > 18 Monate:** Wenn nur der alte Halbmarathon (`14.04.24`, > 18 Monate) hinterlegt ist, erscheint die ehrliche Veraltungs-Warnung (`> 18 Monate`). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.2.4** | **Athlet [Handy]** | Tab **Herzfrequenz** oder **Rad-Leistung** → Stift-Icon bei einer Zone antippen | **Randfall invertierte Grenzen:** Untergrenze `180`, Obergrenze `140` eingeben → Fehler **„Muss ≥ Untergrenze sein“**. Danach gültige Werte speichern → Banner **„Manuell angepasst“** mit Datum `dd.mm.yy` erscheint. Über **„Neu berechnen“** wieder zurücksetzen. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **2.2.5** | **Coach [Web]** | Safari → Tab **Athleten** → **Lukas Testathlet** → **Leistungsdiagnostik & Zonen** öffnen → Zone leicht anpassen & speichern | Coach sieht dieselben Zonen/Schwellen, kann anpassen, und das Banner zeigt `(Coach)` + Datum. Auf dem Handy erscheinen die aktualisierten Zonen nach kurzem Refresh. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 3. Phase 2.3 — History Garmin Sync & Bulk-Upload (300+)

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **3.1** | **Athlet [Handy]** | **Heute** (oder Profil) → **Bulk-Import / Garmin History** öffnen | Beide Karten (Bulk-Datei-Upload & Garmin-Historie) im Clean Professional Design (Hell = Navy, Dunkel = Volt, kein Volt auf Hell). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **3.2** | **Athlet [Handy]** | **Garmin History Sync** → Zeitraum wählen (z. B. 90 oder 365 Tage) → **Historie abrufen** | **Emulator-Simulation:** Zeigt die **30-Tage-Fenster**, simuliert den Lauf sauber ohne Live-Garmin-API-Aufruf (`SIMULATED_COMPLETED`) und zeigt klare Statusmeldung ohne Absturz. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **3.3** | **Athlet [Handy]** | **Bulk-Upload** → mehrere `.fit`/`.fit.gz`-Dateien wählen (inkl. 1 Duplikat & 1 ungültiger Datei wie `.txt`/`.jpg`) → starten | Chunked Fortschrittsbalken läuft flüssig; gültige Dateien importiert, Duplikat als **Duplikat** gezählt, ungültige Datei mit sauberer Fehlermeldung abgewiesen (kein Crash). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **3.4** | **Athlet [Handy]** | **Bulk-Upload** → größere Dateiauswahl starten → während des Laufs **Abbrechen** tippen | **Randfall Abbruch:** Upload stoppt sauber nach laufendem Chunk, Zustand wechselt auf `Abgebrochen` (`CANCELLED`), bereits importierte Einheiten bleiben erhalten. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 4. Phase 2.4 — Training Details & 1-Hz-Cockpit

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **4.1** | **Athlet [Handy]** & **Coach [Web]** | **Kalender** → `Schwellen-Intervalle Rad (3×10 min)` öffnen | Cockpit lädt 1-Hz-Stream; zeigt `dd.mm.yy • 24h`, Bewegungs- vs. Gesamtzeit, **TRIMPexp** (ungedeckelt > 100 möglich), 1-Hz-Telemetrie-Charts (Puls, Leistung, Pace, Höhe, Kadenz umschaltbar) ohne Ruckeln. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **4.2** | **Athlet [Handy]** | Im Cockpit auf eine Kennzahl-Karte tippen (z. B. **ORBIT Belastung / TRIMPexp**, **Pace / GAP**, **Puls**, **Zonen**) | **„Keine Blackbox“:** Rechenweg klappt direkt inline auf mit Formel, konkreten Eingabewerten, Quellen-Badge (**Gerät** vs. **ORBIT berechnet**) und verständlicher Erklärung. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **4.3** | **Athlet [Handy]** | `Tempolauf mit Endbeschleunigung (10s-Peak)` öffnen | **Minetti-2002-GAP** wird berechnet & im Pace/GAP-Chart als Überlagerung gezeichnet; **PR-Gleitfenster** (verstrichene Zeit) zeigt erkannte Distanz-Bestleistungen; **GPX-Strecke** leuchtet in **Logo-Volt (`#CDFB17`)** auf ruhigem Dunkel-Canvas (externe Kartenkacheln erst nach DSGVO-Opt-in!). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **4.4** | **Athlet [Handy]** | Im Cockpit bis zum **2D-RPE-Quadranten** scrollen → Punkt setzen/ziehen → **Speichern** | Wert (`Anstrengung 1–10` / `Gefühl 1–10`) wird gespeichert und bleibt nach Schließen/Wiederöffnen erhalten. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **4.5** | **Coach [Web]** | Safari → dieselbe Aktivität öffnen → **2D-RPE-Quadrant** prüfen | Coach sieht die gespeicherte Athleten-Bewertung im **Read-Only-Modus** („Coach-Ansicht“), kann den RPE-Wert des Athleten nicht überschreiben. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 5. Phase 2.5 — Datenbank, Workout-Builder & Planung

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **5.1** | **Coach [Web]** | Safari → Tab **Bibliothek** (`Trainings-Datenbank`) | Zeigt die 3 geseedeten Vorlagen (Rad, Lauf, Schwimmen) mit proportionalem **Z1–Z7-Balkenprofil** und **Verpflegungshinweis** (z. B. `70 g KH/h · 750 ml/h`). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **5.2** | **Coach [Web]** | Suchfeld tippen (`Gel` oder `Schwelle`), Sportart-Filter (`Lauf`) und **Favoriten**-Chip testen | Sofortige, flüssige In-Memory-Filterung (inkl. Suche nach Verpflegungsnotizen wie `Gel` / `Iso`) ohne Lade-Flackern. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **5.3** | **Coach [Web]** | Vorlage **Duplizieren** → danach Duplikat **Löschen** (mit Bestätigungsdialog) | Kopie erscheint mit ` (Kopie)` in der Liste; Löschen fragt sauber nach und entfernt nur die Kopie. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **5.4** | **Coach [Web]** | **Neues Workout** (FAB) → Blöcke/Wiederholungen im **Block-Stepper-Sheet** anpassen + Verpflegung (`80 g KH/h`, `700 ml/h`, Notiz) eintragen → **Speichern** | Proportionale Z1–Z7-Vorschau aktualisiert sich live; **wichtig im Light Mode:** Im Block-Stepper-Sheet KEIN Neon-Volt, sondern sauberes Logo-Navy `#001F47` & lesbare helle Flächen! | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **5.5** | **Coach [Web]** → **Athlet [Handy]** | **Zusammenspiel:** Coach wählt Vorlage → **Planen** → **Lukas Testathlet** + heutiges/morgiges Datum → **Einplanen** | Coach-SnackBar zeigt Datum im Format `dd.mm.yy`. Auf dem **Pixel 10 Pro** erscheint das Workout direkt auf **Heute** (sofern heute) sowie im **Kalender** inkl. Z1–Z7-Profil & Verpflegung; Athlet erhält eine `WORKOUT_PLANNED`-Mitteilung. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 6. Phase 2.6 — 1:1 Chat, Kommentare (+ Einheit im Chat) & Mitteilungen

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **6.1** | **Athlet [Handy]** & **Coach [Web]** | AppBar → **1:1 Chat-Symbol** (sowohl auf **Heute/Athleten** als auch im **Kalender**-Tab!) → Chat öffnen | Zeigt die 4 geseedeten Nachrichten inkl. eingebetteter **Aktivitäts-Karte** (`Schwellen-Intervalle Rad`) und **geplanter Einheits-Karte** (`Schwellen-Intervalle 3×10 min`), Zeitstempel `dd.mm.yy • 24h`, kein `PERMISSION_DENIED`. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **6.2** | **Athlet [Handy]** → **Coach [Web]** | **Zusammenspiel:** Athlet sendet Textnachricht + hängt über **(+)** eine absolvierte Aktivität oder geplante Einheit an | Nachricht + Einheits-Karte erscheinen in Echtzeit in Safari beim Coach; Coach-Mitteilungsglocke erhöht Ungelesen-Badge. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **6.3** | **Coach [Web]** & **Athlet [Handy]** | Im Chat auf die eingebettete **Aktivitäts-Karte** tippen → zurück → auf **geplante Einheits-Karte** tippen | Tipp auf Aktivitäts-Karte öffnet direkt `V2ActivityDetailCockpitScreen`; Tipp auf geplante Einheit öffnet direkt `WorkoutDetailSheet`. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **6.4** | **Athlet [Handy]** → **Coach [Web]** | **Zusammenspiel:** Athlet öffnet `Schwellen-Intervalle Rad` → scrollt zu **Kommentare zur Einheit** → Kommentar tippen + Haken **„Im Chat teilen“** aktivieren → **Senden** | Kommentar erscheint direkt an der Einheit mit Badge **„Im 1:1-Chat geteilt“** **UND** zeitgleich samt Aktivitäts-Karte im 1:1-Chat + als Mitteilung beim Coach. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **6.5** | **Coach [Web]** | **Kalender** → heutige geplante Einheit öffnen (`WorkoutDetailSheet`) → Kommentar schreiben (mit & ohne „Im Chat teilen“) | Kommentar wird an der geplanten Einheit gespeichert; bei aktiviertem Haken erscheint die geplante Einheits-Karte + Text im 1:1-Chat. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **6.6** | **Athlet [Handy]** & **Coach [Web]** | AppBar → **Mitteilungsglocke** (Badge-Farbe prüfen!) → auf Chat-/PR-/Trainings-Mitteilung tippen → danach **„Alle gelesen“** tippen | Badge zeigt exakte Ungelesen-Anzahl (**Light = Navy `#001F47`**, **Dark = Volt `#CDFB17`**). Tipp auf Mitteilung markiert sie als gelesen und springt direkt zum Ziel (Chat / Aktivität / Kalender). **„Alle gelesen“** setzt Badge auf `0` (verschwindet). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 7. Querschnitts-Prüfung: Hell/Dunkel, DE/EN, `dd.mm.yy` & Datenschutz

| ID | Rolle | Klickpfad | Erwartetes Ergebnis | Status & Notiz |
|---|---|---|---|---|
| **7.1** | **Beide** | Einstellungen → Design von **Hell** auf **Dunkel** und zurück wechseln → alle V2-Screens durchgehen | **Strikt `COLOR_SYSTEM_V1.md`:** Im **Light Mode** Akzent ausschließlich Logo-Navy `#001F47` (**kein Volt** auf Buttons, Badges, Texten oder Dialogen — einzige Ausnahme: GPX-Spur `#CDFB17`!). Im **Dark Mode** Akzent Logo-Volt `#CDFB17` auf ruhigem Dunkel (`#0B0E14` / `#141923`). | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **7.2** | **Beide** | Einstellungen → Sprache auf **English (`EN`)** umschalten → Profil, Diagnostik, Cockpit, Bibliothek, Chat & Mitteilungen prüfen | Alle Kern-Labels, Mitteilungen (`titleEn`/`bodyEn`), Rechenwege und Buttons erscheinen sauber auf Englisch; danach zurück auf **Deutsch (`DE`)**. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **7.3** | **Beide** | Datums- und Zeitangaben in Profil, Zonen, Cockpit, Kalender, Chat & Mitteilungen prüfen | Durchgehend **`dd.mm.yy`** und **`24h`** (`HH:mm`), keine amerikanischen `MM/DD/YYYY`- oder `AM/PM`-Formate. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |
| **7.4** | **Athlet [Handy]** | Datenschutz & Rechtliches öffnen (Settings / Profil) | Klare, verständliche deutsche Sprache ohne Technik-Jargon; **keine** Live-Daten betroffen; `ORBIT` Live-App (`app.orbit.training`) auf dem Handy bleibt vollständig unverändert. | [ ] Bestanden · [ ] Fehler<br>*Notiz:* |

---

## 8. Sammelfeedback nach deinem Testlauf

Nutze einfach dieses Format, wenn du mir dein Feedback zurückgibst:
- **Gefundene Fehler (ID + kurze Beschreibung):**
  1. `ID ...`: ...
- **UX-/Design-Wünsche (ID + Vorschlag):**
  1. `ID ...`: ...
- **Freigabe-Tendenz V2.0.0:** `[ ] Bereit nach Bugfixes` / `[ ] Weitere Runde nötig`
