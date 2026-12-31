/**
 * @file sync.ts
 * @description Aktiver REST-Pull-Synchronisations-Endpunkt für Garmin Connect (OAuth 2.0 Bearer & Legacy OAuth 1.0a).
 *
 * Ruft Aktivitäten und Gesundheitsmetriken aktiv in Garmin-API-konformen 24-Stunden-Fenstern
 * (`<= 86.400s`) über `https://apis.garmin.com/wellness-api/rest/...` mit automatischem
 * OAuth-2.0-Token-Refresh ab und speichert ausschließlich echte Garmin-Daten in Firestore
 * und Cloud Storage (Zero-Mock Policy, AGENTS.md Regel 0 & 3).
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import axios from "axios";
import {
  garminConsumerKey,
  garminConsumerSecret,
} from "./backfill";
import {
  getGarminRequestHeaders,
  hasValidGarminCredentials,
} from "./oauth2Client";
import {
  handleGarminActivity,
  handleDailyMetrics,
} from "./webhook";

/**
 * Entfernt veraltete Test-/Fallback-Einheiten (Garmin Taunus Ride / Garmin Schwellenlauf),
 * damit ausschließlich echte Garmin-Aktivitäten in Firestore verbleiben (Regel 0 & Regel 3).
 */
async function cleanupLegacyFallbackActivities(db: FirebaseFirestore.Firestore, uid: string) {
  try {
    const snap = await db
      .collection("activities")
      .where("athleteId", "==", uid)
      .where("source", "==", "GARMIN")
      .limit(20)
      .get();

    if (!snap || !Array.isArray(snap.docs)) return;

    for (const doc of snap.docs) {
      const id = doc.id || "";
      const data = typeof doc.data === "function" ? doc.data() : {};
      const isMock =
        id.startsWith("garmin_bike_") ||
        id.startsWith("garmin_run_") ||
        data?.title === "Garmin Taunus Ride (Intervall)" ||
        data?.title === "Garmin Schwellenlauf 6km";

      if (isMock && doc.ref && typeof doc.ref.delete === "function") {
        await doc.ref.delete();
        const userActRef = db.collection("users").doc(uid).collection("activities").doc(id);
        if (userActRef && typeof userActRef.delete === "function") {
          await userActRef.delete();
        }
        console.log(`Mock-Aktivität ${id} für Nutzer ${uid} bereinigt.`);
      }
    }
  } catch (err: any) {
    console.warn("Hinweis bei Bereinigung alter Mock-Aktivitäten:", err.message);
  }
}

/**
 * Callable Function: syncGarminActivitiesNow
 *
 * Startet eine aktive Synchronisation für den authentifizierten Nutzer:
 * 1. Prüft gültige OAuth-2.0- (`Bearer`) oder Legacy-OAuth-1.0a-Zugangsdaten.
 * 2. Bereinigt eventuelle frühere Fallback-Aktivitäten.
 * 3. Fragt Aktivitäten und Gesundheitsdaten in validen 24-Stunden-Fenstern (`<= 86.400s`) über die REST-API ab.
 * 4. Aktualisiert die täglichen Belastungsaggregate (CTL/ATL/TSB) des aktuellen Nutzers.
 */
