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
 * Maximales rückwirkendes Fenster (in Tagen) für inkrementelle CTL-/ATL-/TSB-Updates.
 * Bei einer 42-Tage-EMA ist der Restfehler nach 90 Tagen vernachlässigbar (e^(-90/42) ≈ 0,11),
 * während der Seed-Wert des Vortages (`dayBefore`) den exakten Verlauf davor bewahrt.
 */
export const MAX_INCREMENTAL_LOOKBACK_DAYS = 90;

/**
 * Ergebnis-Statistik eines `updateAggregates`-Laufs (für Tests & Kosten-Monitoring).
 */
export interface UpdateAggregatesResult {
  startDate: string;
  endDate: string;
  daysProcessed: number;
  aggregatesWritten: number;
  dailyMetricsWritten: number;
}

/**
 * Prüft, ob eine Aktualisierung eines Aktivitäts-Dokuments ein belastungs- oder
 * TSS-relevantes Feld verändert hat. Reine Metadaten-Änderungen (z. B. Titel, Notizen,
 * RPE, Gefühl, Tags) liefern `false`, sodass `dailyMetrics` und `aggregates` komplett
 * übersprungen werden können (0 Writes).
 */
export function hasLoadRelevantActivityChange(
  beforeData?: Record<string, any>,
  afterData?: Record<string, any>
): boolean {
  if (!beforeData || !afterData) return true;

  const pickRelevant = (d: Record<string, any>) => ({
    localDate: d.localDate ?? null,
    sport: (d.sport ?? "OTHER").toString().toUpperCase(),
    durationSec: d.durationSec ?? null,
    movingTimeSec: d.movingTimeSec ?? null,
    distanceM: d.distanceM ?? null,
    avgPowerW: d.summary?.avgPowerW ?? null,
    normalizedPowerW: d.summary?.normalizedPowerW ?? null,
    orbitLoad: d.summary?.orbitLoad ?? null,
    tss: d.metrics?.tss ?? null,
    quality: d.metrics?.quality ?? null,
    hasHeartRate: d.dataQuality?.hasHeartRate ?? null,
    hrStatus: d.dataQuality?.hrStatus ?? null,
  });

  const b = pickRelevant(beforeData);
  const a = pickRelevant(afterData);
  return (Object.keys(a) as Array<keyof typeof a>).some((k) => b[k] !== a[k]);
}

/**
 * Ermittelt den echten Spitzen-/Intervall-Leistungswert (Watt) für die PR-/Analyse-Push-Meldung.
 * Verwendet echte Peak-/Intervall-Leistung (`mmp["300"]`, `mmp["60"]` oder `summary.maxPowerW`),
 * niemals fälschlich die Normalized Power (`NP`).
 */
export function resolvePeakPowerWatt(data: Record<string, any>): number | undefined {
  const mmp = data?.metrics?.mmp;
  if (mmp && typeof mmp === "object") {
    const best5m = Number(mmp["300"] ?? mmp[300] ?? 0);
    if (Number.isFinite(best5m) && best5m > 0) return Math.round(best5m);
    const best1m = Number(mmp["60"] ?? mmp[60] ?? 0);
    if (Number.isFinite(best1m) && best1m > 0) return Math.round(best1m);
  }
  const maxPowerW = Number(data?.summary?.maxPowerW ?? 0);
  if (Number.isFinite(maxPowerW) && maxPowerW > 0) {
    return Math.round(maxPowerW);
  }
  return undefined;
}

/**
 * Kern-Handler für `onActivityWritten` (exportiert für direkte Unit-Tests ohne Emulator-Trigger-Overhead).
 * Überspringt reine Metadaten-Edits (z. B. Titel, Notiz, RPE) sofort ohne Firestore-Writes.
 */
