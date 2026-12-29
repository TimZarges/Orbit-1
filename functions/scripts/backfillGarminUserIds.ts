/**
 * @file backfillGarminUserIds.ts
 * @description Idempotentes Admin-/CLI-Migrationsskript zur Nachpflege fehlender `garminUserId`-Mappings
 * für bestehende Legacy-OAuth-1.0a-Verbindungen vor dem vollständigen Garmin-OAuth-2.0-Cutover.
 *
 * Sicherheits- & Betriebsregeln:
 * - Standardmäßig läuft das Skript im **Dry-Run-Modus** (keinerlei Schreibzugriffe auf Firestore).
 * - Schreibzugriffe erfolgen ausschließlich bei expliziter Übergabe von `--apply`.
 * - Tokens oder Secrets werden niemals ins Terminal oder in Logs ausgegeben.
 *
 * Aufrufbeispiele (aus `functions/`):
 * - Dry-Run: `GARMIN_CONSUMER_KEY=... GARMIN_CONSUMER_SECRET=... npx ts-node scripts/backfillGarminUserIds.ts`
 * - Anwenden: `GARMIN_CONSUMER_KEY=... GARMIN_CONSUMER_SECRET=... npx ts-node scripts/backfillGarminUserIds.ts --apply`
 * - Limit:    `... --apply --limit=50`
 */

import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import axios from "axios";
import { getOAuthClient } from "../src/import/garmin/backfill";
import { GARMIN_WELLNESS_API_BASE } from "../src/import/garmin/oauth2Client";

/** Zusammenfassung eines Migrationslaufs. */
export interface BackfillGarminUserIdSummary {
  dryRun: boolean;
  scannedUsers: number;
  alreadyMapped: number;
  resolvedViaApi: number;
  repairedMappingOnly: number;
  skippedNoOAuth1: number;
  errors: number;
}

/**
 * Ruft die stabile Garmin-API-User-ID (`userId`) für einen Legacy-OAuth-1.0a-Bestandsnutzer
 * über `GET /wellness-api/rest/user/id` ab.
 *
 * @param oauthToken Gespeichertes OAuth-1.0a-Access-Token des Nutzers
 * @param oauthTokenSecret Gespeichertes OAuth-1.0a-Token-Secret des Nutzers
 * @param consumerKey Garmin Consumer Key (`GARMIN_CONSUMER_KEY`)
 * @param consumerSecret Garmin Consumer Secret (`GARMIN_CONSUMER_SECRET`)
 * @returns Stabile Garmin-User-ID
 */
export async function fetchLegacyOAuth1GarminUserId(
  oauthToken: string,
  oauthTokenSecret: string,
  consumerKey: string,
  consumerSecret: string
): Promise<string> {
  const url = `${GARMIN_WELLNESS_API_BASE}/user/id`;
  const oauth = getOAuthClient(consumerKey, consumerSecret);
  const headers = oauth.toHeader(
    oauth.authorize({ url, method: "GET" }, { key: oauthToken, secret: oauthTokenSecret })
  );

  const response = await axios.get(url, {
    headers: {
      ...headers,
      Accept: "application/json",
    },
    timeout: 10_000,
  });

  const userId = response.data?.userId;
  if (typeof userId !== "string" || userId.trim().length === 0) {
    throw new Error("Garmin /user/id lieferte keine gültige userId zurück.");
  }
  return userId.trim();
}

/**
 * Führt die idempotente Nachpflege fehlender `garminUserId`-Mappings in `garminUsers/`
 * sowie `users/{uid}/private/integrations` und `users/{uid}/integrationStatus/garmin` durch.
 *
 * @param options Steuerung für Dry-Run (`dryRun: true` als Standard), Limit und Garmin-Secrets
 * @returns Strukturierte Statistik des Migrationslaufs
 */
