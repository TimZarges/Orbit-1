#!/usr/bin/env node
/**
 * @file scripts/seed_v2_dev_emulator.mjs
 * @description Reproduzierbares Dev-Seed-Skript für die lokale Firebase Emulator Suite
 * (ORBIT Version 2.0.0 — Phase 2.2).
 *
 * Was: Legt zwei verifizierte, aktiv miteinander verknüpfte Testkonten im lokalen
 * Emulator an (niemals gegen das Live-Projekt `orbit-app-mvp`!):
 *   1. Athleten-Testkonto (`athlet.dev@orbit-test.local`) für `ORBIT Dev` auf dem Pixel 10 Pro
 *   2. Trainer-Testkonto (`coach.dev@orbit-test.local`) für Safari (`localhost`)
 *   3. Aktive Verknüpfung (`coachLinks`), Coach-Dashboard-Eintrag, Schwellenwerte,
 *      Persönliche Bestleistungen, Leistungsdiagnostik/Zonen sowie 3 realistische
 *      Beispiel-Aktivitäten inkl. komprimierter 1-Hz-Telemetrie-Streams im Storage-Emulator.
 *
 * Warum: Ermöglicht reproduzierbare End-to-End-Tests zwischen Handy und Web, ohne
 * Tims produktives V1.0.3-Athletenkonto oder Live-Daten jemals zu berühren.
 */

import { createRequire } from "module";
import zlib from "zlib";

const require = createRequire(import.meta.url);
const admin = require("../functions/node_modules/firebase-admin");

// Harte Sicherheits-Schranke: Skript darf AUSSCHLIESSLICH gegen lokale Emulatoren laufen!
process.env.FIREBASE_AUTH_EMULATOR_HOST = process.env.FIREBASE_AUTH_EMULATOR_HOST || "127.0.0.1:9099";
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8081";
process.env.FIREBASE_STORAGE_EMULATOR_HOST = process.env.FIREBASE_STORAGE_EMULATOR_HOST || "127.0.0.1:9199";

const PROJECT_ID = "orbit-app-mvp";
const STORAGE_BUCKET = "orbit-app-mvp.firebasestorage.app";

export const DEV_TEST_ACCOUNTS = {
  athlete: {
    uid: "v2_dev_athlete_01",
    email: "athlet.dev@orbit-test.local",
    password: "OrbitDev2026!",
    firstName: "Lukas",
    lastName: "Testathlet",
    displayName: "Lukas Testathlet",
  },
  coach: {
    uid: "v2_dev_coach_01",
    email: "coach.dev@orbit-test.local",
    password: "OrbitDev2026!",
    firstName: "Katrin",
    lastName: "Testcoach",
    displayName: "Katrin Testcoach",
  },
};

/**
 * Legt einen verifizierten Nutzer im Auth-Emulator an oder aktualisiert ihn idempotent.
 */
async function upsertAuthUser(auth, account) {
  try {
    await auth.getUser(account.uid);
    await auth.updateUser(account.uid, {
      email: account.email,
      password: account.password,
      displayName: account.displayName,
      emailVerified: true,
    });
  } catch {
    // Falls unter derselben E-Mail bereits eine andere UID existiert, sauber bereinigen
    try {
      const existingByEmail = await auth.getUserByEmail(account.email);
      await auth.deleteUser(existingByEmail.uid);
    } catch {
      // Noch nicht vorhanden
    }
    await auth.createUser({
      uid: account.uid,
      email: account.email,
      password: account.password,
      displayName: account.displayName,
      emailVerified: true,
    });
  }
}

/**
 * Erzeugt realistische 1-Hz-Telemetrie-Streams und speichert sie GZIP-komprimiert im Storage-Emulator.
 */