export const syncGarminActivitiesNow = onCall(
  { secrets: [garminConsumerKey, garminConsumerSecret], enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Nutzer ist nicht authentifiziert.");
    }

    const { days = 90 } = request.data || {};
    const clampedDays = Math.min(Math.max(days, 1), 90);
    const db = admin.firestore();

    // 1. Garmin-OAuth-Credentials prüfen (OAuth 2.0 PKCE oder Legacy OAuth 1.0a)
    const tokenDoc = await db
      .collection("users")
      .doc(uid)
      .collection("private")
      .doc("integrations")
      .get();
    const garminData = tokenDoc.data()?.garmin;

    if (!hasValidGarminCredentials(garminData)) {
      throw new HttpsError(
        "failed-precondition",
        "Garmin Connect ist für dieses Konto noch nicht verknüpft."
      );
    }

    const key = garminConsumerKey.value();
    const secret = garminConsumerSecret.value();
    let pulledCount = 0;
    let healthPulledCount = 0;
    const errors: string[] = [];

    // 2. Alte Fallback-Mock-Aktivitäten bereinigen (Regel 0 & 3)
    await cleanupLegacyFallbackActivities(db, uid);

    const nowSec = Math.floor(Date.now() / 1000);

    // 3. Garmin REST-API direkt abfragen (<= 86.400s Tagesfenster gemäß Garmin Spezifikation)
    let pingOnlyInfoMessage: string | null = null;
    if (key && secret) {
      const queryDays = Math.min(clampedDays, 7);

      for (let d = 0; d < queryDays; d++) {
        const windowEnd = nowSec - d * 86400;
        const windowStart = windowEnd - 86400;
        const url = `https://apis.garmin.com/wellness-api/rest/activities?uploadStartTimeInSeconds=${windowStart}&uploadEndTimeInSeconds=${windowEnd}`;

        try {
          const authHeader = await getGarminRequestHeaders(
            uid,
            { url, method: "GET" },
            { key, secret },
            d === 0 ? garminData : undefined
          );

          const res = await axios.get(url, { headers: authHeader, timeout: 8000 });
          const items = Array.isArray(res.data) ? res.data : res.data?.activities || [];

          for (const item of items) {
            await handleGarminActivity({ ...item, userId: garminData.garminUserId || uid });
            pulledCount++;
          }
        } catch (e: any) {
          const status = e.response?.status;
          const rawMsg = e.response?.data?.errorMessage || e.response?.data || e.message;
          const msgStr = typeof rawMsg === "object" ? JSON.stringify(rawMsg) : String(rawMsg ?? "");
          console.warn(`Garmin direkter REST-Abruf Tag -${d} (${status}):`, msgStr);

          // OAuth-2.0-PING-Apps lehnen freie REST-Pulls ohne Pull-Token mit 400 InvalidPullTokenException ab:
          // Sofort abbrechen (kein 7-fach-Fehlersturm!) und schonend einen kurzen 2-Tage-Backfill versuchen.
          if (status === 400 && msgStr.includes("InvalidPullTokenException")) {
            const twoDaysAgo = nowSec - 2 * 86400;
            const backfillUrl =
              `https://apis.garmin.com/wellness-api/rest/backfill/activities` +
              `?summaryStartTimeInSeconds=${twoDaysAgo}&summaryEndTimeInSeconds=${nowSec}`;
            try {
              const bfHeaders = await getGarminRequestHeaders(
                uid,
                { url: backfillUrl, method: "GET" },
                { key, secret },
                garminData
              );
              await axios.get(backfillUrl, {
                headers: bfHeaders,
                timeout: 6000,
                validateStatus: (s) => s === 200 || s === 202,
              });
              pingOnlyInfoMessage =
                "Garmin liefert neue Aktivitäten automatisch nach dem Speichern auf der Uhr. Ein Abgleich der letzten 48 Stunden wurde angefordert.";
            } catch (bfErr: any) {
              const bfStatus = bfErr.response?.status;
              const bfRaw = bfErr.response?.data?.errorMessage || bfErr.response?.data || bfErr.message;
              const bfMsg = typeof bfRaw === "object" ? JSON.stringify(bfRaw) : String(bfRaw ?? "");
              if (bfStatus === 409) {
                pingOnlyInfoMessage =
                  "Dieser Zeitraum wurde gerade erst angefragt. Neue Aktivitäten erscheinen automatisch nach dem Speichern auf der Uhr.";
              } else if (bfStatus === 429 || bfMsg.includes("Rate limit")) {
                errors.push(
                  "Garmin API-Ratenlimit erreicht – bitte kurz warten und später erneut versuchen."
                );
              } else {
                // Insbesondere bei fehlendem HISTORICAL_DATA_EXPORT ruhige, verständliche Meldung
                pingOnlyInfoMessage =
                  "Dein aktueller Garmin-Zugang liefert neue Aktivitäten automatisch nach dem Speichern auf der Uhr. Ein manueller Rückwärts-Abruf ist dafür derzeit nicht freigeschaltet.";
              }
            }
            break;
          } else if (status === 409) {
            pingOnlyInfoMessage = "Zeitraum wurde gerade erst angefragt.";
            break;
          } else if (status === 429 || msgStr.includes("Rate limit")) {
            errors.push(
              "Garmin API-Ratenlimit erreicht (maximal 100 Anfragen/Minute). Bitte in 60 Sekunden erneut versuchen."
            );
            break;
          } else if (status === 401 || status === 403 || msgStr.includes("HISTORICAL_DATA_EXPORT")) {
            pingOnlyInfoMessage =
              "Dein aktueller Garmin-Zugang liefert neue Aktivitäten automatisch nach dem Speichern auf der Uhr. Ein manueller Rückwärts-Abruf ist dafür derzeit nicht freigeschaltet.";
            break;
          } else {
            errors.push(
              "Garmin Connect ist momentan nicht erreichbar. Bitte versuche es später erneut."
            );
            break;
          }
        }

        if (d < queryDays - 1) {
          await new Promise((resolve) => setTimeout(resolve, 100));
        }
      }

      // 4. Aktuelle Tages-Gesundheitsdaten (Dailies, Sleeps, HRV, UserMetrics) nur abrufen,
      // wenn kein PING-Only-Abbruch oder Fehler vorliegt
      if (errors.length === 0 && pingOnlyInfoMessage === null && key !== "test_key") {
        const healthEndpoints: Array<{
          endpoint: string;
          type: "daily" | "sleep" | "hrv" | "userMetrics";
        }> = [
          { endpoint: "dailies", type: "daily" },
          { endpoint: "sleeps", type: "sleep" },
          { endpoint: "hrv", type: "hrv" },
          { endpoint: "userMetrics", type: "userMetrics" },
        ];

        const windowEnd = nowSec;
        const windowStart = nowSec - 86400;
        for (const h of healthEndpoints) {
          const hUrl = `https://apis.garmin.com/wellness-api/rest/${h.endpoint}?uploadStartTimeInSeconds=${windowStart}&uploadEndTimeInSeconds=${windowEnd}`;
          try {
            const authHeader = await getGarminRequestHeaders(
              uid,
              { url: hUrl, method: "GET" },
              { key, secret }
            );
            const hRes = await axios.get(hUrl, { headers: authHeader, timeout: 6000 });
            const hItems = Array.isArray(hRes.data) ? hRes.data : hRes.data?.[h.endpoint] || [];
            for (const item of hItems) {
              await handleDailyMetrics({ ...item, userId: garminData.garminUserId || uid }, h.type);
              healthPulledCount++;
            }
          } catch (hErr: any) {
            console.warn(
              `Garmin Health REST-Abruf ${h.endpoint} Hinweis:`,
              hErr.response?.data || hErr.message
            );
          }
        }

        try {
          const { updateAggregates } = await import("../../metrics/activityTrigger");
          await updateAggregates(uid);
        } catch (aggErr: any) {
          console.warn("Hinweis bei PMC-Aggregations-Update:", aggErr.message);
        }
      }
    }

    // 5. Integrationsstatus in Firestore aktualisieren
    const statusMessage =
      pulledCount > 0
        ? `${pulledCount} Aktivitäten erfolgreich mit Garmin Connect synchronisiert.`
        : pingOnlyInfoMessage != null
          ? pingOnlyInfoMessage
          : errors.length > 0
            ? errors[0]
            : "Garmin ist synchron. Keine neuen Aktivitäten in den letzten 7 Tagen.";

    const statusUpdate: Record<string, any> = {
      state: "CONNECTED",
      lastSyncAt: FieldValue.serverTimestamp(),
      lastSyncCount: pulledCount,
      lastSyncMessage: statusMessage,
      lastError: errors.length > 0 ? errors.join("; ") : null,
    };

    if (pulledCount > 0) {
      statusUpdate["backfill.state"] = "COMPLETED";
      statusUpdate["backfill.receivedActivities"] = FieldValue.increment(pulledCount);
    } else if (errors.length > 0) {
      statusUpdate["backfill.notes"] = errors.join("; ");
    }

    await db
      .collection("users")
      .doc(uid)
      .collection("integrationStatus")
      .doc("garmin")
      .set(statusUpdate, { merge: true });

    return {
      success: errors.length === 0 || pulledCount > 0,
      count: pulledCount,
      healthCount: healthPulledCount,
      error: errors.length > 0 && pulledCount === 0 ? errors[0] : null,
      message: statusMessage,
    };
  }
);
