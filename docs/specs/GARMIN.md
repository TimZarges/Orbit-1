# Spec: Garmin-Anbindung (Verifizierte OAuth-2.0-PKCE-Spezifikation)

> **Stand:** 2026-12-26  
> **Quelle:** Offizielles Garmin Connect Developer Program (OAuth 2.0 PKCE Migration & Wellness/Activity API)

## 1. Authentifizierung (Garmin OAuth 2.0 mit PKCE — S256)
Garmin verlangt für alle Integrationen **OAuth 2.0 mit PKCE (Proof Key for Code Exchange, RFC 7636 `S256`)**:

1. **Autorisierungs-Endpunkt (Browser-Redirect):**
   - `GET https://connect.garmin.com/oauth2Confirm`
   - Parameter: `response_type=code`, `client_id`, `redirect_uri` (`https://orbit-app-mvp.web.app/callback/garmin`), `code_challenge`, `code_challenge_method=S256`, `state` (CSRF-Schutz).
   - Temporäre Sitzungsdaten (`codeVerifier`, `state`, 10 Min. TTL) liegen ausschließlich serverseitig in `users/{uid}/private/garminOAuthTemp` (`allow read, write: if false`).
2. **Token-Austausch (`grant_type=authorization_code`):**
   - `POST https://diauth.garmin.com/di-oauth2-service/oauth/token` (`Content-Type: application/x-www-form-urlencoded`)
   - Felder: `grant_type=authorization_code`, `client_id`, `client_secret`, `code`, `code_verifier`, `redirect_uri`.
   - Antwort: `{ access_token, token_type: "bearer", expires_in (~86400s), refresh_token, refresh_token_expires_in (~7776000s / 90d), scope }`.
3. **Token-Refresh & Refresh-Token-Rotation (`grant_type=refresh_token`):**
   - `POST https://diauth.garmin.com/di-oauth2-service/oauth/token` mit `grant_type=refresh_token`, `client_id`, `client_secret`, `refresh_token`.
   - **Kritisch:** Garmin rotiert `refresh_token` bei **jedem** Refresh. ORBIT koordiniert Refresh-Läufe transaktional über Firestore (`getValidGarminOAuth2AccessToken` in `functions/src/import/garmin/oauth2Client.ts`) mit 5 Minuten Sicherheitspuffer vor Ablauf.
4. **Pflicht-Endpunkte mit `Authorization: Bearer <access_token>`:**
   - **Stabile User-ID:** `GET https://apis.garmin.com/wellness-api/rest/user/id` → `{ userId }` (wird in `garminUsers/{userId}` für O(1)-Webhook-Zuordnung indexiert; keine künstlichen Token-Hashes).
   - **Erteilte Freigaben:** `GET https://apis.garmin.com/wellness-api/rest/user/permissions` → `string[]` (z. B. `ACTIVITY_EXPORT`, `HEALTH_EXPORT`), sichtbar im öffentlichen Status `users/{uid}/integrationStatus/garmin.permissions`.
   - **Offizielle Deregistrierung:** `DELETE https://apis.garmin.com/wellness-api/rest/user/registration` (sowohl bei `garminDisconnect` als auch bei `deleteAccount` gemäß Art. 17 DSGVO).
5. **Abwärtskompatibilität:**
   - Bestehende V1.0.3-Verbindungen mit `version: "OAUTH1"` bleiben über den Dual-Mode-Adapter (`getGarminRequestHeaders`) ohne Unterbrechung funktionsfähig, bis der Nutzer sich neu per OAuth 2.0 verbindet.

## 2. Webhooks (Push- & Ping-Architektur)
- **Sofortige Quittierung:** `garminWebhook` antwortet unmittelbar mit `HTTP 200 OK` und legt Roh-Payloads in `webhookEvents/{docId}` ab; die Verarbeitung erfolgt asynchron über `processGarminWebhook`.
- **Unterstützte System-Events:** `deregistrations` (löscht lokale Tokens & setzt `DISCONNECTED`) sowie `userPermissionsChange` (aktualisiert `permissions` live).
- **Idempotenz:** Aktivitäten werden über `(source, externalId)` bzw. `duplicateHash` dedupliziert; bereits archivierte binäre `.fit`-Dateien (`activityFiles`) werden durch nachfolgende JSON-Summaries nicht überschrieben.

## 3. Backfill & Aktiver Sync
- **Backfill (`/wellness-api/rest/backfill/{type}`):** Maximal 30-Tage-Chunks (`HTTP 202 Accepted`), für V2 bis zu 365 Tage mit Rate-Limit-Schutz und lokaler Emulator-Simulation.
- **Aktiver REST-Pull (`syncGarminActivitiesNow`):** Tagesfenster `<= 86.400s` mit `Authorization: Bearer <access_token>`.

## 4. Health API (`users/{uid}/dailyMetrics/{localDate}`)
- Upsert mit `{ merge: true }` über `dailies`, `sleeps`, `hrv`, `allDayRespiration` und `userMetrics`; automatische 30-Tage-Baseline- und Score-Berechnung über die jüngsten 35 Kalendertage (`<= targetDate`).
