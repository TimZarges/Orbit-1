/**
 * @file activityTrigger.ts
 * @description Firestore-Trigger für Aktivitäten (`activities/{activityId}`).
 * Berechnet serverseitig sportartspezifische Trainingsbelastungen (TSS / ORBIT Load),
 * Normalized Power (NP), Intensitätsfaktor (IF) sowie Bestleistungen (MMP)
 * und aktualisiert das tägliche Belastungsaggregat (CTL/ATL/TSB) des Athleten.
 */

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";
import { updateSportBests } from "./bests";
import { calculateSwimMetrics } from "./swimming";
import { calculateDailyLoadEMA } from "./load";

/**
 * Firestore-Trigger bei Erstellung, Aktualisierung oder Löschung von Aktivitäten.
 * Führt automatische Metrikberechnungen aus und aktualisiert den Banister-PMC-Verlauf.
 */
export const onActivityWritten = onDocumentWritten("activities/{activityId}", async (event) => {
  if (!event.data) return;
  const after = event.data.after;
  const before = event.data.before;

  const afterData = after?.exists ? after.data() : undefined;
  const beforeData = before?.exists ? before.data() : undefined;
  const uid = afterData?.athleteId || afterData?.userId || afterData?.uid ||
              beforeData?.athleteId || beforeData?.userId || beforeData?.uid;
  if (!uid) return;

  // Wenn gelöscht
  if (!after.exists) {
    // Aggregation für Folgetage triggern
    await updateAggregates(uid, beforeData?.localDate);
    return;
  }

  const data = afterData;
  if (!data) return;

  // Schleifenschutz: Wir schreiben metricsVersion='1' rein, wenn wir fertig sind
  if (data.metricsVersion === '1') {
    return; // Bereits berechnet
  }

  const db = admin.firestore();

  // Aktuelle Schwellenwerte des Athleten laden
  let athleteFtp = 250;
  let thresholdPaceSecPerKm = 300; // 5:00 min/km
  let cssSecPer100m = 90; // 1:30 min/100m

  try {
    const threshSnap = await db.collection("users").doc(uid)
      .collection("thresholdHistory")
      .orderBy("effectiveFrom", "desc")
      .limit(1)
      .get();

    if (!threshSnap.empty) {
      const tData = threshSnap.docs[0].data();
      if (tData.ftpW && tData.ftpW > 0) athleteFtp = tData.ftpW;
      if (tData.runThresholdPaceSecPerKm && tData.runThresholdPaceSecPerKm > 0) {
        thresholdPaceSecPerKm = tData.runThresholdPaceSecPerKm;
      }
      if (tData.swimCssSecPer100m && tData.swimCssSecPer100m > 0) {
        cssSecPer100m = tData.swimCssSecPer100m;
      }
    }
  } catch (_) {
    // Fallback auf Standardwerte
  }

  const sport = (data.sport || "OTHER").toUpperCase();
  const durationSec = Math.max(1, data.durationSec || data.movingTimeSec || 0);
  const explicitNoHr =
    data.dataQuality?.hasHeartRate === false ||
    data.dataQuality?.hrStatus === "NO_HR";
  let calculatedTss: number | null = 0;
  let calculatedNp = 0;
  let calculatedIf = 0;
  let quality: "COMPLETE" | "ESTIMATED" | "INSUFFICIENT" = "ESTIMATED";

  if (data.metrics?.quality === "COMPLETE" && typeof data.metrics?.tss === "number" && data.metrics.tss > 0) {
    calculatedTss = data.metrics.tss;
    calculatedNp = data.metrics.np || data.summary?.normalizedPowerW || 0;
    calculatedIf = data.metrics.intensityFactor || data.summary?.intensityFactor || 0;
    quality = "COMPLETE";
  } else if (sport === "BIKE") {
    if (data.summary?.avgPowerW && data.summary.avgPowerW > 0) {
      // Wenn keine Sekunden-Streams direkt im Doc liegen, Berechnung über gemessene NP bzw. AvgPower
      const avgW = data.summary.avgPowerW;
      calculatedNp = data.summary.normalizedPowerW || avgW;
      calculatedIf = Number((calculatedNp / athleteFtp).toFixed(3));
      calculatedTss = Number(((durationSec * calculatedNp * calculatedIf) / (athleteFtp * 3600) * 100).toFixed(1));
      quality = "COMPLETE";
      // Gemäß Regel 8.3 keine erfundenen MMP-Multiplikatoren (1.5x / 1.25x) ohne echten 1-Hz-Power-Stream schreiben
      if (data.metrics?.mmp && typeof data.metrics.mmp === "object") {
        await updateSportBests(uid, sport, data.metrics.mmp);
      }
    } else if (explicitNoHr) {
      // Ohne Leistung und ohne Puls niemals Belastung 0 vortäuschen
      calculatedTss = null;
      quality = "INSUFFICIENT";
    } else {
      // Fallback nach RPE oder Standardwert
      calculatedTss = Math.round((durationSec / 3600) * 50);
      quality = "ESTIMATED";
    }
  } else if (sport === "RUN") {
    const distM = data.distanceM || 0;
    if (distM > 0 && durationSec > 0) {
      const avgSpeedMps = distM / durationSec;
      const vThreshMps = 1000 / thresholdPaceSecPerKm;
      calculatedIf = Number((avgSpeedMps / vThreshMps).toFixed(3));
      calculatedTss = Number(((durationSec * Math.pow(calculatedIf, 2)) / 36).toFixed(1));
      quality = "COMPLETE";
    } else if (explicitNoHr) {
      calculatedTss = null;
      quality = "INSUFFICIENT";
    } else {
      calculatedTss = Math.round((durationSec / 3600) * 50);
      quality = "ESTIMATED";
    }
  } else if (sport === "SWIM") {
    const distM = data.distanceM || 0;
    if (distM > 0 && durationSec > 0) {
      const swimRes = calculateSwimMetrics(distM, durationSec, cssSecPer100m);
      calculatedTss = swimRes.sTSS;
      calculatedIf = swimRes.ifSwim;
      quality = "COMPLETE";
    } else if (explicitNoHr) {
      calculatedTss = null;
      quality = "INSUFFICIENT";
    } else {
      calculatedTss = Math.round((durationSec / 3600) * 45);
      quality = "ESTIMATED";
    }
  } else if (explicitNoHr) {
    // Einheiten ohne Puls werden als „ohne Puls“ markiert, niemals als Belastung 0
    calculatedTss = null;
    quality = "INSUFFICIENT";
  } else {
    calculatedTss = Math.round((durationSec / 3600) * 40);
    quality = "ESTIMATED";
  }

  // Metriken ins Aktivitäts-Dokument schreiben
  const metricUpdates: Record<string, any> = {
    metricsVersion: "1",
    "metrics.quality": quality,
    "metrics.tss": calculatedTss,
    "metrics.np": calculatedNp > 0 ? calculatedNp : null,
    "metrics.intensityFactor": calculatedIf > 0 ? calculatedIf : null,
  };
  if (explicitNoHr) {
    metricUpdates["metrics.hrStatus"] = "NO_HR";
    if (calculatedTss === null) {
      metricUpdates["metrics.loadUnavailableReason"] = "NO_HR";
    }
  }
  await after.ref.update(metricUpdates);

  // Tägliche Aggregation für den Kalendertag aktualisieren
  await updateAggregates(uid, data.localDate);

  // Coach-Dashboard nach Abschluss der Metrik- & PMC-Berechnung synchronisieren
  const activeCoachId = data.coachId as string | undefined;
  if (activeCoachId && activeCoachId !== uid) {
    try {
      const { syncCoachDashboardAthlete } = await import("../coach/dashboard");
      await syncCoachDashboardAthlete(activeCoachId, uid);
    } catch (_) {
      // Dashboard-Sync blockiert niemals die Metrik-Pipeline
    }
  }

  // Push- & In-App-Benachrichtigung: Aktivitäts-Analyse fertig (bei Bulk-Upload gedrosselt gegen Benachrichtigungs-Sturm)
  const isBulkUpload =
    data.source === "BULK_UPLOAD" ||
    Boolean(data.importJobId) ||
    String(event.params.activityId || "").startsWith("bulk_");
  if (!isBulkUpload) {
    try {
      const {
        createInAppNotification,
        sendActivityAnalyzedPush,
      } = await import("../notifications");
      await sendActivityAnalyzedPush({
        recipientId: uid,
        activityId: event.params.activityId,
        sport,
        tss: calculatedTss,
        bestWatt: calculatedNp > 0 ? calculatedNp : undefined,
      });

      // In-App-Mitteilung für neuen PR / Bestwert an Athleten (falls ermittelt)
      if (calculatedNp > 0 && calculatedNp >= athleteFtp) {
        await createInAppNotification({
          recipientId: uid,
          type: "PR_ACHIEVED",
          title: "Starke Bestleistung erkannt",
          titleEn: "Strong personal best detected",
          body: `In „${data.title || sport}“ wurden ${Math.round(calculatedNp)} W normalisierte Leistung gemessen.`,
          bodyEn: `Recorded ${Math.round(calculatedNp)} W normalized power in "${data.title || sport}".`,
          route: `/activities/${event.params.activityId}`,
          targetId: event.params.activityId,
          targetType: "ACTIVITY",
        });
      }

      // In-App-Mitteilung an verbundenen Coach über absolvierte Einheit
      const coachId = data.coachId as string | undefined;
      if (coachId && coachId !== uid) {
        await createInAppNotification({
          recipientId: coachId,
          type: "ACTIVITY_COMPLETED",
          title: "Training absolviert",
          titleEn: "Activity completed",
          body: `Neue ${sport}-Einheit „${data.title || sport}“ wurde hochgeladen und analysiert.`,
          bodyEn: `New ${sport} session "${data.title || sport}" was uploaded and analyzed.`,
          route: `/activities/${event.params.activityId}`,
          targetId: event.params.activityId,
          targetType: "ACTIVITY",
        });
      }
    } catch (_) {
      // Benachrichtigungsfehler blockieren niemals die Metrik-Pipeline
    }
  }
});