export async function backfillGarminUserIds(options: {
  dryRun?: boolean;
  limit?: number;
  consumerKey?: string;
  consumerSecret?: string;
}): Promise<BackfillGarminUserIdSummary> {
  const dryRun = options.dryRun !== false;
  const limit = options.limit && options.limit > 0 ? Math.floor(options.limit) : undefined;
  const consumerKey = options.consumerKey ?? process.env.GARMIN_CONSUMER_KEY ?? "";
  const consumerSecret = options.consumerSecret ?? process.env.GARMIN_CONSUMER_SECRET ?? "";

  const summary: BackfillGarminUserIdSummary = {
    dryRun,
    scannedUsers: 0,
    alreadyMapped: 0,
    resolvedViaApi: 0,
    repairedMappingOnly: 0,
    skippedNoOAuth1: 0,
    errors: 0,
  };

  const db = admin.firestore();
  const baseQuery = db.collection("users");
  const usersSnap = limit ? await baseQuery.limit(limit).get() : await baseQuery.get();

  for (const userDoc of usersSnap.docs) {
    const uid = userDoc.id;
    summary.scannedUsers += 1;

    const privRef = db.collection("users").doc(uid).collection("private").doc("integrations");
    const privSnap = await privRef.get();
    const garmin = privSnap.data()?.garmin;

    if (!garmin || typeof garmin !== "object") {
      summary.skippedNoOAuth1 += 1;
      continue;
    }

    const existingGarminUserId =
      typeof garmin.garminUserId === "string" && garmin.garminUserId.trim().length > 0
        ? garmin.garminUserId.trim()
        : null;

    // Fall 1: garminUserId existiert bereits -> nur prüfen, ob Schnellindex `garminUsers/{id}` vorhanden ist
    if (existingGarminUserId) {
      const mappingRef = db.collection("garminUsers").doc(existingGarminUserId);
      const mappingSnap = await mappingRef.get();
      if (mappingSnap.exists && mappingSnap.data()?.uid === uid) {
        summary.alreadyMapped += 1;
        continue;
      }

      summary.repairedMappingOnly += 1;
      console.log(
        `[${dryRun ? "DRY-RUN" : "APPLY"}] Nutzer ${uid}: Schnellindex garminUsers/${existingGarminUserId} ergänzen.`
      );
      if (!dryRun) {
        await mappingRef.set(
          {
            uid,
            authVersion: garmin.version || (garmin.accessToken ? "OAUTH2" : "OAUTH1"),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }
      continue;
    }

    // Fall 2: Keine garminUserId hinterlegt -> nur für Legacy-OAuth-1.0a-Tokens per /user/id abrufen
    const hasOAuth1 =
      typeof garmin.oauthToken === "string" &&
      garmin.oauthToken.trim().length > 0 &&
      typeof garmin.oauthTokenSecret === "string" &&
      garmin.oauthTokenSecret.trim().length > 0;

    if (!hasOAuth1) {
      summary.skippedNoOAuth1 += 1;
      continue;
    }

    if (!consumerKey || !consumerSecret) {
      console.error(
        `Nutzer ${uid}: GARMIN_CONSUMER_KEY/GARMIN_CONSUMER_SECRET fehlen für /user/id-Abruf.`
      );
      summary.errors += 1;
      continue;
    }

    try {
      const resolvedGarminUserId = await fetchLegacyOAuth1GarminUserId(
        garmin.oauthToken.trim(),
        garmin.oauthTokenSecret.trim(),
        consumerKey,
        consumerSecret
      );
      summary.resolvedViaApi += 1;
      console.log(
        `[${dryRun ? "DRY-RUN" : "APPLY"}] Nutzer ${uid}: garminUserId=${resolvedGarminUserId} ermittelt.`
      );

      if (!dryRun) {
        await Promise.all([
          db.collection("garminUsers").doc(resolvedGarminUserId).set(
            {
              uid,
              authVersion: "OAUTH1",
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          ),
          privRef.set(
            {
              garmin: {
                garminUserId: resolvedGarminUserId,
                updatedAt: FieldValue.serverTimestamp(),
              },
            },
            { merge: true }
          ),
          db.collection("users").doc(uid).collection("integrationStatus").doc("garmin").set(
            {
              garminUserId: resolvedGarminUserId,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          ),
        ]);
      }
    } catch (err: any) {
      summary.errors += 1;
      console.error(
        `Nutzer ${uid}: Fehler beim Abruf von Garmin /user/id (${err.response?.status || "network"}): ${err.message}`
      );
    }
  }

  return summary;
}

/**
 * CLI-Einstiegspunkt: Wertet `--apply` und `--limit=N` aus und startet im sicheren Dry-Run-Modus.
 */
async function main(): Promise<void> {
  const args = process.argv.slice(2);
  const apply = args.includes("--apply");
  const limitArg = args.find((a) => a.startsWith("--limit="));
  const limit = limitArg ? Number(limitArg.split("=")[1]) : undefined;

  if (!admin.apps.length) {
    admin.initializeApp();
  }

  console.log(
    `Starte Garmin userId Backfill (${apply ? "APPLY-MODUS (schreibt in Firestore)" : "DRY-RUN (nur lesend)"})...`
  );
  const result = await backfillGarminUserIds({
    dryRun: !apply,
    limit: Number.isFinite(limit) ? limit : undefined,
  });
  console.log("Ergebnis:", JSON.stringify(result, null, 2));
}

if (require.main === module) {
  main().catch((err) => {
    console.error("Abbruch beim Garmin userId Backfill:", err.message || err);
    process.exit(1);
  });
}
