# ORBIT V2.0.0 — Go-Live Cutover-Checkliste (`v2.0.0-rc2` → Produktion)

> **Geltungsbereich:** Verbindliche Reihenfolge für den Produktions-Cutover von **ORBIT V2.0.0** auf das Live-Firebase-Projekt `orbit-app-mvp` (`europe-west3`).
> **Voraussetzung:** `main` ist in GitHub Actions 3/3 grün (`flutter-test`, `functions-test`, `emulator-rules-test`), `release/v1.0.0` (`e30bc84`) bleibt als Rollback-Anker unverändert.

---

## Schritt 1: Impressum & Datenschutz — Closed-Test-Stand vs. GmbH-Launch

- **Für den geschlossenen Testkreis & Garmin-OAuth-2.0-Live-Test (ERLEDIGT):** Alle `TODO(LEGAL_BEFORE_DEPLOY)`-Platzhalter wurden bereinigt; als Verantwortlicher steht **Tim Zarges** (Deutschland / EU) in `public/imprint.html`, `public/privacy.html` und `lib/core/config/contact_config.dart`.
- **Zurückgestellt bis zur GmbH-Gründung (vor öffentlichem kommerziellem Launch nachpflegen):**
  - Rechtsform (`GmbH`), ladungsfähige Geschäftsadresse (Straße, Hausnummer, PLZ, Ort), ggf. Telefonnummer, Handelsregister (Registergericht + HRB) sowie USt-IdNr. (§ 27a UStG) in `public/imprint.html`, `public/privacy.html` und `lib/core/config/contact_config.dart` ergänzen.

Verifikation (erwartetes Ergebnis: `0` Treffer):
```bash
./scripts/build_web_hosting.sh
grep -rn "TODO(LEGAL_BEFORE_DEPLOY)" public/ lib/ functions/src/
```

---

## Schritt 2: GCP Secret Manager (`orbit-app-mvp`) konfigurieren

1. Neues kryptografisches Webhook-Secret (`32` Byte Hex) erzeugen (falls nicht bereits lokal vorhanden) und im GCP Secret Manager setzen:
   ```bash
   npx -y firebase-tools@latest functions:secrets:set GARMIN_WEBHOOK_SECRET --project orbit-app-mvp
   ```
2. Bestehende OAuth-2.0-Credentials gegen das Garmin Developer Portal gegenprüfen:
   ```bash
   npx -y firebase-tools@latest functions:secrets:access GARMIN_CONSUMER_KEY --project orbit-app-mvp
   npx -y firebase-tools@latest functions:secrets:access GARMIN_CONSUMER_SECRET --project orbit-app-mvp
   ```
   *(Hinweis: `GARMIN_CONSUMER_KEY` = Client ID, `GARMIN_CONSUMER_SECRET` = Client Secret im Garmin OAuth-2.0-Portal. Niemals Secrets in Git committen oder in Logs ausgeben.)*

---

## Schritt 3: Kontrolliertes `firebase deploy` auf `orbit-app-mvp`

Reihenfolge strikt einhalten (erst Regeln & Indizes, dann Functions, zuletzt Hosting):

```bash
# 1. Firestore- & Storage-Regeln + Indizes (inkl. TTL-Policy auf webhookEvents.expiresAt aktivieren)
npx -y firebase-tools@latest deploy --only firestore:rules,firestore:indexes,storage --project orbit-app-mvp

# 2. Cloud Functions (europe-west3)
npm --prefix functions run build
npx -y firebase-tools@latest deploy --only functions --project orbit-app-mvp

# 3. Firebase Hosting (Landingpage, Rechtstexte, OG-Banner, /app/ mit Split-CSP)
./scripts/build_web_hosting.sh
npx -y firebase-tools@latest deploy --only hosting --project orbit-app-mvp
```

*(Firestore TTL-Policy für `webhookEvents.expiresAt` einmalig per Console oder `gcloud firestore fields ttls update expiresAt --collection-group=webhookEvents --enable-ttl --project=orbit-app-mvp` aktivieren.)*

---

## Schritt 4: Garmin Developer Portal umstellen

Im Garmin Developer Portal (App-Konfiguration `orbit-app-mvp`):
1. **PING-URLs aktualisieren:** An alle aktiven Webhook-Endpunkte (`activities`, `activityFiles`, `deregistrations`, `userPermissionsChange`, `dailies`, `sleeps`) das Secret als Query-Parameter anhängen:
   ```text
   https://europe-west3-orbit-app-mvp.cloudfunctions.net/garminWebhook?secret=<HEX_AUS_SCHRITT_2>
   ```
2. **Move IQ deaktivieren:** Den Endpunkt `Move IQ` im Garmin-Portal auf **OFF** stellen (als zusätzliche Absicherung ignoriert `garminWebhook` eingehende `moveIQActivities` serverseitig mit `HTTP 200 OK` und `0` Firestore-Writes).
3. **Pflicht-Endpunkte prüfen:** Sicherstellen, dass **`Deregistrations`** und **`UserPermissionsChange`** aktiv sind und ebenfalls `?secret=<HEX>` tragen.
4. **Redirect-URI prüfen:** `https://orbit-app-mvp.web.app/callback/garmin` muss exakt im Portal eingetragen sein.

---

## Schritt 5: 1× End-to-End-Nachweis für Garmin Production Approval

Mit einem realen Testkonto in der Live-Umgebung durchlaufen und Logs/Screenshots sichern:
1. **OAuth 2.0 Login:** Verbindung über `https://orbit-app-mvp.web.app/app/` (oder Android `prod`) starten → PKCE-Flow abschließen → in Firestore verifizieren, dass `garminUsers/{garminUserId}` und `users/{uid}/private/integrations` (`authVersion: "oauth2"`) angelegt wurden.
2. **Aktivitäts-PING:** Kurze Test-Aktivität synchronisieren → Cloud-Functions-Log prüfen (`200 OK`, keine Query-Tokens im Log, Aktivität sauber in `activities/{id}` und in der UI gerendert).
3. **Deregistrierung:** Verbindung über ORBIT („Garmin trennen“) oder Garmin Connect trennen → `Deregistrations`-Webhook-Log prüfen (`200 OK`, Token & Mapping sauber bereinigt).
4. **Garmin Production Approval einreichen:** Nachweise (OAuth 2.0 Flow, aktiver PING/PULL, Deregistrierung) im Garmin Developer Portal zur Produktionsfreigabe einreichen.