/**
 * Aktualisiert die tägliche Belastungs-Aggregation (CTL, ATL, TSB) lückenlos über die Zeitreihe
 * bis zum heutigen Tag (`todayStr`). Dadurch gehen CTL/ATL an Ruhetagen (ohne Aktivität) nicht
 * verloren, sondern klingen exponentiell über die Banister-Zeitkonstanten (42d / 7d) ab.
 * Synchronisiert zudem `activitiesTss` in `users/{uid}/dailyMetrics/{date}` und berechnet
 * die täglichen Erholungs- und Belastungs-Scores neu.
 *
 * @param uid - Athleten-ID
 * @param localDate - Optionales lokales Datum im Format YYYY-MM-DD
 */
export async function updateAggregates(uid: string, localDate?: string) {
  const db = admin.firestore();

  try {
    const allActsSnap = await db.collection("activities")
      .where("athleteId", "==", uid)
      .get();

    const dailyTssMap: Record<string, number> = {};
    let earliestDate: string | null = null;
    for (const doc of allActsSnap.docs) {
      const act = doc.data();
      const dStr = act.localDate;
      if (!dStr || typeof dStr !== "string") continue;
      const tss = act.metrics?.tss ?? act.summary?.orbitLoad ?? 0;
      dailyTssMap[dStr] = (dailyTssMap[dStr] || 0) + (typeof tss === "number" ? tss : 0);
      if (!earliestDate || dStr < earliestDate) {
        earliestDate = dStr;
      }
    }

    const todayStr = new Date().toISOString().split("T")[0];
    const startStr = earliestDate && earliestDate < todayStr ? earliestDate : (localDate || todayStr);
    const endStr = localDate && localDate > todayStr ? localDate : todayStr;

    const startObj = new Date(startStr + "T12:00:00Z");
    const endObj = new Date(endStr + "T12:00:00Z");
    const cutoffObj = new Date(endObj.getTime() - 28 * 86400 * 1000);

    let ctl = 0;
    let atl = 0;
    const pendingWrites: Array<{
      ref: FirebaseFirestore.DocumentReference;
      payload: Record<string, unknown>;
    }> = [];

    for (let cur = new Date(startObj.getTime()); cur <= endObj; cur.setUTCDate(cur.getUTCDate() + 1)) {
      const curStr = cur.toISOString().split("T")[0];
      const dayTss = dailyTssMap[curStr] || 0;
      const prevCtl = ctl;
      const prevAtl = atl;
      ctl = calculateDailyLoadEMA(prevCtl, dayTss, 42);
      atl = calculateDailyLoadEMA(prevAtl, dayTss, 7);
      const tsb = ctl - atl;

      if (dayTss > 0 || cur >= cutoffObj || curStr === localDate || curStr === todayStr) {
        pendingWrites.push({
          ref: db.collection("users").doc(uid).collection("aggregates").doc(curStr),
          payload: {
            dailyLoad: Math.round(dayTss),
            ctl: Number(ctl.toFixed(1)),
            atl: Number(atl.toFixed(1)),
            tsb: Number(tsb.toFixed(1)),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            metricsVersion: "1",
          },
        });
      }

      if (dayTss > 0 || curStr === localDate || curStr === todayStr) {
        pendingWrites.push({
          ref: db.collection("users").doc(uid).collection("dailyMetrics").doc(curStr),
          payload: {
            date: curStr,
            activitiesTss: Math.round(dayTss),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
        });
      }
    }

    // Gebündelt in 400er-WriteBatches committen (mit Fallback für einfache Mocks ohne db.batch)
    if (typeof db.batch === "function") {
      for (let i = 0; i < pendingWrites.length; i += 400) {
        const batch = db.batch();
        for (const w of pendingWrites.slice(i, i + 400)) {
          batch.set(w.ref, w.payload, { merge: true });
        }
        await batch.commit();
      }
    } else {
      for (const w of pendingWrites) {
        await w.ref.set(w.payload, { merge: true });
      }
    }

    try {
      const { computeDailyHealthScores } = await import("../health/healthTrigger");
      if (localDate && localDate !== todayStr) {
        await computeDailyHealthScores(db, uid, localDate);
      }
      await computeDailyHealthScores(db, uid, todayStr);
    } catch (_) {
      // Optionaler Health-Score-Refresh
    }
  } catch (_) {
    // Fehler protokollieren aber Trigger nicht blockieren
  }
}