async function saveDemoStream(bucket, athleteUid, activityId, durationSec, options) {
  const time = [];
  const heartRate = [];
  const power = [];
  const cadence = [];
  const speed = [];
  const altitude = [];
  const positionLat = [];
  const positionLng = [];
  const emptyNulls = [];

  for (let i = 0; i < durationSec; i++) {
    time.push(i);
    // Optional gezielte Puls-Lücken (> 5 %) einstreuen, um Datenqualitäts-Warnung zu demonstrieren
    const isHrDropout = options.hrDropoutRatio > 0 && (i % Math.round(1 / options.hrDropoutRatio) === 0);
    if (options.noHr || isHrDropout) {
      heartRate.push(null);
    } else if (options.peak10sWindow && i >= 600 && i < 612) {
      // 12 Sekunden konstantes 10s-Maximum (z. B. 188 bpm) für die Plausibilitätsprüfung
      heartRate.push(options.peak10sHr);
    } else {
      const wave = Math.round(Math.sin(i / 45) * 6);
      heartRate.push(options.baseHr + wave);
    }

    if (options.basePowerW) {
      const intervalBoost = (i % 300) < 120 ? 35 : -15;
      power.push(Math.max(80, options.basePowerW + intervalBoost + Math.round(Math.sin(i / 10) * 8)));
    } else {
      power.push(null);
    }

    cadence.push(options.baseCadence ?? null);
    speed.push(options.baseSpeedMps ? Number((options.baseSpeedMps + Math.sin(i / 30) * 0.25).toFixed(2)) : null);
    // Optional fehlende Höhe demonstrieren (GAP darf niemals normale Pace einsetzen!)
    altitude.push(options.noAltitude ? null : Number((115 + Math.sin(i / 90) * 24 + i * 0.015).toFixed(1)));
    // Realistische geschlossene GPX-Runde in Frankfurt (sichtbar als #CDFB17-Spur)
    const angle = (i / Math.max(1, durationSec)) * Math.PI * 2;
    positionLat.push(options.noGps ? null : Number((50.1109 + Math.sin(angle) * 0.012).toFixed(6)));
    positionLng.push(options.noGps ? null : Number((8.6821 + Math.cos(angle) * 0.018).toFixed(6)));
    emptyNulls.push(null);
  }

  const streamObj = {
    version: 1,
    sampleRateSec: 1,
    length: durationSec,
    time,
    heartRate,
    power,
    cadence,
    speed,
    altitude,
    positionLat,
    positionLng,
    temperature: emptyNulls,
    coreTemperature: emptyNulls,
    leftRightBalance: emptyNulls,
    stanceTime: emptyNulls,
    verticalOscillation: emptyNulls,
    stepLength: emptyNulls,
  };

  const streamsPath = `users/${athleteUid}/streams/${activityId}.json.gz`;
  const gzBuffer = zlib.gzipSync(Buffer.from(JSON.stringify(streamObj), "utf-8"));
  await bucket.file(streamsPath).save(gzBuffer, {
    contentType: "application/gzip",
    metadata: { contentEncoding: "gzip" },
  });
  return streamsPath;
}

/**
 * Führt den vollständigen, idempotenten Seed gegen den lokalen Firebase Emulator aus.
 */