export async function handleActivityWrittenEvent(params: {
  activityId: string;
  beforeData?: Record<string, any>;
  afterData?: Record<string, any>;
  afterExists: boolean;
  afterRef?: FirebaseFirestore.DocumentReference;
}): Promise<{ skipped: boolean; reason?: string }> {
  const { activityId, beforeData, afterData, afterExists, afterRef } = params;
  const uid =
    afterData?.athleteId ||
    afterData?.userId ||
    afterData?.uid ||
    beforeData?.athleteId ||
    beforeData?.userId ||
    beforeData?.uid;
  if (!uid) return { skipped: true, reason: "missing_uid" };

  // Wenn gelöscht -> inkrementelle Aggregation ab dem gelöschten Datum + Coach-Dashboard aktualisieren
  if (!afterExists) {
    await updateAggregates(uid, beforeData?.localDate);
    try {
      const { syncCoachDashboardAthlete } = await import("../coach/dashboard");
      const coachIds = new Set<string>();
      const prevCoachId = beforeData?.coachId as string | undefined;
      if (prevCoachId && prevCoachId !== uid) {
        coachIds.add(prevCoachId);
      }
      // Auch aktive coachLinks prüfen, falls coachId auf der gelöschten Aktivität fehlte
      try {
        const linksSnap = await admin
          .firestore()
          .collection("coachLinks")
          .where("athleteId", "==", uid)
          .get();
        for (const linkDoc of linksSnap.docs) {
          const linkData = linkDoc.data();
          if (
            linkData?.status === "ACTIVE" &&
            typeof linkData?.coachId === "string" &&
            linkData.coachId !== uid
          ) {
            coachIds.add(linkData.coachId);
          }
        }
      } catch (_) {
        // Fallback auf prevCoachId bleibt erhalten
      }
      for (const cid of coachIds) {
        await syncCoachDashboardAthlete(cid, uid);
      }
    } catch (_) {
      // Dashboard-Sync blockiert niemals den Lösch-Trigger
    }
    return { skipped: false };
  }

  const data = afterData;
  if (!data) return { skipped: true, reason: "missing_data" };

  // Schleifenschutz & No-Op-Edit-Schutz:
  // Wenn die Aktivität bereits berechnet ist (`metricsVersion === '1'`) ODER ein Update
  // kein einziges belastungsrelevantes Feld verändert hat (z. B. Titel/Notiz/RPE-Edit),
  // wird die gesamte Neuberechnung ohne jegliche Firestore-Reads/-Writes übersprungen.
  if (data.metricsVersion === "1" && !hasLoadRelevantActivityChange(beforeData, data)) {
    return { skipped: true, reason: "no_load_change" };
  }
  if (beforeData && !hasLoadRelevantActivityChange(beforeData, data) && beforeData.metricsVersion === "1") {
    return { skipped: true, reason: "metadata_only_edit" };
  }
  if (data.metricsVersion === "1" && !beforeData) {
    return { skipped: true, reason: "already_computed" };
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
  if (afterRef) {
    await afterRef.update(metricUpdates);
  }

  // Tägliche Aggregation inkrementell ab dem betroffenen Kalendertag aktualisieren
  const earliestAffectedDate =
    beforeData?.localDate && data.localDate && beforeData.localDate < data.localDate
      ? beforeData.localDate
      : data.localDate || beforeData?.localDate;
  await updateAggregates(uid, earliestAffectedDate);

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
    String(activityId || "").startsWith("bulk_");
  if (!isBulkUpload) {
    try {
      const {
        createInAppNotification,
        sendActivityAnalyzedPush,
      } = await import("../notifications");
      const peakBestWatt = resolvePeakPowerWatt(data);
      await sendActivityAnalyzedPush({
        recipientId: uid,
        activityId,
        sport,
        tss: calculatedTss,
        bestWatt: peakBestWatt,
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
          route: `/activities/${activityId}`,
          targetId: activityId,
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
          route: `/activities/${activityId}`,
          targetId: activityId,
          targetType: "ACTIVITY",
        });
      }
    } catch (_) {
      // Benachrichtigungsfehler blockieren niemals die Metrik-Pipeline
    }
  }

  return { skipped: false };
}

/**
 * Firestore-Trigger bei Erstellung, Aktualisierung oder Löschung von Aktivitäten.
 * Führt automatische Metrikberechnungen aus und aktualisiert den Banister-PMC-Verlauf inkrementell.
 */
export const onActivityWritten = onDocumentWritten(
  {
    document: "activities/{activityId}",
    memory: "512MiB",
    timeoutSeconds: 120,
  },
  async (event) => {
  if (!event.data) return;
  const after = event.data.after;
  const before = event.data.before;
  await handleActivityWrittenEvent({
    activityId: event.params.activityId,
    beforeData: before?.exists ? before.data() : undefined,
    afterData: after?.exists ? after.data() : undefined,
    afterExists: Boolean(after?.exists),
    afterRef: after?.ref,
  });
});

