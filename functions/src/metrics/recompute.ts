/**
 * @file recompute.ts
 * @description Callable Cloud Function zur expliziten historischen Neuberechnung von Trainingsmetriken.
 *
 * Wird ausschließlich auf ausdrücklichen Wunsch des Athleten aufgerufen (z. B. nach Änderung
 * von FTP, Lauf-Schwellentempo oder Schwimm-CSS über den `RecomputeConfirmationDialog`),
 * berechnet die ORBIT-Belastungswerte aller betroffenen Aktivitäten ab `startDate` neu
 * und aktualisiert anschließend den gesamten Banister-PMC-Verlauf (`aggregates/{date}`).
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import { calculateSwimMetrics } from "./swimming";
import { updateAggregates } from "./activityTrigger";

/**
 * Berechnet alle Aktivitäten eines Athleten ab optionalem `startDate` (`YYYY-MM-DD`) mit den
 * aktuell gültigen Schwellenwerten neu und schreibt sie gebündelt in 400er-Firestore-Batches.
 *
 * @throws {HttpsError} unauthenticated - Wenn der Aufrufer nicht authentifiziert ist.
 */
export const recomputeMetrics = onCall(
  { timeoutSeconds: 180, enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Bitte melde dich zuerst an.");
    }

    const startDate =
      typeof request.data?.startDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(request.data.startDate)
        ? request.data.startDate
        : null;

    const db = admin.firestore();
    const userRef = db.collection("users").doc(uid);

    // 1. Aktuelle Schwellenwerte aus `thresholdHistory` sowie `users/{uid}.thresholds` zusammenführen
    let athleteFtp = 250;
    let thresholdPaceSecPerKm = 300;
    let cssSecPer100m = 95;

    const [userSnap, threshHistSnap] = await Promise.all([
      userRef.get(),
      userRef.collection("thresholdHistory").orderBy("effectiveFrom", "desc").limit(1).get(),
    ]);

    const userThresholds = userSnap.data()?.thresholds || {};
    const latestHist = !threshHistSnap.empty ? threshHistSnap.docs[0].data() : {};

    const resolvedFtp = userThresholds.ftpW ?? userThresholds.cyclingFtpWatts ?? latestHist.ftpW;
    if (typeof resolvedFtp === "number" && resolvedFtp > 0) {
      athleteFtp = resolvedFtp;
    }
    const resolvedPace =
      userThresholds.runThresholdPaceSecPerKm ??
      userThresholds.runningThresholdPaceSecPerKm ??
      latestHist.runThresholdPaceSecPerKm;
    if (typeof resolvedPace === "number" && resolvedPace > 0) {
      thresholdPaceSecPerKm = resolvedPace;
    }
    const resolvedCss =
      userThresholds.swimCssSecPer100m ??
      userThresholds.swimmingCssSecPer100m ??
      latestHist.swimCssSecPer100m;
    if (typeof resolvedCss === "number" && resolvedCss > 0) {
      cssSecPer100m = resolvedCss;
    }

    // 2. Aktivitäten des Athleten laden (optional ab startDate gefiltert)
    let query: FirebaseFirestore.Query = db.collection("activities").where("athleteId", "==", uid);
    if (startDate) {
      query = query.where("localDate", ">=", startDate);
    }
    const actsSnap = await query.get();

    let updatedCount = 0;
    const docs = actsSnap.docs;

    // 3. Gebündelte Neuberechnung in sicheren 400er-Batches (Firestore-Limit: 500 Operationen)
    for (let i = 0; i < docs.length; i += 400) {
      const slice = docs.slice(i, i + 400);
      const batch = db.batch();

      for (const doc of slice) {
        const data = doc.data();
        const sport = String(data.sport || "OTHER").toUpperCase();
        const durationSec = Math.max(1, Number(data.durationSec || data.movingTimeSec || 0));
        const distM = Number(data.distanceM || 0);
        const explicitNoHr =
          data.dataQuality?.hasHeartRate === false || data.dataQuality?.hrStatus === "NO_HR";

        let calculatedTss: number | null = data.metrics?.tss ?? null;
        let calculatedNp = Number(data.metrics?.np || data.summary?.normalizedPowerW || 0);
        let calculatedIf = Number(data.metrics?.intensityFactor || 0);
        let quality: "COMPLETE" | "ESTIMATED" | "INSUFFICIENT" = "ESTIMATED";

        if (sport === "BIKE" && (calculatedNp > 0 || (data.summary?.avgPowerW ?? 0) > 0)) {
          const avgW = Number(data.summary?.avgPowerW || 0);
          // Keine künstliche NP-Hochrechnung: liegt keine echte 30-s-NP vor,
          // bleibt `metrics.np` ehrlich `null` und IF/Load werden als `ESTIMATED` aus Ø-Watt berechnet.
          const hasMeasuredNp = calculatedNp > 0;
          const effectivePowerW = hasMeasuredNp ? calculatedNp : avgW;
          calculatedIf = Number((effectivePowerW / athleteFtp).toFixed(3));
          calculatedTss = Number(
            (((durationSec * effectivePowerW * calculatedIf) / (athleteFtp * 3600)) * 100).toFixed(1)
          );
          quality = hasMeasuredNp ? "COMPLETE" : "ESTIMATED";
        } else if (sport === "RUN" && distM > 0 && durationSec > 0) {
          const avgSpeedMps = distM / durationSec;
          const vThreshMps = 1000 / thresholdPaceSecPerKm;
          calculatedIf = Number((avgSpeedMps / vThreshMps).toFixed(3));
          calculatedTss = Number(((durationSec * Math.pow(calculatedIf, 2)) / 36).toFixed(1));
          quality = "COMPLETE";
        } else if (sport === "SWIM" && distM > 0 && durationSec > 0) {
          const swimRes = calculateSwimMetrics(distM, durationSec, cssSecPer100m);
          calculatedTss = swimRes.sTSS;
          calculatedIf = swimRes.ifSwim;
          quality = "COMPLETE";
        } else if (explicitNoHr) {
          calculatedTss = null;
          quality = "INSUFFICIENT";
        }

        batch.update(doc.ref, {
          metricsVersion: "1",
          "metrics.quality": quality,
          "metrics.tss": calculatedTss,
          "metrics.np": calculatedNp > 0 ? calculatedNp : null,
          "metrics.intensityFactor": calculatedIf > 0 ? calculatedIf : null,
          thresholdsSnapshot: {
            ftpW: athleteFtp,
            runThresholdPaceSecPerKm: thresholdPaceSecPerKm,
            swimCssSecPer100m: cssSecPer100m,
            recomputedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
        });
        updatedCount++;
      }

      await batch.commit();
    }

    // 4. PMC-Zeitreihe (CTL, ATL, TSB) vollständig neu aggregieren
    await updateAggregates(uid, startDate ?? undefined);

    return {
      success: true,
      updatedCount,
      message: `${updatedCount} Aktivitäten wurden mit den aktuellen Schwellenwerten neu berechnet.`,
    };
  }
);
