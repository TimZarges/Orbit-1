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
    // Realistische, erkennbare GPX-Runde in Frankfurt (je nach Aktivität leicht variiert)
    const t = i / Math.max(1, durationSec - 1);
    const angle = t * Math.PI * 2;
    if (options.noGps) {
      positionLat.push(null);
      positionLng.push(null);
    } else if (options.routeShape === "figure") {
      positionLat.push(Number((50.1109 + Math.sin(angle) * 0.015 + Math.sin(angle * 2) * 0.004).toFixed(6)));
      positionLng.push(Number((8.6821 + Math.cos(angle) * 0.022 + Math.sin(angle * 3) * 0.003).toFixed(6)));
    } else if (options.routeShape === "river") {
      positionLat.push(Number((50.1065 + Math.sin(angle) * 0.006 + Math.cos(angle * 2) * 0.003).toFixed(6)));
      positionLng.push(Number((8.6750 + Math.cos(angle) * 0.018).toFixed(6)));
    } else {
      positionLat.push(Number((50.1109 + Math.sin(angle) * 0.012).toFixed(6)));
      positionLng.push(Number((8.6821 + Math.cos(angle) * 0.018).toFixed(6)));
    }
    emptyNulls.push(null);
  }

  // Kompakte GPX-Vorschau (max. 48 Punkte) für COROS-artige Kachel-Vorschauen
  let gpxPreviewPoints = null;
  if (!options.noGps && positionLat.length >= 2) {
    const maxPts = 48;
    const step = (positionLat.length - 1) / (maxPts - 1);
    gpxPreviewPoints = [];
    for (let k = 0; k < maxPts; k++) {
      const idx = Math.min(positionLat.length - 1, Math.round(k * step));
      gpxPreviewPoints.push({
        lat: Number(positionLat[idx].toFixed(5)),
        lng: Number(positionLng[idx].toFixed(5)),
      });
    }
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
  return { streamsPath, gpxPreviewPoints };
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
      trainingContext: {
        weeklyAvailability: {
          "1": { weekday: 1, available: true, maxMinutes: 60, preferredSlot: "EVENING" },
          "2": { weekday: 2, available: true, maxMinutes: 90, preferredSlot: "EVENING" },
          "3": { weekday: 3, available: true, maxMinutes: 90, preferredSlot: "MORNING" },
          "4": { weekday: 4, available: true, maxMinutes: 90, preferredSlot: "EVENING" },
          "5": { weekday: 5, available: false, maxMinutes: 0, preferredSlot: "FLEXIBLE" },
          "6": { weekday: 6, available: true, maxMinutes: 180, preferredSlot: "MORNING" },
          "7": { weekday: 7, available: true, maxMinutes: 150, preferredSlot: "MORNING" },
        },
        facilities: [
          "INDOOR_TRAINER",
          "ROAD_BIKE",
          "POOL_25M",
          "RUNNING_TRACK",
          "HILLS_MOUNTAINS",
        ],
        equipmentNotes: "Powermeter am Rennrad, Vereinsschwimmen Di/Do 19:00",
        homeLocation: { city: "München", lat: 48.1351, lng: 11.5820 },
        awayLocations: [
          {
            id: "away_mallorca_camp",
            city: "Mallorca Trainingslager",
            fromDateIso: new Date(Date.now() + 86400000).toISOString().split("T")[0],
            toDateIso: new Date(Date.now() + 4 * 86400000).toISOString().split("T")[0],
            facilities: ["ROAD_BIKE", "HILLS_MOUNTAINS", "OPEN_WATER"],
            note: "Leih-Rennrad vor Ort, Fokus auf lange Bergetappen",
          },
          {
            id: "away_berlin_trip",
            city: "Berlin Dienstreise",
            fromDateIso: new Date(Date.now() + 10 * 86400000).toISOString().split("T")[0],
            toDateIso: new Date(Date.now() + 12 * 86400000).toISOString().split("T")[0],
            facilities: ["GYM_STRENGTH", "TREADMILL"],
            note: "Nur Hotel-Laufband & Krafttraining morgens möglich",
          },
        ],
        alternativeLocation: {
          city: "Mallorca Trainingslager",
          fromDateIso: new Date(Date.now() + 86400000).toISOString().split("T")[0],
          toDateIso: new Date(Date.now() + 4 * 86400000).toISOString().split("T")[0],
        },
        useAlternativeLocation: true,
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
      laps: [
        { lapIndex: 0, startSec: 0, durationSec: 600, distanceM: 4800, avgHr: 132, avgWatts: 180, avgCadence: 88, avgSpeedMps: 8.0 },
        { lapIndex: 1, startSec: 600, durationSec: 600, distanceM: 6100, avgHr: 168, avgWatts: 288, avgCadence: 92, avgSpeedMps: 10.17 },
        { lapIndex: 2, startSec: 1200, durationSec: 300, distanceM: 2300, avgHr: 138, avgWatts: 165, avgCadence: 85, avgSpeedMps: 7.67 },
        { lapIndex: 3, startSec: 1500, durationSec: 600, distanceM: 6150, avgHr: 171, avgWatts: 292, avgCadence: 91, avgSpeedMps: 10.25 },
        { lapIndex: 4, startSec: 2100, durationSec: 300, distanceM: 2250, avgHr: 140, avgWatts: 160, avgCadence: 84, avgSpeedMps: 7.5 },
        { lapIndex: 5, startSec: 2400, durationSec: 600, distanceM: 6200, avgHr: 174, avgWatts: 296, avgCadence: 90, avgSpeedMps: 10.33 },
        { lapIndex: 6, startSec: 3000, durationSec: 600, distanceM: 6400, avgHr: 135, avgWatts: 172, avgCadence: 87, avgSpeedMps: 8.2 },
      ],
      streamOpts: { baseHr: 158, basePowerW: 255, baseCadence: 89, baseSpeedMps: 9.5, hrDropoutRatio: 0, routeShape: "figure" },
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
      laps: [
        { lapIndex: 0, startSec: 0, durationSec: 600, distanceM: 2050, avgHr: 142, avgCadence: 170, avgSpeedMps: 3.42 },
        { lapIndex: 1, startSec: 600, durationSec: 600, distanceM: 2380, avgHr: 166, avgCadence: 176, avgSpeedMps: 3.97 },
        { lapIndex: 2, startSec: 1200, durationSec: 600, distanceM: 2420, avgHr: 171, avgCadence: 178, avgSpeedMps: 4.03 },
        { lapIndex: 3, startSec: 1800, durationSec: 600, distanceM: 2450, avgHr: 177, avgCadence: 180, avgSpeedMps: 4.08 },
        { lapIndex: 4, startSec: 2400, durationSec: 300, distanceM: 1200, avgHr: 184, avgCadence: 184, avgSpeedMps: 4.00 },
      ],
      streamOpts: {
        baseHr: 164,
        baseCadence: 176,
        baseSpeedMps: 3.89,
        hrDropoutRatio: 0,
        peak10sWindow: true,
        peak10sHr: 188,
        routeShape: "river",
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

  const gpxPreviewByActivityId = {};
  for (const act of demoActivities) {
    // 1-Hz-Stream auf 900s Deckelung im Seed, damit Seed < 1s dauert, aber realistische 1-Hz-Daten liefert
    const streamLen = Math.min(act.movingTimeSec, 900);
    const { streamsPath, gpxPreviewPoints } = await saveDemoStream(
      bucket,
      athlete.uid,
      act.id,
      streamLen,
      act.streamOpts
    );
    if (gpxPreviewPoints) {
      gpxPreviewByActivityId[act.id] = gpxPreviewPoints;
    }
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
      ...(act.laps ? { laps: act.laps } : {}),
      ...(gpxPreviewPoints ? { gpxPreviewPoints } : {}),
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
            type: "STEP",
            role: "WARMUP",
            target: { durationSec: 900 },
            intensity: { kind: "ZONE", zone: 2 },
          },
          {
            type: "REPEAT",
            count: 3,
            blocks: [
              {
                type: "STEP",
                role: "WORK",
                target: { durationSec: 600 },
                intensity: { kind: "ZONE", zone: 4 },
              },
              {
                type: "STEP",
                role: "REST",
                target: { durationSec: 240 },
                intensity: { kind: "ZONE", zone: 1 },
              },
            ],
          },
          {
            type: "STEP",
            role: "COOLDOWN",
            target: { durationSec: 480 },
            intensity: { kind: "ZONE", zone: 1 },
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
            type: "STEP",
            role: "WARMUP",
            target: { durationSec: 720 },
            intensity: { kind: "ZONE", zone: 2 },
          },
          {
            type: "REPEAT",
            count: 4,
            blocks: [
              {
                type: "STEP",
                role: "WORK",
                target: { durationSec: 360 },
                intensity: { kind: "ZONE", zone: 4 },
              },
              {
                type: "STEP",
                role: "REST",
                target: { durationSec: 120 },
                intensity: { kind: "ZONE", zone: 1 },
              },
            ],
          },
          {
            type: "STEP",
            role: "COOLDOWN",
            target: { durationSec: 600 },
            intensity: { kind: "ZONE", zone: 1 },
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
            type: "STEP",
            role: "WARMUP",
            target: { durationSec: 600 },
            intensity: { kind: "ZONE", zone: 1 },
          },
          {
            type: "REPEAT",
            count: 8,
            blocks: [
              {
                type: "STEP",
                role: "WORK",
                target: { durationSec: 105 },
                intensity: { kind: "ZONE", zone: 4 },
              },
              {
                type: "STEP",
                role: "REST",
                target: { durationSec: 30 },
                intensity: { kind: "ZONE", zone: 1 },
              },
            ],
          },
          {
            type: "STEP",
            role: "COOLDOWN",
            target: { durationSec: 420 },
            intensity: { kind: "ZONE", zone: 1 },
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

  // Repräsentative offizielle ORBIT-Katalog-Vorlagen (Rad R 03/14/21/40 & Lauf L 11/14/21/27/32)
  const bikeStep = (role, sec, ftpLow, ftpHigh, cadLow, cadHigh, note) => ({
    type: "STEP",
    role,
    target: { durationSec: sec },
    intensity: { kind: "PCT_FTP", low: ftpLow, high: ftpHigh },
    ...(cadLow && cadHigh ? { cadence: { low: cadLow, high: cadHigh } } : {}),
    ...(note ? { note } : {}),
  });
  const bikeWarmup = (min = 10, note = "Lockeres Fahren Cad. > 85") =>
    bikeStep("WARMUP", min * 60, 55, 75, 85, 100, note);
  const bikeCooldown = (min = 10, note = "Lockeres Ausfahren Cad. > 85") =>
    bikeStep("COOLDOWN", min * 60, 55, 75, 85, 100, note);
  const bikeEasy = (sec, note = "Lockeres Fahren Cad. > 85") =>
    bikeStep("REST", sec, 55, 75, 85, 100, note);
  const runTime = (role, sec, low, high, note) => ({
    type: "STEP",
    role,
    target: { durationSec: sec },
    intensity: { kind: "PCT_VVO2MAX", low, high },
    ...(note ? { note } : {}),
  });
  const runDist = (role, meters, low, high, note) => ({
    type: "STEP",
    role,
    target: { distanceM: meters },
    intensity: { kind: "PCT_VVO2MAX", low, high },
    ...(note ? { note } : {}),
  });
  const runWarmup = (withDrills = false) =>
    runTime(
      "WARMUP",
      600,
      50,
      55,
      withDrills
        ? "Einlaufen mit Mobilisation + Technikdrills (< 75 % HFmax)"
        : "Einlaufen mit Mobilisation (< 75 % HFmax)"
    );
  const runCooldown = (min = 10) =>
    runTime("COOLDOWN", min * 60, 50, 55, "Lockeres Auslaufen (< 75 % HFmax)");

  const pyramidUpBlocks = [
    ...[5, 10, 15].flatMap((s) => [
      bikeStep("WORK", s, 180, 220, null, null, `${s}" Allout-Sprint (Max.)`),
      bikeEasy(60 - s, `${60 - s}" Rec.`),
    ]),
    ...[20, 25].flatMap((s) => [
      bikeStep("WORK", s, 150, 150, null, null, `${s}" bei 1'-Leistung (150 % FTP)`),
      bikeEasy(60 - s, `${60 - s}" Rec.`),
    ]),
    ...[30, 35, 40, 45, 50].flatMap((s) => [
      bikeStep("WORK", s, 120, 120, null, null, `${s}" bei VO2max-Leistung (120 % FTP)`),
      bikeEasy(60 - s, `${60 - s}" Rec.`),
    ]),
  ];
  const pyramidDownBlocks = [
    ...[50, 45, 40, 35, 30].flatMap((s) => [
      bikeStep("WORK", s, 120, 120, null, null, `${s}" bei VO2max-Leistung (120 % FTP)`),
      bikeEasy(60 - s, `${60 - s}" Rec.`),
    ]),
    ...[25, 20].flatMap((s) => [
      bikeStep("WORK", s, 150, 150, null, null, `${s}" bei 1'-Leistung (150 % FTP)`),
      bikeEasy(60 - s, `${60 - s}" Rec.`),
    ]),
    ...[15, 10, 5].flatMap((s) => [
      bikeStep("WORK", s, 180, 220, null, null, `${s}" Allout-Sprint (Max.)`),
      bikeEasy(60 - s, `${60 - s}" Rec.`),
    ]),
  ];

  const catalogTemplates = [
    {
      id: "pdf_r_03",
      code: "R 03",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "BIKE",
      title: "FatMax Dauerfahrt 60 min",
      description:
        "Warm up 10' Cad. > 85 (55–75 % FTP) · Hauptteil 60' FatMax mit Cad. 80–100 bei 75–80 % FTP · Cool down 10' Cad. > 85.",
      estimatedDurationSec: 4800,
      tags: ["R 03", "ORBIT Katalog", "FatMax", "Fettstoffwechsel", "GA1/GA2"],
      structure: {
        schemaVersion: 1,
        sport: "BIKE",
        blocks: [
          bikeWarmup(10),
          bikeStep("MAIN", 3600, 75, 80, 80, 100, "FatMax Cad. 80–100"),
          bikeCooldown(10),
        ],
      },
    },
    {
      id: "pdf_r_14",
      code: "R 14",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "BIKE",
      title: "Kraft-Antritte stehend 8 x 1'30\" (Cad. 60)",
      description:
        "Warm up 10' Cad. > 85 · Hauptteil 40': 8 x (1'30\" stehend Cad. 60 @ 100–110 % FTP + 3'30\" Rec.) · Cool down 10' Cad. > 85.",
      estimatedDurationSec: 3600,
      tags: ["R 14", "ORBIT Katalog", "Stehend", "Cad. 60", "Schwelle"],
      structure: {
        schemaVersion: 1,
        sport: "BIKE",
        blocks: [
          bikeWarmup(10),
          {
            type: "REPEAT",
            count: 8,
            blocks: [
              bikeStep("WORK", 90, 100, 110, 58, 64, "1'30\" stehend im Wiegetritt Cad. 60"),
              bikeEasy(210, "3'30\" Recovery locker sitzen"),
            ],
          },
          bikeCooldown(10),
        ],
      },
    },
    {
      id: "pdf_r_21",
      code: "R 21",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "BIKE",
      title: "VO2max Klassiker 4 x 4' (110 % FTP)",
      description:
        "Warm up 10' Cad. > 85 · Hauptteil 28': 4 x 4' mit Cad. > 90 bei 110 % FTP; 4' Pause locker Treten · Cool down 10' Cad. > 85.",
      estimatedDurationSec: 2880,
      tags: ["R 21", "ORBIT Katalog", "VO2max", "4x4", "110% FTP"],
      structure: {
        schemaVersion: 1,
        sport: "BIKE",
        blocks: [
          bikeWarmup(10),
          {
            type: "REPEAT",
            count: 3,
            blocks: [
              bikeStep("WORK", 240, 110, 110, 90, 102, "4' VO2max Intervall Cad. > 90 (110 % FTP)"),
              bikeEasy(240, "4' Pause locker Treten"),
            ],
          },
          bikeStep("WORK", 240, 110, 110, 90, 102, "4' VO2max Intervall Cad. > 90 (110 % FTP)"),
          bikeCooldown(10),
        ],
      },
    },
    {
      id: "pdf_r_40",
      code: "R 40",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "BIKE",
      title: "23' Intensitäts-Pyramide (5\"–60\"–5\") + 20' Zeitfahren",
      description:
        "Warm up 10–20' · Hauptteil: 23' Pyramide (5\"/55\" bis 60\"/60\" und symmetrisch zurück) + 10' locker + 20' Zeitfahren @ 90 % FTP · Cool down 10'.",
      estimatedDurationSec: 4680,
      tags: ["R 40", "ORBIT Katalog", "Pyramide", "Zeitfahren", "Anaerob", "Härtetest"],
      structure: {
        schemaVersion: 1,
        sport: "BIKE",
        blocks: [
          bikeWarmup(15, "10–20' lockeres Fahren Cad. > 85"),
          ...pyramidUpBlocks,
          bikeStep("WORK", 55, 100, 100, null, null, "55\" bei 100 % FTP"),
          bikeEasy(5, "5\" Rec."),
          bikeStep("WORK", 60, 100, 100, null, null, "60\" Pyramidenspitze bei 100 % FTP"),
          bikeEasy(60, "60\" Rec."),
          bikeStep("WORK", 55, 100, 100, null, null, "55\" bei 100 % FTP"),
          bikeEasy(5, "5\" Rec."),
          ...pyramidDownBlocks,
          bikeEasy(600, "10' lockeres Fahren Cad. > 85"),
          bikeStep("WORK", 1200, 90, 90, 85, 95, "20' Zeitfahren (90 % FTP)"),
          bikeCooldown(10),
        ],
      },
    },
    {
      id: "pdf_l_11",
      code: "L 11",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "RUN",
      title: "1000 m Schwellen-/VO2max-Intervalle (85–90 % vVO2max)",
      description:
        "Warm up 10' Einlaufen mit Mobilisation · Hauptteil: 1000 m Intervalle @ 85–90 % vVO2max (90–95 % HFmax); Pause 4–5' · Cool down 10' lockeres Laufen.",
      estimatedDurationSec: 3835,
      tags: ["L 11", "ORBIT Katalog", "1000m", "Schwelle", "85-90% vVO2max"],
      structure: {
        schemaVersion: 1,
        sport: "RUN",
        blocks: [
          runWarmup(false),
          {
            type: "REPEAT",
            count: 5,
            blocks: [
              runDist("WORK", 1000, 85, 90, "1000 m Intervall (85–90 % vVO2max · 90–95 % HFmax)"),
              runTime("REST", 270, 50, 55, "4–5' aktive Erholungspause"),
            ],
          },
          runCooldown(10),
        ],
      },
    },
    {
      id: "pdf_l_14",
      code: "L 14",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "RUN",
      title: "4 x (1600 m @ 80 % + 800 m @ 90 %) + 6 x 200 m schnell",
      description:
        "Warm up 10' · Hauptteil: 4 x (1600 m @ 80 % vVO2max + 800 m @ 90 % vVO2max) + 6 x 200 m schnell, jeweils 100 m Trabpause · Cool down 10'.",
      estimatedDurationSec: 4790,
      tags: ["L 14", "ORBIT Katalog", "Kombi", "1600m", "800m", "200m"],
      structure: {
        schemaVersion: 1,
        sport: "RUN",
        blocks: [
          runWarmup(false),
          {
            type: "REPEAT",
            count: 4,
            blocks: [
              runDist("WORK", 1600, 80, 80, "1600 m @ 80 % vVO2max"),
              runDist("REST", 100, 50, 55, "100 m Trabpause"),
              runDist("WORK", 800, 90, 90, "800 m @ 90 % vVO2max"),
              runDist("REST", 100, 50, 55, "100 m Trabpause"),
            ],
          },
          {
            type: "REPEAT",
            count: 6,
            blocks: [
              runDist("WORK", 200, 105, 110, "200 m schnell"),
              runDist("REST", 100, 50, 55, "100 m Trabpause"),
            ],
          },
          runCooldown(10),
        ],
      },
    },
    {
      id: "pdf_l_21",
      code: "L 21",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "RUN",
      title: "Schnelligkeitsausdauer 10 x 200 m (110 % vVO2max)",
      description:
        "Warm up 10' + Technikdrills · Hauptteil: 10 x 200 m @ 110 % vVO2max (bis 100 % HFmax); Pause 100 m Trabpause · Cool down 10' lockeres Laufen.",
      estimatedDurationSec: 2040,
      tags: ["L 21", "ORBIT Katalog", "200m", "110% vVO2max", "Bahn"],
      structure: {
        schemaVersion: 1,
        sport: "RUN",
        blocks: [
          runWarmup(true),
          {
            type: "REPEAT",
            count: 10,
            blocks: [
              runDist("WORK", 200, 110, 110, "200 m @ 110 % vVO2max"),
              runDist("REST", 100, 50, 55, "100 m Trabpause"),
            ],
          },
          runCooldown(10),
        ],
      },
    },
    {
      id: "pdf_l_27",
      code: "L 27",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "RUN",
      title: "Fast-Start 4 x 4' (15–30\" Sprint @ 120 % + Rest @ 90–100 %)",
      description:
        "Warm up 10' + Technikdrills · Hauptteil: 4 x 4' (erste 15–30\" / 100–200 m Sprint @ 120 % vVO2max + Rest @ 90–100 % vVO2max) mit 4' Trabpause · Cool down 10'.",
      estimatedDurationSec: 3120,
      tags: ["L 27", "ORBIT Katalog", "4x4", "Fast-Start", "VO2max", "120/100%"],
      structure: {
        schemaVersion: 1,
        sport: "RUN",
        blocks: [
          runWarmup(true),
          {
            type: "REPEAT",
            count: 4,
            blocks: [
              runTime("WORK", 25, 118, 122, "15–30\" (100–200 m) Antritt @ 120 % vVO2max"),
              runTime("WORK", 215, 90, 100, "3'35\" Halten @ 90–100 % vVO2max"),
              runTime("REST", 240, 50, 56, "4' Trabpause"),
            ],
          },
          runCooldown(10),
        ],
      },
    },
    {
      id: "pdf_l_32",
      code: "L 32",
      ownerId: "orbit_catalog",
      visibility: "PUBLIC",
      isSystemTemplate: true,
      isFavorite: false,
      sport: "RUN",
      title: "20\"/10\" Sprint-Leiter (8x – 6x – 4x – 2x mit je 5' locker)",
      description:
        "Warm up 10' + Technikdrills · Hauptteil: 8 x (20\" Sprint + 10\" locker) + 5' locker + 6 x (20\"/10\") + 5' locker + 4 x (20\"/10\") + 5' locker + 2 x (20\"/10\") · Cool down 10'.",
      estimatedDurationSec: 2700,
      tags: ["L 32", "ORBIT Katalog", "20/10", "Tabata-Leiter", "Sprint", "VO2max"],
      structure: {
        schemaVersion: 1,
        sport: "RUN",
        blocks: [
          runWarmup(true),
          ...[8, 6, 4, 2].flatMap((rep, idx) => [
            {
              type: "REPEAT",
              count: rep,
              blocks: [
                runTime("WORK", 20, 115, 125, "20\" Sprint"),
                runTime("REST", 10, 50, 55, "10\" locker"),
              ],
            },
            ...(idx < 3 ? [runTime("REST", 300, 52, 58, "5' locker laufen")] : []),
          ]),
          runCooldown(10),
        ],
      },
    },
  ];

  for (const catTpl of catalogTemplates) {
    const { id, ...catData } = catTpl;
    await db
      .collection("workoutTemplates")
      .doc(id)
      .set({ ...catData, createdAt: now, updatedAt: now }, { merge: true });
  }

  // Montag der aktuellen ISO-Kalenderwoche berechnen, damit R 14 & L 21
  // unabhängig vom Ausführungstag garantiert in der aktuellen Woche liegen.
  const utcDay = todayDate.getUTCDay(); // 0 = Sonntag, 1 = Montag .. 6 = Samstag
  const diffToMonday = utcDay === 0 ? -6 : 1 - utcDay;
  const currentWeekMonday = new Date(todayDate.getTime());
  currentWeekMonday.setUTCDate(currentWeekMonday.getUTCDate() + diffToMonday);

  const catalogR14 = catalogTemplates.find((t) => t.code === "R 14");
  const catalogL21 = catalogTemplates.find((t) => t.code === "L 21");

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
    {
      id: "v2_dev_planned_cat_r14",
      template: catalogR14,
      templateCode: "R 14",
      localDate: addDays(currentWeekMonday, 1),
      plannedLoad: 74,
    },
    {
      id: "v2_dev_planned_cat_l21",
      template: catalogL21,
      templateCode: "L 21",
      localDate: addDays(currentWeekMonday, 4),
      plannedLoad: 58,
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
          ...(item.template.nutrition ? { nutrition: item.template.nutrition } : {}),
          ...(item.templateCode ? { templateCode: item.templateCode } : {}),
          status: "PLANNED",
          templateId: item.template.id,
          createdAt: now,
          updatedAt: now,
        },
        { merge: true }
      );
  }

  console.log("4c/5 Erstelle 1:1 Chat (inkl. Einheits-Karten), Aktivitäts-Kommentare & Mitteilungen für Phase 2.6...");
  const chatId = `${athlete.uid}_${coach.uid}`;
  const chatRef = db.collection("chats").doc(chatId);
  const tMinus3h = admin.firestore.Timestamp.fromDate(new Date(Date.now() - 3 * 3600 * 1000));
  const tMinus2h = admin.firestore.Timestamp.fromDate(new Date(Date.now() - 2 * 3600 * 1000));
  const tMinus1h = admin.firestore.Timestamp.fromDate(new Date(Date.now() - 1 * 3600 * 1000));
  const tMinus20m = admin.firestore.Timestamp.fromDate(new Date(Date.now() - 20 * 60 * 1000));

  await chatRef.set(
    {
      athleteId: athlete.uid,
      coachId: coach.uid,
      athleteName: athlete.displayName,
      coachName: coach.displayName,
      participants: [athlete.uid, coach.uid],
      status: "ACTIVE",
      lastMessage: {
        text: "Super Pacing im dritten Intervall! Schau dir heute die 4×4 min Schwelle an.",
        senderId: coach.uid,
        sentAt: tMinus20m,
        type: "WORKOUT_SHARE",
      },
      unreadCount: {
        [athlete.uid]: 1,
        [coach.uid]: 0,
      },
      updatedAt: tMinus20m,
    },
    { merge: true }
  );

  const seedMessages = [
    {
      id: "v2_dev_msg_01",
      senderId: athlete.uid,
      type: "TEXT",
      status: "SENT",
      text: "Hallo Coach! Die Beine fühlen sich nach dem Ruhetag richtig gut an.",
      createdAt: tMinus3h,
    },
    {
      id: "v2_dev_msg_02",
      senderId: athlete.uid,
      type: "ACTIVITY_SHARE",
      status: "SENT",
      text: "Hier meine Schwellen-Einheit von gestern – der Puls blieb im 3. Block stabil.",
      attachedActivityId: "v2_dev_act_bike_01",
      activityShare: {
        activityId: "v2_dev_act_bike_01",
        title: "Schwellen-Intervalle Rad (3×10 min)",
        sport: "BIKE",
        date: "2026-11-26",
        durationSec: 3600,
        distanceM: 34200,
        avgPowerW: 256,
        avgHr: 158,
        ...(gpxPreviewByActivityId["v2_dev_act_bike_01"]
          ? { gpxPreviewPoints: gpxPreviewByActivityId["v2_dev_act_bike_01"] }
          : {}),
      },
      createdAt: tMinus2h,
    },
    {
      id: "v2_dev_msg_03",
      senderId: coach.uid,
      type: "TEXT",
      status: "SENT",
      text: "Starkes aerobes Decoupling unter 3 %! Achte heute auf 75 g KH/h ab Minute 20.",
      createdAt: tMinus1h,
    },
    {
      id: "v2_dev_msg_04",
      senderId: coach.uid,
      type: "WORKOUT_SHARE",
      status: "SENT",
      text: "Super Pacing im dritten Intervall! Schau dir heute die 4×4 min Schwelle an.",
      attachedPlannedWorkoutId: "v2_dev_planned_today_01",
      plannedWorkoutShare: {
        plannedWorkoutId: "v2_dev_planned_today_01",
        title: coachTemplates[0].title,
        sport: coachTemplates[0].sport,
        date: addDays(todayDate, 0),
        plannedDurationSec: coachTemplates[0].estimatedDurationSec,
        plannedLoad: 78,
      },
      createdAt: tMinus20m,
    },
  ];

  for (const msg of seedMessages) {
    const { id, ...msgData } = msg;
    await chatRef.collection("messages").doc(id).set(msgData, { merge: true });
  }

  // 2 realistische Kommentare direkt an der Beispiel-Rad-Aktivität
  const actCommentsCol = db
    .collection("activities")
    .doc("v2_dev_act_bike_01")
    .collection("comments");
  await actCommentsCol.doc("v2_dev_cmt_01").set(
    {
      authorId: coach.uid,
      authorName: coach.displayName,
      authorRole: "TRAINER",
      text: "Sehr sauber gepaced! Die 274 W NP zeigen, dass die FTP stabil nach oben geht.",
      sharedToChat: true,
      chatId,
      createdAt: tMinus1h,
    },
    { merge: true }
  );
  await actCommentsCol.doc("v2_dev_cmt_02").set(
    {
      authorId: athlete.uid,
      authorName: athlete.displayName,
      authorRole: "ATHLETE",
      text: "Danke! Mit 75 g KH/h hatte ich im letzten Block noch spürbar Reserven.",
      sharedToChat: false,
      createdAt: tMinus20m,
    },
    { merge: true }
  );

  // In-App-Mitteilungen für Athlet & Coach (Phase 2.6)
  const athleteNotifications = [
    {
      id: "v2_dev_notif_ath_chat",
      type: "CHAT_MESSAGE",
      title: `Neue Nachricht von ${coach.displayName}`,
      titleEn: `New message from ${coach.displayName}`,
      body: "Super Pacing im dritten Intervall! Schau dir heute die 4×4 min Schwelle an.",
      bodyEn: "Great pacing in the third interval! Check today's 4×4 min threshold workout.",
      route: `/chat/${chatId}?athleteId=${athlete.uid}&name=${encodeURIComponent(coach.displayName)}`,
      targetId: chatId,
      targetType: "CHAT",
      read: false,
      isRead: false,
      createdAt: tMinus20m,
    },
    {
      id: "v2_dev_notif_ath_pr",
      type: "PR_ACHIEVED",
      title: "Neue Bestleistung erkannt (10 km)",
      titleEn: "New personal best detected (10 km)",
      body: "Tempolauf mit Endbeschleunigung: Neue Bestzeit auf 5 km & 10 km erkannt.",
      bodyEn: "Tempo run with fast finish: New 5 km & 10 km personal best detected.",
      route: "/activities/v2_dev_act_run_02",
      targetId: "v2_dev_act_run_02",
      targetType: "ACTIVITY",
      read: false,
      isRead: false,
      createdAt: tMinus1h,
    },
    {
      id: "v2_dev_notif_ath_plan",
      type: "WORKOUT_PLANNED",
      title: "Neues Training eingeplant",
      titleEn: "New workout scheduled",
      body: `${coach.displayName} hat „${coachTemplates[0].title}“ für heute eingeplant.`,
      bodyEn: `${coach.displayName} scheduled "${coachTemplates[0].title}" for today.`,
      route: "/calendar",
      targetId: "v2_dev_planned_today_01",
      targetType: "PLANNED_WORKOUT",
      read: false,
      isRead: false,
      createdAt: tMinus2h,
    },
    {
      id: "v2_dev_notif_ath_cmt",
      type: "ACTIVITY_COMMENT",
      title: "Kommentar zu „Schwellen-Intervalle Rad“",
      titleEn: 'Comment on "Threshold Intervals Bike"',
      body: `${coach.displayName}: Sehr sauber gepaced! Die 274 W NP zeigen stabilen Fortschritt.`,
      bodyEn: `${coach.displayName}: Very clean pacing! 274 W NP shows steady progress.`,
      route: "/activities/v2_dev_act_bike_01",
      targetId: "v2_dev_act_bike_01",
      targetType: "ACTIVITY",
      read: true,
      isRead: true,
      createdAt: tMinus3h,
    },
  ];

  for (const n of athleteNotifications) {
    const { id, ...nData } = n;
    await db
      .collection("users")
      .doc(athlete.uid)
      .collection("notifications")
      .doc(id)
      .set(nData, { merge: true });
  }

  const coachNotifications = [
    {
      id: "v2_dev_notif_coach_chat",
      type: "CHAT_MESSAGE",
      title: `Neue Nachricht von ${athlete.displayName}`,
      titleEn: `New message from ${athlete.displayName}`,
      body: "Hier meine Schwellen-Einheit von gestern – der Puls blieb im 3. Block stabil.",
      bodyEn: "Here is yesterday's threshold session — HR stayed steady in block 3.",
      route: `/chat/${chatId}?athleteId=${athlete.uid}&name=${encodeURIComponent(athlete.displayName)}`,
      targetId: chatId,
      targetType: "CHAT",
      read: false,
      isRead: false,
      createdAt: tMinus2h,
    },
    {
      id: "v2_dev_notif_coach_act",
      type: "ACTIVITY_COMPLETED",
      title: "Training absolviert",
      titleEn: "Activity completed",
      body: `${athlete.displayName} hat „Schwellen-Intervalle Rad (3×10 min)“ absolviert.`,
      bodyEn: `${athlete.displayName} completed "Threshold Intervals Bike (3×10 min)".`,
      route: "/activities/v2_dev_act_bike_01",
      targetId: "v2_dev_act_bike_01",
      targetType: "ACTIVITY",
      read: false,
      isRead: false,
      createdAt: tMinus3h,
    },
    {
      id: "v2_dev_notif_coach_cmt",
      type: "ACTIVITY_COMMENT",
      title: "Kommentar zu „Schwellen-Intervalle Rad“",
      titleEn: 'Comment on "Threshold Intervals Bike"',
      body: `${athlete.displayName}: Mit 75 g KH/h hatte ich im letzten Block noch Reserven.`,
      bodyEn: `${athlete.displayName}: With 75 g carbs/h I still had reserves in the last block.`,
      route: "/activities/v2_dev_act_bike_01",
      targetId: "v2_dev_act_bike_01",
      targetType: "ACTIVITY",
      read: true,
      isRead: true,
      createdAt: tMinus20m,
    },
  ];

  for (const n of coachNotifications) {
    const { id, ...nData } = n;
    await db
      .collection("users")
      .doc(coach.uid)
      .collection("notifications")
      .doc(id)
      .set(nData, { merge: true });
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