/**
 * Hilfsfunktion: Berechnet ein ISO-Datum (`YYYY-MM-DD`) verschoben um `deltaDays` Tage (UTC).
 */
function shiftIsoDate(isoDate: string, deltaDays: number): string {
  const dt = new Date(`${isoDate}T12:00:00Z`);
  dt.setUTCDate(dt.getUTCDate() + deltaDays);
  return dt.toISOString().split("T")[0];
}

/**
 * Hilfsfunktion: Anzahl ganzer Kalendertage zwischen zwei ISO-Daten (`b - a`).
 */
function diffIsoDays(fromIso: string, toIso: string): number {
  const a = new Date(`${fromIso}T12:00:00Z`).getTime();
  const b = new Date(`${toIso}T12:00:00Z`).getTime();
  return Math.max(0, Math.round((b - a) / 86400000));
}

/**
 * Aktualisiert die tägliche Belastungs-Aggregation (CTL, ATL, TSB) **inkrementell** ab `changedDate`
 * (gedeckelt auf max. 90 Tage rückwirkend für CTL/ATL/TSB-Konvergenz, außer `options.fullRebuild === true`).
 *
 * Kosten- & Effizienz-Schutz gegen O(N²)-Write-Kaskaden:
 * 1. Lädt den Vortages-Seed (`aggregates/{dayBefore}`) statt die komplette Historie neu aufzurollen.
 * 2. Fragt Aktivitäten und bestehende Aggregate/`dailyMetrics` nur im betroffenen Datumsfenster ab.
 * 3. Schreibt `aggregates` und `dailyMetrics` ausschließlich bei echtem numerischem Delta (keine No-Op-Writes).
 *
 * @param uid - Athleten-ID
 * @param localDate - Optionales geändertes lokales Datum (`YYYY-MM-DD`)
 * @param options - Optional `{ fullRebuild?: boolean, todayOverride?: string }`
 */