async function main() {
  if (!admin.apps.length) {
    admin.initializeApp({
      projectId: PROJECT_ID,
      storageBucket: STORAGE_BUCKET,
    });
  }

  const auth = admin.auth();
  const db = admin.firestore();
  const bucket = admin.storage().bucket();

  const { athlete, coach } = DEV_TEST_ACCOUNTS;
  const now = admin.firestore.Timestamp.now();

  console.log("1/5 Lege verifizierte Dev-Testkonten im Auth-Emulator an...");
  await upsertAuthUser(auth, athlete);
  await upsertAuthUser(auth, coach);

  console.log("2/5 Schreibe Athleten- & Coach-Dokumente inkl. Schwellenwerte & PRs...");
  await db.collection("users").doc(coach.uid).set(
    {
      uid: coach.uid,
      email: coach.email,
      role: "TRAINER",
      trainerVerified: true,
      isAdmin: false,
      createdAt: now,
      profile: {
        displayName: coach.displayName,
        firstName: coach.firstName,
        lastName: coach.lastName,
        countryCode: "DE",
        coachBio: "Triathlon- & Ausdauertrainerin (ORBIT V2 Dev-Testkonto)",
      },
      settings: {
        language: "de",
        countryCode: "DE",
        experienceLevel: "EXPERT",
      },
      consents: {
        healthDataAccepted: true,
        acceptedAt: now,
        version: "2.0-dev",
      },
    },
    { merge: true }
  );

  await db.collection("users").doc(athlete.uid).set(
    {
      uid: athlete.uid,
      email: athlete.email,
      role: "ATHLETE",
      trainerVerified: false,
      isAdmin: false,
      coachId: coach.uid,
      authorizedCoachIds: [coach.uid],
      createdAt: now,
      profile: {
        displayName: athlete.displayName,
        firstName: athlete.firstName,
        lastName: athlete.lastName,
        countryCode: "DE",
        gender: "male",
        birthDate: "1994-05-14",
        heightCm: 182,
        weightKg: 74.5,
        sports: ["TRIATHLON", "BIKE", "RUN", "SWIM"],
        sportTypes: ["TRIATHLON", "BIKE", "RUN", "SWIM"],
        restingHrBpm: 46,
        maxHrBpm: 192,
      },
      thresholds: {
        restingHrBpm: 46,
        maxHrBpm: 192,
        maxHrSource: "PROFILE",
        measured10sMaxHrBpm: 188,
        lthrBpm: 172,
        lthrMeasuredAt: "2026-10-18",
        runThresholdPaceSecPerKm: 250,
        runThresholdMeasuredAt: "2026-10-18",
        swimThresholdPaceSecPer100m: 92,
        swimThresholdMeasuredAt: "2026-10-12",
        ftpWatts: 290,
        ftpMeasuredAt: "2026-10-20",
      },
      personalBests: {
        "5km": { timeSec: 1160, achievedAt: "2026-09-14", source: "DEVICE" },
        "10km": { timeSec: 2415, achievedAt: "2026-08-22", source: "DEVICE" },
        halfMarathon: { timeSec: 5385, achievedAt: "2024-04-14", source: "CALCULATED" },
      },
      settings: {
        language: "de",
        countryCode: "DE",
        experienceLevel: "EXPERT",
      },
      consents: {
        healthDataAccepted: true,
        acceptedAt: now,
        version: "2.0-dev",
      },
    },
    { merge: true }
  );

  // Schwellenwert-Historie anlegen
  await db
    .collection("users")
    .doc(athlete.uid)
    .collection("thresholdHistory")
    .doc("hist_2026_10")
    .set(
      {
        effectiveFrom: admin.firestore.Timestamp.fromDate(new Date("2026-10-20T08:00:00Z")),
        ftpW: 290,
        lthrBpm: 172,
        runThresholdPaceSecPerKm: 250,
        swimCssSecPer100m: 92,
        source: "FIELD_TEST",
      },
      { merge: true }
    );

  // Initiales V2-Leistungsdiagnostik- & Zonen-Dokument anlegen
  await db
    .collection("users")
    .doc(athlete.uid)
    .collection("diagnostics")
    .doc("zones")
    .set(
      {
        updatedByUid: athlete.uid,
        updatedByRole: "ATHLETE",
        isManuallyAdjusted: false,
        manuallyAdjustedAt: null,
        hrAnchorSource: "MEASURED_THRESHOLD",
        runPaceSource: "VDOT_CURRENT",
        thresholds: {
          restingHrBpm: 46,
          maxHrBpm: 192,
          measured10sMaxHrBpm: 188,
          lthrBpm: 172,
          lthrMeasuredAt: "2026-10-18",
          runThresholdPaceSecPerKm: 250,
          runThresholdMeasuredAt: "2026-10-18",
          ftpWatts: 290,
          ftpMeasuredAt: "2026-10-20",
        },
        updatedAt: now,
      },
      { merge: true }
    );

  console.log("3/5 Aktive Trainer-Athlet-Verknüpfung (coachLinks + coachDashboard) anlegen...");
  const linkId = `${athlete.uid}_${coach.uid}`;
  await db.collection("coachLinks").doc(linkId).set(
    {
      athleteId: athlete.uid,
      coachId: coach.uid,
      athleteName: athlete.displayName,
      athleteEmail: athlete.email,
      coachName: coach.displayName,
      coachEmail: coach.email,
      status: "ACTIVE",
      permissions: {
        activities: true,
        calendar: true,
        health: true,
      },
      createdAt: now,
      updatedAt: now,
    },
    { merge: true }
  );

  await db
    .collection("coachDashboard")
    .doc(coach.uid)
    .collection("athletes")
    .doc(athlete.uid)
    .set(
      {
        athleteId: athlete.uid,
        coachId: coach.uid,
        name: athlete.displayName,
        email: athlete.email,
        sport: "TRIATHLON",
        sports: ["TRIATHLON", "BIKE", "RUN", "SWIM"],
        formStatus: "BALANCED",
        ctl: 64.2,
        atl: 58.5,
        tsb: 5.7,
        compliance7d: 92,
        actualLoad7d: 420,
        plannedLoad7d: 455,
        unreadMessagesCount: 0,
        pendingProposalsCount: 0,
        latestActivity: {
          title: "Schwellen-Intervalle Rad (3×10 min)",
          sport: "BIKE",
          localDate: "2026-11-26",
        },
        updatedAt: now,
      },
      { merge: true }
    );

  console.log("4/5 Erstelle 3 realistische Beispiel-Aktivitäten inkl. 1-Hz-Streams im Storage-Emulator...");
  const demoActivities = [
    {
      id: "v2_dev_act_bike_01",
      sport: "BIKE",
      title: "Schwellen-Intervalle Rad (3×10 min)",
      localDate: "2026-11-26",
      startIso: "2026-11-26T07:30:00Z",
      movingTimeSec: 3600,
      elapsedTimeSec: 3780,
      distanceM: 34200,
      avgHr: 158,
      maxHr: 181,
      avgPowerW: 256,
      maxPowerW: 412,
      avgCadence: 89,
      elevationGainM: 420,
      tss: 84.5,
      np: 274,
      iff: 0.945,
      streamOpts: { baseHr: 158, basePowerW: 255, baseCadence: 89, baseSpeedMps: 9.5, hrDropoutRatio: 0 },
      dataQuality: {
        movingTimeSec: 3600,
        elapsedTimeSec: 3780,
        pausedTimeSec: 180,
        totalSamples: 3600,
        validHrSamples: 3600,
        missingHrSamples: 0,
        hrMissingPercent: 0,
        hasHeartRate: true,
        hasHrDropoutWarning: false,
        hrStatus: "COMPLETE",
        metricSources: {
          avgHr: "DEVICE",
          maxHr: "DEVICE",
          avgPowerW: "DEVICE",
          normalizedPowerW: "CALCULATED",
          orbitLoad: "CALCULATED",
          intensityFactor: "CALCULATED",
        },
      },
    },
    {
      id: "v2_dev_act_run_02",
      sport: "RUN",
      title: "Tempolauf mit Endbeschleunigung (10s-Peak)",
      localDate: "2026-11-24",
      startIso: "2026-11-24T17:15:00Z",
      movingTimeSec: 2700,
      elapsedTimeSec: 2760,
      distanceM: 10500,
      avgHr: 164,
      maxHr: 188,
      avgPaceSecPerKm: 257,
      avgCadence: 176,
      elevationGainM: 85,
      tss: 68.2,
      iff: 0.972,
      streamOpts: {
        baseHr: 164,
        baseCadence: 176,
        baseSpeedMps: 3.89,
        hrDropoutRatio: 0,
        peak10sWindow: true,
        peak10sHr: 188,
      },
      dataQuality: {
        movingTimeSec: 2700,
        elapsedTimeSec: 2760,
        pausedTimeSec: 60,
        totalSamples: 2700,
        validHrSamples: 2700,
        missingHrSamples: 0,
        hrMissingPercent: 0,
        hasHeartRate: true,
        hasHrDropoutWarning: false,
        hrStatus: "COMPLETE",
        metricSources: {
          avgHr: "DEVICE",
          maxHr: "DEVICE",
          avgPaceSecPerKm: "DEVICE",
          orbitLoad: "CALCULATED",
          intensityFactor: "CALCULATED",
        },
      },
    },
    {
      id: "v2_dev_act_run_03",
      sport: "RUN",
      title: "Grundlagenlauf (mit Puls-Lücken > 5 %)",
      localDate: "2026-11-22",
      startIso: "2026-11-22T09:00:00Z",
      movingTimeSec: 3000,
      elapsedTimeSec: 3120,
      distanceM: 9800,
      avgHr: 141,
      maxHr: 156,
      avgPaceSecPerKm: 306,
      avgCadence: 170,
      elevationGainM: 60,
      tss: 54.0,
      iff: 0.817,
      streamOpts: { baseHr: 141, baseCadence: 170, baseSpeedMps: 3.27, hrDropoutRatio: 0.1 },
      rpe2d: { effort: 4, feeling: 8 },
      dataQuality: {
        movingTimeSec: 3000,
        elapsedTimeSec: 3120,
        pausedTimeSec: 120,
        totalSamples: 3000,
        validHrSamples: 2700,
        missingHrSamples: 300,
        hrMissingPercent: 10.0,
        hasHeartRate: true,
        hasHrDropoutWarning: true,
        hrStatus: "DROPOUT_WARNING",
        metricSources: {
          avgHr: "CALCULATED",
          maxHr: "CALCULATED",
          avgPaceSecPerKm: "DEVICE",
          orbitLoad: "CALCULATED",
        },
      },
    },
    {
      id: "v2_dev_act_run_no_hr_04",
      sport: "RUN",
      title: "Laufband ohne Pulsgurt (NO_HR · ohne Höhe)",
      localDate: "2026-11-20",
      startIso: "2026-11-20T18:00:00Z",
      movingTimeSec: 1800,
      elapsedTimeSec: 1860,
      distanceM: 6400,
      avgPaceSecPerKm: 281,
      avgCadence: 174,
      tss: null,
      iff: null,
      streamOpts: {
        noHr: true,
        noAltitude: true,
        noGps: true,
        baseCadence: 174,
        baseSpeedMps: 3.55,
        hrDropoutRatio: 0,
      },
      dataQuality: {
        movingTimeSec: 1800,
        elapsedTimeSec: 1860,
        pausedTimeSec: 60,
        totalSamples: 1800,
        validHrSamples: 0,
        missingHrSamples: 1800,
        hrMissingPercent: 100.0,
        hasHeartRate: false,
        hasHrDropoutWarning: false,
        hrStatus: "NO_HR",
        metricSources: {
          avgPaceSecPerKm: "DEVICE",
        },
      },
    },
  ];

  for (const act of demoActivities) {
    // 1-Hz-Stream auf 900s Deckelung im Seed, damit Seed < 1s dauert, aber realistische 1-Hz-Daten liefert
    const streamLen = Math.min(act.movingTimeSec, 900);
    const streamsPath = await saveDemoStream(bucket, athlete.uid, act.id, streamLen, act.streamOpts);
    const docData = {
      athleteId: athlete.uid,
      coachId: coach.uid,
      startTimeUtc: admin.firestore.Timestamp.fromDate(new Date(act.startIso)),
      utcOffsetMinutes: 60,
      localDate: act.localDate,
      sport: act.sport,
      title: act.title,
      source: "DEMO",
      durationSec: act.movingTimeSec,
      movingTimeSec: act.movingTimeSec,
      elapsedTimeSec: act.elapsedTimeSec,
      distanceM: act.distanceM,
      summary: {
        ...(act.avgHr ? { avgHr: act.avgHr } : {}),
        ...(act.maxHr ? { maxHr: act.maxHr } : {}),
        ...(act.avgPowerW ? { avgPowerW: act.avgPowerW, maxPowerW: act.maxPowerW } : {}),
        ...(act.avgPaceSecPerKm ? { avgPaceSecPerKm: act.avgPaceSecPerKm } : {}),
        avgCadence: act.avgCadence,
        ...(act.elevationGainM ? { elevationGainM: act.elevationGainM } : {}),
        ...(typeof act.tss === "number" ? { orbitLoad: Math.round(act.tss) } : {}),
      },
      dataQuality: act.dataQuality,
      metrics: {
        quality: act.dataQuality.hasHeartRate ? "COMPLETE" : "INSUFFICIENT",
        tss: act.tss ?? null,
        ...(act.np ? { np: act.np } : {}),
        intensityFactor: act.iff ?? null,
        hrStatus: act.dataQuality.hrStatus,
      },
      ...(act.rpe2d ? { rpe2d: { ...act.rpe2d, updatedAt: now } } : {}),
      metricsVersion: "1",
      streamsPath,
      processing: { state: "READY" },
      createdAt: now,
    };

    await db.collection("activities").doc(act.id).set(docData, { merge: true });
    await db
      .collection("users")
      .doc(athlete.uid)
      .collection("activities")
      .doc(act.id)
      .set(docData, { merge: true });
  }

  console.log("4b/5 Erstelle 3 Coach-Trainingsvorlagen & 3 geplante Einheiten (inkl. heute) für Phase 2.5...");
  const todayDate = new Date();
  const formatIso = (d) => d.toISOString().split("T")[0];
  const addDays = (base, days) => {
    const copy = new Date(base.getTime());
    copy.setUTCDate(copy.getUTCDate() + days);
    return formatIso(copy);
  };

  const coachTemplates = [
    {
      id: "v2_dev_tpl_bike_threshold",
      ownerId: coach.uid,
      visibility: "SHARED_WITH_MY_ATHLETES",
      sport: "BIKE",
      title: "Schwellen-Intervalle 3×10 min (Z4)",
      description: "Saubere Trittfrequenz 88–92 rpm in den Intervallen, lockeres Ausfahren in Z1.",
      estimatedDurationSec: 3900,
      tags: ["Schwelle", "FTP", "Z4"],
      isFavorite: true,
      nutrition: {
        carbsGramsPerHour: 70,
        fluidsMlPerHour: 750,
        notes: "1 Gel vor Intervall 2, 1 Flasche Iso-Getränk",
      },
      structure: {
        schemaVersion: 1,
        sport: "BIKE",
        blocks: [
          {
            type: "step",
            role: "warmup",
            target: { type: "duration", durationSec: 900 },
            intensity: { type: "zone", low: 2, high: 2 },
          },
          {
            type: "repeat",
            count: 3,
            blocks: [
              {
                type: "step",
                role: "work",
                target: { type: "duration", durationSec: 600 },
                intensity: { type: "zone", low: 4, high: 4 },
              },
              {
                type: "step",
                role: "rest",
                target: { type: "duration", durationSec: 240 },
                intensity: { type: "zone", low: 1, high: 1 },
              },
            ],
          },
          {
            type: "step",
            role: "cooldown",
            target: { type: "duration", durationSec: 480 },
            intensity: { type: "zone", low: 1, high: 1 },
          },
        ],
      },
    },
    {
      id: "v2_dev_tpl_run_tempo",
      ownerId: coach.uid,
      visibility: "SHARED_WITH_MY_ATHLETES",
      sport: "RUN",
      title: "Tempolauf 4×6 min (Z4)",
      description: "Gleichmäßiges Schwellentempo ohne Überpacen in den ersten 2 Minuten.",
      estimatedDurationSec: 3240,
      tags: ["Lauf", "Schwelle", "MIT/HIT"],
      isFavorite: true,
      nutrition: {
        carbsGramsPerHour: 45,
        fluidsMlPerHour: 500,
        notes: "Wasser + Elektrolyte direkt nach der Einheit",
      },
      structure: {
        schemaVersion: 1,
        sport: "RUN",
        blocks: [
          {
            type: "step",
            role: "warmup",
            target: { type: "duration", durationSec: 720 },
            intensity: { type: "zone", low: 2, high: 2 },
          },
          {
            type: "repeat",
            count: 4,
            blocks: [
              {
                type: "step",
                role: "work",
                target: { type: "duration", durationSec: 360 },
                intensity: { type: "zone", low: 4, high: 4 },
              },
              {
                type: "step",
                role: "rest",
                target: { type: "duration", durationSec: 120 },
                intensity: { type: "zone", low: 1, high: 1 },
              },
            ],
          },
          {
            type: "step",
            role: "cooldown",
            target: { type: "duration", durationSec: 600 },
            intensity: { type: "zone", low: 1, high: 1 },
          },
        ],
      },
    },
    {
      id: "v2_dev_tpl_swim_css",
      ownerId: coach.uid,
      visibility: "SHARED_WITH_MY_ATHLETES",
      sport: "SWIM",
      title: "CSS-Technik & 8×100 m (Z3/Z4)",
      description: "Hoher Ellbogen, konstante Zuglänge und 15 s Pause zwischen den 100ern.",
      estimatedDurationSec: 2700,
      tags: ["Schwimmen", "CSS", "Technik"],
      isFavorite: false,
      nutrition: {
        carbsGramsPerHour: 30,
        fluidsMlPerHour: 500,
        notes: "Elektrolyt-Drink am Beckenrand griffbereit",
      },
      structure: {
        schemaVersion: 1,
        sport: "SWIM",
        blocks: [
          {
            type: "step",
            role: "warmup",
            target: { type: "duration", durationSec: 600 },
            intensity: { type: "zone", low: 1, high: 1 },
          },
          {
            type: "repeat",
            count: 8,
            blocks: [
              {
                type: "step",
                role: "work",
                target: { type: "duration", durationSec: 105 },
                intensity: { type: "zone", low: 4, high: 4 },
              },
              {
                type: "step",
                role: "rest",
                target: { type: "duration", durationSec: 30 },
                intensity: { type: "zone", low: 1, high: 1 },
              },
            ],
          },
          {
            type: "step",
            role: "cooldown",
            target: { type: "duration", durationSec: 420 },
            intensity: { type: "zone", low: 1, high: 1 },
          },
        ],
      },
    },
  ];

  for (const tpl of coachTemplates) {
    const { id, ...tplData } = tpl;
    await db
      .collection("workoutTemplates")
      .doc(id)
      .set({ ...tplData, createdAt: now, updatedAt: now }, { merge: true });
  }

  const plannedSeedItems = [
    {
      id: "v2_dev_planned_today_01",
      template: coachTemplates[0],
      localDate: addDays(todayDate, 0),
      plannedLoad: 78,
    },
    {
      id: "v2_dev_planned_tomorrow_02",
      template: coachTemplates[1],
      localDate: addDays(todayDate, 1),
      plannedLoad: 64,
    },
    {
      id: "v2_dev_planned_plus3_03",
      template: coachTemplates[2],
      localDate: addDays(todayDate, 3),
      plannedLoad: 52,
    },
  ];

  for (const item of plannedSeedItems) {
    await db
      .collection("plannedWorkouts")
      .doc(item.id)
      .set(
        {
          athleteId: athlete.uid,
          coachId: coach.uid,
          createdBy: coach.uid,
          localDate: item.localDate,
          sport: item.template.sport,
          title: item.template.title,
          description: item.template.description,
          plannedDurationSec: item.template.estimatedDurationSec,
          plannedLoad: item.plannedLoad,
          structure: item.template.structure,
          nutrition: item.template.nutrition,
          status: "PLANNED",
          templateId: item.template.id,
          createdAt: now,
          updatedAt: now,
        },
        { merge: true }
      );
  }

  console.log("5/5 Fertig! Lokale V2-Dev-Testumgebung erfolgreich initialisiert.");
  console.log("   -> Athlet (Pixel 10 Pro / ORBIT Dev):", athlete.email, "/", athlete.password);
  console.log("   -> Coach  (Safari / localhost:8085): ", coach.email, "/", coach.password);
}

main()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error("Fehler beim Seed des lokalen Emulators:", err);
    process.exit(1);
  });