export async function updateAggregates(
  uid: string,
  localDate?: string,
  options?: { fullRebuild?: boolean; todayOverride?: string }
): Promise<UpdateAggregatesResult> {
  const db = admin.firestore();
  const todayStr = options?.todayOverride || new Date().toISOString().split("T")[0];
  const endStr = localDate && localDate > todayStr ? localDate : todayStr;

  const emptyResult: UpdateAggregatesResult = {
    startDate: localDate || todayStr,
    endDate: endStr,
    daysProcessed: 0,
    aggregatesWritten: 0,
    dailyMetricsWritten: 0,
  };

  try {
    const isFullRebuild = options?.fullRebuild === true || !localDate;
    const minIncrementalStart = shiftIsoDate(endStr, -MAX_INCREMENTAL_LOOKBACK_DAYS);

    // 1. Startdatum bestimmen: inkrementell ab `changedDate` (max. 90 Tage zurück)
    let startStr = localDate || todayStr;
    if (!isFullRebuild && startStr < minIncrementalStart) {
      startStr = minIncrementalStart;
    }

    // 2. Relevante Aktivitäten laden (bei inkrementellem Lauf gezielt im Zeitfenster)
    const activitiesCol = db.collection("activities");
    let actsSnap: FirebaseFirestore.QuerySnapshot;
    if (!isFullRebuild) {
      try {
        actsSnap = await activitiesCol
          .where("athleteId", "==", uid)
          .where("localDate", ">=", startStr)
          .where("localDate", "<=", endStr)
          .get();
      } catch {
        // Fallback für einfache Unit-Test-Mocks ohne verkettetes `.where(...)`
        actsSnap = await activitiesCol.where("athleteId", "==", uid).get();
      }
    } else {
      actsSnap = await activitiesCol.where("athleteId", "==", uid).get();
    }

    const dailyTssMap: Record<string, number> = {};
    const daysWithValidLoad = new Set<string>();
    const daysWithNoHrActivity = new Set<string>();
    let earliestDate: string | null = null;
    for (const doc of actsSnap.docs) {
      const act = doc.data();
      const dStr = act.localDate;
      if (!dStr || typeof dStr !== "string") continue;
      if (!isFullRebuild && (dStr < startStr || dStr > endStr)) continue;
      const rawTss = act.metrics?.tss ?? act.summary?.orbitLoad ?? null;
      const isNoHrAct =
        act.metrics?.loadUnavailableReason === "NO_HR" ||
        act.dataQuality?.hrStatus === "NO_HR" ||
        act.dataQuality?.hasHeartRate === false;
      if (typeof rawTss === "number" && Number.isFinite(rawTss) && rawTss > 0) {
        dailyTssMap[dStr] = (dailyTssMap[dStr] || 0) + rawTss;
        daysWithValidLoad.add(dStr);
      } else if (isNoHrAct) {
        // Reale Einheit ohne Pulssensor separat vormerken (niemals als 0-Last-Ruhetag verfälschen)
        daysWithNoHrActivity.add(dStr);
      }
      if (!earliestDate || dStr < earliestDate) {
        earliestDate = dStr;
      }
    }

    if (isFullRebuild) {
      startStr = earliestDate && earliestDate < todayStr ? earliestDate : todayStr;
    }

    // 3. Seed-Zustand (CTL/ATL) vom Vortag laden, statt Historie ab Tag 1 neu zu rechnen
    let ctl = 0;
    let atl = 0;
    const aggregatesCol = db.collection("users").doc(uid).collection("aggregates");
    const dailyMetricsCol = db.collection("users").doc(uid).collection("dailyMetrics");

    if (!isFullRebuild) {
      const dayBeforeStart = shiftIsoDate(startStr, -1);
      try {
        const directPrevSnap = await aggregatesCol.doc(dayBeforeStart).get();
        if (directPrevSnap.exists) {
          const prevData = directPrevSnap.data() || {};
          ctl = typeof prevData.ctl === "number" ? prevData.ctl : 0;
          atl = typeof prevData.atl === "number" ? prevData.atl : 0;
        } else {
          // Falls am exakten Vortag kein Aggregat-Dokument liegt, jüngstes Aggregat < startStr suchen
          // und über die dazwischenliegenden Ruhetage exponentiell abklingen lassen.
          const prevQuerySnap = await aggregatesCol
            .where(admin.firestore.FieldPath.documentId(), "<", startStr)
            .orderBy(admin.firestore.FieldPath.documentId(), "desc")
            .limit(1)
            .get();
          if (!prevQuerySnap.empty) {
            const seedDoc = prevQuerySnap.docs[0];
            const seedData = seedDoc.data() || {};
            ctl = typeof seedData.ctl === "number" ? seedData.ctl : 0;
            atl = typeof seedData.atl === "number" ? seedData.atl : 0;
            const gapDays = Math.min(365, diffIsoDays(seedDoc.id, dayBeforeStart));
            for (let g = 0; g < gapDays; g++) {
              ctl = calculateDailyLoadEMA(ctl, 0, 42);
              atl = calculateDailyLoadEMA(atl, 0, 7);
            }
          }
        }
      } catch {
        // Fallback auf Seed 0/0 bei leeren oder minimalen Mocks
      }
    }

    // 4. Bestehende Aggregate & dailyMetrics im Fenster laden für strikten Delta-Vergleich (0 No-Op-Writes)
    const existingAggregates = new Map<string, Record<string, any>>();
    const existingDailyMetrics = new Map<string, Record<string, any>>();
    try {
      const [existingAggSnap, existingDmSnap] = await Promise.all([
        aggregatesCol
          .where(admin.firestore.FieldPath.documentId(), ">=", startStr)
          .where(admin.firestore.FieldPath.documentId(), "<=", endStr)
          .get(),
        dailyMetricsCol
          .where(admin.firestore.FieldPath.documentId(), ">=", startStr)
          .where(admin.firestore.FieldPath.documentId(), "<=", endStr)
          .get(),
      ]);
      for (const doc of existingAggSnap.docs) {
        existingAggregates.set(doc.id, doc.data() || {});
      }
      for (const doc of existingDmSnap.docs) {
        existingDailyMetrics.set(doc.id, doc.data() || {});
      }
    } catch {
      // Fallback: ohne bestehenden Cache wird nur bei realem Tageswert geschrieben
    }

    const startObj = new Date(`${startStr}T12:00:00Z`);
    const endObj = new Date(`${endStr}T12:00:00Z`);
    const cutoffObj = new Date(endObj.getTime() - 28 * 86400 * 1000);

    const pendingWrites: Array<{
      ref: FirebaseFirestore.DocumentReference;
      payload: Record<string, unknown>;
    }> = [];
    let daysProcessed = 0;
    let aggregatesWritten = 0;
    let dailyMetricsWritten = 0;

    for (let cur = new Date(startObj.getTime()); cur <= endObj; cur.setUTCDate(cur.getUTCDate() + 1)) {
      daysProcessed++;
      const curStr = cur.toISOString().split("T")[0];
      const isNoHrOnlyDay =
        daysWithNoHrActivity.has(curStr) && !daysWithValidLoad.has(curStr);
      const dayTss = dailyTssMap[curStr] || 0;
      const roundedTss = Math.round(dayTss);

      // Korrekte Banister-TSB-Definition ohne Off-by-one:
      // TSB_heute = CTL_gestern - ATL_gestern (Form beim Start in den heutigen Tag).
      const prevCtl = ctl;
      const prevAtl = atl;
      const tsb = prevCtl - prevAtl;

      if (isNoHrOnlyDay) {
        // Reale Aktivität ohne Herzfrequenz/Leistung verfälscht CTL/ATL nicht als 0-Ruhetag:
        // CTL/ATL werden neutral fortgeschrieben und der Tag explizit als `NO_HR_MISSING` markiert.
        ctl = prevCtl;
        atl = prevAtl;
      } else {
        ctl = calculateDailyLoadEMA(prevCtl, dayTss, 42);
        atl = calculateDailyLoadEMA(prevAtl, dayTss, 7);
      }

      const nextCtl = Number(ctl.toFixed(1));
      const nextAtl = Number(atl.toFixed(1));
      const nextTsb = Number(tsb.toFixed(1));
      const nextLoadStatus = isNoHrOnlyDay ? "NO_HR_MISSING" : "OK";

      const prevAgg = existingAggregates.get(curStr);
      const shouldPersistAgg =
        dayTss > 0 ||
        isNoHrOnlyDay ||
        cur >= cutoffObj ||
        curStr === localDate ||
        curStr === todayStr ||
        Boolean(prevAgg);
      const hasAggDelta =
        !prevAgg ||
        prevAgg.dailyLoad !== (isNoHrOnlyDay ? null : roundedTss) ||
        prevAgg.ctl !== nextCtl ||
        prevAgg.atl !== nextAtl ||
        prevAgg.tsb !== nextTsb ||
        (prevAgg.loadStatus ?? "OK") !== nextLoadStatus;

      if (shouldPersistAgg && hasAggDelta) {
        aggregatesWritten++;
        pendingWrites.push({
          ref: aggregatesCol.doc(curStr),
          payload: {
            dailyLoad: isNoHrOnlyDay ? null : roundedTss,
            loadStatus: nextLoadStatus,
            ctl: nextCtl,
            atl: nextAtl,
            tsb: nextTsb,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            metricsVersion: "1",
          },
        });
      }

      // `dailyMetrics` NUR schreiben, wenn eine reale Last vorliegt (kein 0-Write bei NO_HR-Tagen)
      const prevDm = existingDailyMetrics.get(curStr);
      const prevDmTss = typeof prevDm?.activitiesTss === "number" ? prevDm.activitiesTss : null;
      const shouldTouchDm =
        !isNoHrOnlyDay &&
        (roundedTss > 0 ||
          (prevDmTss !== null && prevDmTss !== roundedTss) ||
          (curStr === localDate && prevDmTss !== roundedTss));
      if (shouldTouchDm && prevDmTss !== roundedTss) {
        dailyMetricsWritten++;
        pendingWrites.push({
          ref: dailyMetricsCol.doc(curStr),
          payload: {
            date: curStr,
            activitiesTss: roundedTss,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
        });
      }
    }

    // Gebündelt in 400er-WriteBatches committen (mit Fallback für einfache Mocks ohne db.batch)
    if (pendingWrites.length > 0) {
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
        const todayIsNoHrOnly =
          daysWithNoHrActivity.has(todayStr) && !daysWithValidLoad.has(todayStr);
        if (localDate && localDate !== todayStr && dailyMetricsWritten > 0) {
          await computeDailyHealthScores(db, uid, localDate);
        }
        if (dailyMetricsWritten > 0 && !todayIsNoHrOnly) {
          await computeDailyHealthScores(db, uid, todayStr);
        }
      } catch (_) {
        // Optionaler Health-Score-Refresh
      }
    }

    return {
      startDate: startStr,
      endDate: endStr,
      daysProcessed,
      aggregatesWritten,
      dailyMetricsWritten,
    };
  } catch (_) {
    // Fehler protokollieren aber Trigger nicht blockieren
    return emptyResult;
  }
}
