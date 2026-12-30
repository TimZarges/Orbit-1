/**
 * @file import/activityParser.ts
 * @description Zentraler Multi-Format-Aktivitäten-Parser (`.fit`, `.tcx`, `.gpx` inkl. `.gz`)
 * für ORBIT (`europe-west3`). Extrahiert 1-Hz-Telemetrie-Streams, Laps, Datenqualitäts-Flags
 * (`movingTimeSec` vs. `elapsedTimeSec`, Puls-Lücken > 5 %, `NO_HR`), TRIMPexp, Minetti-GAP
 * und Sliding-Window-Bestleistungen und speichert Streams GZIP-komprimiert in Cloud Storage.
 */

import * as admin from "firebase-admin";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import * as zlib from "zlib";
import * as crypto from "crypto";
import { XMLParser } from "fast-xml-parser";
import {
  ActivityDataQuality,
  ActivityMetricSources,
  evaluateActivityDataQuality,
} from "./dataQuality";

export interface ActivityLap {
  index: number;
  startTimeUtcSec: number;
  durationSec: number;
  distanceM: number;
  avgHr?: number;
  maxHr?: number;
  avgPowerW?: number;
  maxPowerW?: number;
  avgCadence?: number;
  avgSpeedMps?: number;
  elevationGainM?: number;
}

export interface ActivityStreams {
  version: number;
  sampleRateSec: number;
  length: number;
  time: (number | null)[];
  heartRate: (number | null)[];
  power: (number | null)[];
  cadence: (number | null)[];
  speed: (number | null)[];
  altitude: (number | null)[];
  positionLat: (number | null)[];
  positionLng: (number | null)[];
  temperature: (number | null)[];
  coreTemperature: (number | null)[];
  leftRightBalance: (number | null)[];
  stanceTime: (number | null)[];
  verticalOscillation: (number | null)[];
  stepLength: (number | null)[];
}

export interface ParsedActivityData {
  sport: string;
  subSport?: string;
  title: string;
  startTimeUtcSec: number;
  utcOffsetMinutes: number;
  localDate: string;
  /** Bewegungszeit in Sekunden (abwärtskompatibel zu V1). */
  durationSec: number;
  /** Reine Bewegungszeit in Sekunden (FIT: totalTimerTime). */
  movingTimeSec: number;
  /** Verstrichene Gesamtzeit inkl. Pausen in Sekunden (FIT: totalElapsedTime). */
  elapsedTimeSec: number;
  distanceM: number;
  summary: {
    avgHr?: number;
    maxHr?: number;
    avgPowerW?: number;
    maxPowerW?: number;
    avgCadence?: number;
    elevationGainM?: number;
    avgPaceSecPerKm?: number;
    steps?: number;
  };
  /** Nachvollziehbare Datenqualitäts- und Quellenbewertung (V2.0.0 Phase 2.1). */
  dataQuality: ActivityDataQuality;
  laps: ActivityLap[];
  streams: ActivityStreams;
}

/**
 * Obergrenze für dekomprimierte Aktivitätsdateien (50 MiB).
 * Verhindert Speichererschöpfung (OOM-DoS) durch Gzip-Bomben in Cloud Functions.
 */
export const MAX_DECOMPRESSED_ACTIVITY_BYTES = 50 * 1024 * 1024;

/**
 * Obergrenze für die Dauer eines 1-Hz-Telemetrie-Streams (48 Stunden = 172.800 Sekunden).
 * Verhindert unkontrollierte Array-Allokationen durch manipulierte Zeitstempel in FIT/TCX/GPX.
 */
export const MAX_STREAM_DURATION_SEC = 48 * 3600;

/**
 * Erkennt automatisch das Format (.fit, .tcx, .gpx, inkl. .gz-Kompression)
 * und parst alle Zeitreihen (1Hz) sowie Summenwerte.
 * Erzwingt DoS-Grenzwerte gegen Gzip-Bomben, XXE/Billion-Laughs und Überlängen-Streams.
 */
export async function parseActivityBuffer(
  buffer: Buffer,
  hintFileName = ""
): Promise<ParsedActivityData> {
  // 1. Gzip-Dekomprimierung mit strikter Ausgabegrenze (Gzip-Bomben-Schutz)
  let rawBuffer = buffer;
  if (
    (buffer.length >= 2 && buffer[0] === 0x1f && buffer[1] === 0x8b) ||
    hintFileName.endsWith(".gz")
  ) {
    try {
      rawBuffer = zlib.gunzipSync(buffer, {
        maxOutputLength: MAX_DECOMPRESSED_ACTIVITY_BYTES,
      });
    } catch (err: unknown) {
      const code = (err as { code?: string })?.code;
      if (code === "ERR_BUFFER_TOO_LARGE") {
        throw new Error(
          `Dekomprimierte Aktivitätsdatei überschreitet das Limit von ${MAX_DECOMPRESSED_ACTIVITY_BYTES} Bytes.`
        );
      }
      throw err;
    }
  }

  if (rawBuffer.length > MAX_DECOMPRESSED_ACTIVITY_BYTES) {
    throw new Error(
      `Aktivitätsdatei überschreitet das Limit von ${MAX_DECOMPRESSED_ACTIVITY_BYTES} Bytes.`
    );
  }

  // 2. Format erkennen
  const isFit = isFitBuffer(rawBuffer, hintFileName);
  if (isFit) {
    return parseFitFile(rawBuffer);
  }

  const contentStr = rawBuffer.toString("utf-8");
  if (contentStr.includes("<TrainingCenterDatabase") || hintFileName.endsWith(".tcx")) {
    return parseTcxFile(contentStr);
  }

  if (contentStr.includes("<gpx") || hintFileName.endsWith(".gpx")) {
    return parseGpxFile(contentStr);
  }

  throw new Error("Unbekanntes oder nicht unterstütztes Aktivitätsformat (erwartet: .fit, .tcx, .gpx)");
}

function isFitBuffer(buf: Buffer, hint: string): boolean {
  if (hint.endsWith(".fit")) return true;
  if (buf.length >= 14) {
    const tag = buf.toString("ascii", 8, 12);
    if (tag === ".FIT") return true;
  }
  return false;
}

/**
 * Parst FIT-Dateien über das offizielle @garmin/fitsdk
 */
async function parseFitFile(buffer: Buffer): Promise<ParsedActivityData> {
  const { Decoder, Stream } = await import("@garmin/fitsdk");
  const stream = Stream.fromBuffer(new Uint8Array(buffer));
  const decoder = new Decoder(stream);

  if (!decoder.isFIT()) {
    throw new Error("Ungültige FIT-Datei");
  }

  const { messages, errors } = decoder.read({
    convertDateTimesToDates: false,
    applyScaleAndOffset: true,
    expandComponents: true,
    mergeHeartRates: true,
  });

  if (errors.length > 0) {
    logger.warn("FIT parsing warnings/errors:", errors);
  }

  const session = messages.sessionMesgs?.[0];
  if (!session) {
    throw new Error("Keine Session-Daten in der FIT-Datei gefunden");
  }

  const FIT_EPOCH_S = 631065600;
  const startTimeUtcSec = ((session.startTime as number) || 0) + FIT_EPOCH_S;
  const date = new Date(startTimeUtcSec * 1000);
  const localDate = date.toISOString().split("T")[0];
  const utcOffsetMinutes = 0;

  let sport = "OTHER";
  const rawSport = typeof session.sport === "string" ? session.sport.toLowerCase() : session.sport;
  if (rawSport === 1 || rawSport === "running" || rawSport === "run") {
    sport = "RUN";
  } else if (rawSport === 2 || rawSport === "cycling" || rawSport === "biking" || rawSport === "bike") {
    sport = "BIKE";
  } else if (rawSport === 5 || rawSport === "swimming" || rawSport === "swim") {
    sport = "SWIM";
  } else if (rawSport === 11 || rawSport === "training" || rawSport === "strength_training" || rawSport === "fitness_equipment") {
    sport = "STRENGTH";
  }

  // Klare Trennung zwischen Bewegungszeit (totalTimerTime) und verstrichener Gesamtzeit (totalElapsedTime)
  const rawTimerTime = typeof session.totalTimerTime === "number" ? session.totalTimerTime : undefined;
  const rawElapsedTime = typeof session.totalElapsedTime === "number" ? session.totalElapsedTime : undefined;
  const movingTimeSec = Math.ceil(rawTimerTime ?? rawElapsedTime ?? 0);
  const elapsedTimeSec = Math.max(movingTimeSec, Math.ceil(rawElapsedTime ?? rawTimerTime ?? 0));
  const durationSec = movingTimeSec;
  const distanceM = Math.round((session.totalDistance as number) || 0);

  const streams = initStreams(elapsedTimeSec);
  const records = messages.recordMesgs || [];

  let hrSum = 0;
  let hrCount = 0;
  let maxHrRec = 0;
  let powerSum = 0;
  let powerCount = 0;
  let maxPowerRec = 0;
  let cadSum = 0;
  let cadCount = 0;
  let elevGainRec = 0;
  let prevAlt: number | null = null;

  for (const r of records) {
    if (!r.timestamp) continue;
    const t = Math.round(r.timestamp as number) + FIT_EPOCH_S;
    const offset = t - startTimeUtcSec;

    if (offset >= 0 && offset < Math.min(MAX_STREAM_DURATION_SEC, Math.max(elapsedTimeSec + 60, durationSec * 2, 1))) {
      expandStreamsTo(streams, offset);

      const hrVal = (r.heartRate as number) ?? null;
      streams.heartRate[offset] = hrVal;
      if (typeof hrVal === "number" && hrVal > 0) {
        hrSum += hrVal;
        hrCount++;
        if (hrVal > maxHrRec) maxHrRec = hrVal;
      }

      const pVal = (r.power as number) ?? null;
      streams.power[offset] = pVal;
      if (typeof pVal === "number" && pVal >= 0) {
        powerSum += pVal;
        powerCount++;
        if (pVal > maxPowerRec) maxPowerRec = pVal;
      }

      const cVal = (r.cadence as number) ?? null;
      streams.cadence[offset] = cVal;
      if (typeof cVal === "number" && cVal > 0) {
        cadSum += cVal;
        cadCount++;
      }

      streams.speed[offset] = (r.enhancedSpeed as number) ?? (r.speed as number) ?? null;

      const altVal = (r.enhancedAltitude as number) ?? (r.altitude as number) ?? null;
      streams.altitude[offset] = altVal;
      if (typeof altVal === "number") {
        if (prevAlt !== null && altVal > prevAlt) {
          elevGainRec += altVal - prevAlt;
        }
        prevAlt = altVal;
      }

      if (r.positionLat) streams.positionLat[offset] = (r.positionLat as number) * (180.0 / 2147483648.0);
      if (r.positionLong) streams.positionLng[offset] = (r.positionLong as number) * (180.0 / 2147483648.0);

      streams.temperature[offset] = (r.temperature as number) ?? null;
      streams.coreTemperature[offset] = (r.coreTemperature as number) ?? null;
      streams.leftRightBalance[offset] = (r.leftRightBalance as number) ?? null;
      streams.stanceTime[offset] = (r.stanceTime as number) ?? null;
      streams.verticalOscillation[offset] = (r.verticalOscillation as number) ?? null;
      streams.stepLength[offset] = (r.stepLength as number) ?? null;
    }
  }

  streams.length = streams.time.length;

  const avgHrFromDevice = typeof session.avgHeartRate === "number" && session.avgHeartRate > 0;
  const maxHrFromDevice = typeof session.maxHeartRate === "number" && session.maxHeartRate > 0;
  const avgPowerFromDevice = typeof session.avgPower === "number";
  const maxPowerFromDevice = typeof session.maxPower === "number";
  const elevFromDevice = typeof session.totalAscent === "number";
  const speedFromDevice =
    typeof session.enhancedAvgSpeed === "number" || typeof session.avgSpeed === "number";

  const avgHr = avgHrFromDevice ? (session.avgHeartRate as number) : (hrCount > 0 ? Math.round(hrSum / hrCount) : undefined);
  const maxHr = maxHrFromDevice ? (session.maxHeartRate as number) : (maxHrRec > 0 ? maxHrRec : undefined);
  const avgPowerW = avgPowerFromDevice ? (session.avgPower as number) : (powerCount > 0 ? Math.round(powerSum / powerCount) : undefined);
  const maxPowerW = maxPowerFromDevice ? (session.maxPower as number) : (maxPowerRec > 0 ? maxPowerRec : undefined);
  const avgCadence = (session.avgCadence as number | undefined) ?? (cadCount > 0 ? Math.round(cadSum / cadCount) : undefined);
  const elevationGainM =
    elevFromDevice ? (session.totalAscent as number) : (elevGainRec > 0 ? Math.round(elevGainRec) : undefined);
  const avgSpeedMps =
    (session.enhancedAvgSpeed as number | undefined) ??
    (session.avgSpeed as number | undefined) ??
    (distanceM > 0 && durationSec > 0 ? distanceM / durationSec : undefined);
  const avgPaceSecPerKm =
    typeof avgSpeedMps === "number" && avgSpeedMps > 0 ? Math.round(1000 / avgSpeedMps) : undefined;

  // Eindeutige Quellen-Kennzeichnung (Gerät vs. ORBIT berechnet) dokumentieren
  const metricSources: ActivityMetricSources = {};
  if (typeof avgHr === "number") metricSources.avgHr = avgHrFromDevice ? "DEVICE" : "CALCULATED";
  if (typeof maxHr === "number") metricSources.maxHr = maxHrFromDevice ? "DEVICE" : "CALCULATED";
  if (typeof avgPowerW === "number") metricSources.avgPowerW = avgPowerFromDevice ? "DEVICE" : "CALCULATED";
  if (typeof maxPowerW === "number") metricSources.maxPowerW = maxPowerFromDevice ? "DEVICE" : "CALCULATED";
  if (typeof elevationGainM === "number") metricSources.elevationGainM = elevFromDevice ? "DEVICE" : "CALCULATED";
  if (typeof avgPaceSecPerKm === "number") metricSources.avgPaceSecPerKm = speedFromDevice ? "DEVICE" : "CALCULATED";

  const dataQuality = evaluateActivityDataQuality({
    movingTimeSec,
    elapsedTimeSec,
    heartRateStream: streams.heartRate,
    metricSources,
  });

  const rawFitLaps = messages.lapMesgs || [];
  const fitLaps: ActivityLap[] = rawFitLaps.map((lap: any, idx: number) => {
    const l: ActivityLap = {
      index: idx + 1,
      startTimeUtcSec: ((lap.startTime as number) || (session.startTime as number) || 0) + FIT_EPOCH_S,
      durationSec: Math.round((lap.totalTimerTime as number) || (lap.totalElapsedTime as number) || 0),
      distanceM: Math.round((lap.totalDistance as number) || 0),
    };
    if (typeof lap.avgHeartRate === "number") l.avgHr = lap.avgHeartRate;
    if (typeof lap.maxHeartRate === "number") l.maxHr = lap.maxHeartRate;
    if (typeof lap.avgPower === "number") l.avgPowerW = lap.avgPower;
    if (typeof lap.maxPower === "number") l.maxPowerW = lap.maxPower;
    if (typeof lap.avgCadence === "number") l.avgCadence = lap.avgCadence;
    const lapSpeed = (lap.enhancedAvgSpeed as number | undefined) ?? (lap.avgSpeed as number | undefined);
    if (typeof lapSpeed === "number") l.avgSpeedMps = lapSpeed;
    if (typeof lap.totalAscent === "number") l.elevationGainM = lap.totalAscent;
    return l;
  });

  if (fitLaps.length === 0) {
    const singleLap: ActivityLap = {
      index: 1,
      startTimeUtcSec,
      durationSec,
      distanceM,
    };
    if (typeof avgHr === "number") singleLap.avgHr = avgHr;
    if (typeof maxHr === "number") singleLap.maxHr = maxHr;
    if (typeof avgPowerW === "number") singleLap.avgPowerW = avgPowerW;
    if (typeof maxPowerW === "number") singleLap.maxPowerW = maxPowerW;
    if (typeof avgCadence === "number") singleLap.avgCadence = avgCadence;
    if (typeof avgSpeedMps === "number") singleLap.avgSpeedMps = avgSpeedMps;
    if (typeof elevationGainM === "number") singleLap.elevationGainM = elevationGainM;
    fitLaps.push(singleLap);
  }

  const summary: ParsedActivityData["summary"] = {};
  if (typeof avgHr === "number") summary.avgHr = avgHr;
  if (typeof maxHr === "number") summary.maxHr = maxHr;
  if (typeof avgPowerW === "number") summary.avgPowerW = avgPowerW;
  if (typeof maxPowerW === "number") summary.maxPowerW = maxPowerW;
  if (typeof avgCadence === "number") summary.avgCadence = avgCadence;
  if (typeof elevationGainM === "number") summary.elevationGainM = elevationGainM;
  if (typeof avgPaceSecPerKm === "number") summary.avgPaceSecPerKm = avgPaceSecPerKm;

  return {
    sport,
    title: `Import ${sport}`,
    startTimeUtcSec,
    utcOffsetMinutes,
    localDate,
    durationSec,
    movingTimeSec,
    elapsedTimeSec,
    distanceM,
    summary,
    dataQuality,
    laps: fitLaps,
    streams,
  };
}

/**
 * Parst Garmin Training Center XML (.tcx) Dateien (z. B. Wahoo, Garmin, Polar).
 * Deaktiviert XML-Entitätserweiterung (`processEntities: false`) gegen XXE und Billion-Laughs.
 */
function parseTcxFile(xmlContent: string): ParsedActivityData {
  // Frühzeitige Ablehnung von DOCTYPE/ENTITY-Deklarationen als Defense-in-Depth gegen XXE/Billion-Laughs
  if (/<!(?:DOCTYPE|ENTITY)\b/i.test(xmlContent)) {
    throw new Error("Unsichere XML-Deklaration (DOCTYPE/ENTITY) in TCX-Datei abgelehnt.");
  }

  const parser = new XMLParser({
    ignoreAttributes: false,
    attributeNamePrefix: "@_",
    removeNSPrefix: false,
    parseTagValue: true,
    processEntities: false,
  });

  const parsed = parser.parse(xmlContent);
  const tc = parsed.TrainingCenterDatabase || parsed;
  const activities = tc.Activities?.Activity;
  const activity = Array.isArray(activities) ? activities[0] : activities;

  if (!activity) {
    throw new Error("Keine Aktivität in TCX-Datei gefunden");
  }

  // Sport ermitteln
  const rawSport = (activity["@_Sport"] || "Other").toUpperCase();
  let sport = "OTHER";
  if (rawSport.includes("BIK") || rawSport.includes("CYCL")) sport = "BIKE";
  else if (rawSport.includes("RUN")) sport = "RUN";
  else if (rawSport.includes("SWIM")) sport = "SWIM";

  // Laps extrahieren
  const rawLaps = activity.Lap;
  const laps = Array.isArray(rawLaps) ? rawLaps : (rawLaps ? [rawLaps] : []);

  let totalTimeSec = 0;
  let totalDistanceM = 0;
  let firstTimeStr = activity.Id;

  // Trackpoints aggregieren
  interface RawTcxPoint {
    time: number;
    hr?: number;
    cadence?: number;
    watts?: number;
    speed?: number;
    altitude?: number;
    lat?: number;
    lng?: number;
  }

  const points: RawTcxPoint[] = [];
  const parsedLaps: ActivityLap[] = [];

  for (let lapIdx = 0; lapIdx < laps.length; lapIdx++) {
    const lap = laps[lapIdx];
    const lapTimeSec = Number(lap.TotalTimeSeconds || 0);
    const lapDistM = Number(lap.DistanceMeters || 0);
    totalTimeSec += lapTimeSec;
    totalDistanceM += lapDistM;

    const lapStartStr = lap["@_StartTime"] || firstTimeStr;
    const lapStartSec = lapStartStr ? Math.floor(new Date(lapStartStr).getTime() / 1000) : 0;

    parsedLaps.push({
      index: lapIdx + 1,
      startTimeUtcSec: isNaN(lapStartSec) ? 0 : lapStartSec,
      durationSec: Math.round(lapTimeSec),
      distanceM: Math.round(lapDistM),
      avgHr: lap.AverageHeartRateBpm?.Value !== undefined ? Number(lap.AverageHeartRateBpm.Value) : undefined,
      maxHr: lap.MaximumHeartRateBpm?.Value !== undefined ? Number(lap.MaximumHeartRateBpm.Value) : undefined,
      avgCadence: lap.Cadence !== undefined ? Number(lap.Cadence) : undefined,
    });

    const tracks = lap.Track;
    const trackList = Array.isArray(tracks) ? tracks : (tracks ? [tracks] : []);

    for (const track of trackList) {
      const rawPoints = track.Trackpoint;
      const pointList = Array.isArray(rawPoints) ? rawPoints : (rawPoints ? [rawPoints] : []);

      for (const pt of pointList) {
        if (!pt.Time) continue;
        if (!firstTimeStr) firstTimeStr = pt.Time;

        const timeSec = Math.floor(new Date(pt.Time).getTime() / 1000);
        if (isNaN(timeSec)) continue;

        const hr = pt.HeartRateBpm?.Value !== undefined ? Number(pt.HeartRateBpm.Value) : undefined;
        const cadence = pt.Cadence !== undefined ? Number(pt.Cadence) : undefined;
        const altitude = pt.AltitudeMeters !== undefined ? Number(pt.AltitudeMeters) : undefined;
        const lat = pt.Position?.LatitudeDegrees !== undefined ? Number(pt.Position.LatitudeDegrees) : undefined;
        const lng = pt.Position?.LongitudeDegrees !== undefined ? Number(pt.Position.LongitudeDegrees) : undefined;

        // Extensions (Garmin Watts / TPX)
        let watts: number | undefined;
        let speed: number | undefined;

        const extensions = pt.Extensions;
        if (extensions) {
          const tpx = extensions["ns3:TPX"] || extensions.TPX || extensions;
          if (tpx["ns3:Watts"] !== undefined) watts = Number(tpx["ns3:Watts"]);
          else if (tpx.Watts !== undefined) watts = Number(tpx.Watts);

          if (tpx["ns3:Speed"] !== undefined) speed = Number(tpx["ns3:Speed"]);
          else if (tpx.Speed !== undefined) speed = Number(tpx.Speed);
        }

        points.push({ time: timeSec, hr, cadence, watts, speed, altitude, lat, lng });
      }
    }
  }

  if (points.length === 0 && totalTimeSec === 0) {
    throw new Error("TCX-Datei enthält weder Trackpoints noch Laps");
  }

  points.sort((a, b) => a.time - b.time);
  const startTimeUtcSec = points.length > 0 ? points[0].time : Math.floor(new Date(firstTimeStr).getTime() / 1000);
  const durationSec = Math.max(Math.ceil(totalTimeSec), points.length > 0 ? points[points.length - 1].time - startTimeUtcSec : 0);

  const localDate = new Date(startTimeUtcSec * 1000).toISOString().split("T")[0];
  const streams = initStreams(durationSec);

  let hrSum = 0;
  let hrCount = 0;
  let maxHr = 0;
  let powerSum = 0;
  let powerCount = 0;
  let maxPower = 0;
  let cadSum = 0;
  let cadCount = 0;
  let elevationGain = 0;
  let prevAlt: number | null = null;

  for (const pt of points) {
    const offset = pt.time - startTimeUtcSec;
    if (offset >= 0 && offset < Math.min(MAX_STREAM_DURATION_SEC, durationSec * 2)) {
      expandStreamsTo(streams, offset);

      if (pt.hr !== undefined) {
        streams.heartRate[offset] = pt.hr;
        hrSum += pt.hr;
        hrCount++;
        if (pt.hr > maxHr) maxHr = pt.hr;
      }
      if (pt.watts !== undefined) {
        streams.power[offset] = pt.watts;
        powerSum += pt.watts;
        powerCount++;
        if (pt.watts > maxPower) maxPower = pt.watts;
      }
      if (pt.cadence !== undefined) {
        streams.cadence[offset] = pt.cadence;
        cadSum += pt.cadence;
        cadCount++;
      }
      if (pt.speed !== undefined) streams.speed[offset] = pt.speed;
      if (pt.altitude !== undefined) {
        streams.altitude[offset] = pt.altitude;
        if (prevAlt !== null && pt.altitude > prevAlt) {
          elevationGain += (pt.altitude - prevAlt);
        }
        prevAlt = pt.altitude;
      }
      if (pt.lat !== undefined) streams.positionLat[offset] = pt.lat;
      if (pt.lng !== undefined) streams.positionLng[offset] = pt.lng;
    }
  }

  streams.length = streams.time.length;

  const movingTimeSec = Math.max(0, Math.ceil(totalTimeSec));
  const elapsedTimeSec = Math.max(movingTimeSec, durationSec);
  const tcxSummary = {
    avgHr: hrCount > 0 ? Math.round(hrSum / hrCount) : undefined,
    maxHr: maxHr > 0 ? maxHr : undefined,
    avgPowerW: powerCount > 0 ? Math.round(powerSum / powerCount) : undefined,
    maxPowerW: maxPower > 0 ? maxPower : undefined,
    avgCadence: cadCount > 0 ? Math.round(cadSum / cadCount) : undefined,
    elevationGainM: elevationGain > 0 ? Math.round(elevationGain) : undefined,
    avgPaceSecPerKm: totalDistanceM > 0 && durationSec > 0 ? Math.round((durationSec / totalDistanceM) * 1000) : undefined,
  };
  const tcxMetricSources: ActivityMetricSources = {};
  if (typeof tcxSummary.avgHr === "number") tcxMetricSources.avgHr = "CALCULATED";
  if (typeof tcxSummary.maxHr === "number") tcxMetricSources.maxHr = "CALCULATED";
  if (typeof tcxSummary.avgPowerW === "number") tcxMetricSources.avgPowerW = "CALCULATED";
  if (typeof tcxSummary.maxPowerW === "number") tcxMetricSources.maxPowerW = "CALCULATED";
  if (typeof tcxSummary.elevationGainM === "number") tcxMetricSources.elevationGainM = "CALCULATED";
  if (typeof tcxSummary.avgPaceSecPerKm === "number") tcxMetricSources.avgPaceSecPerKm = "CALCULATED";

  const dataQuality = evaluateActivityDataQuality({
    movingTimeSec,
    elapsedTimeSec,
    heartRateStream: streams.heartRate,
    metricSources: tcxMetricSources,
  });

  return {
    sport,
    title: `Import ${sport} (TCX)`,
    startTimeUtcSec,
    utcOffsetMinutes: 0,
    localDate,
    durationSec,
    movingTimeSec,
    elapsedTimeSec,
    distanceM: Math.round(totalDistanceM),
    summary: tcxSummary,
    dataQuality,
    laps: parsedLaps,
    streams,
  };
}

/**
 * Parst GPS Exchange Format (.gpx) Dateien (z. B. SRM, Strava, Garmin).
 * Deaktiviert XML-Entitätserweiterung (`processEntities: false`) gegen XXE und Billion-Laughs.
 */
function parseGpxFile(xmlContent: string): ParsedActivityData {
  // Frühzeitige Ablehnung von DOCTYPE/ENTITY-Deklarationen als Defense-in-Depth gegen XXE/Billion-Laughs
  if (/<!(?:DOCTYPE|ENTITY)\b/i.test(xmlContent)) {
    throw new Error("Unsichere XML-Deklaration (DOCTYPE/ENTITY) in GPX-Datei abgelehnt.");
  }

  const parser = new XMLParser({
    ignoreAttributes: false,
    attributeNamePrefix: "@_",
    removeNSPrefix: false,
    parseTagValue: true,
    processEntities: false,
  });

  const parsed = parser.parse(xmlContent);
  const gpx = parsed.gpx || parsed;
  const tracks = gpx.trk;
  const track = Array.isArray(tracks) ? tracks[0] : tracks;

  if (!track) {
    throw new Error("Kein Track (trk) in GPX-Datei gefunden");
  }

  const trackName = track.name || "GPX Aktivität";
  const rawType = (track.type || "Other").toUpperCase();
  let sport = "OTHER";
  if (rawType.includes("CYCL") || rawType.includes("BIK") || trackName.toUpperCase().includes("RIDE") || trackName.toUpperCase().includes("RAD")) {
    sport = "BIKE";
  } else if (rawType.includes("RUN") || trackName.toUpperCase().includes("LAUF")) {
    sport = "RUN";
  }

  const segments = track.trkseg;
  const segList = Array.isArray(segments) ? segments : (segments ? [segments] : []);

  interface RawGpxPoint {
    time: number;
    lat: number;
    lng: number;
    ele?: number;
    hr?: number;
    cadence?: number;
    power?: number;
    temp?: number;
    speed?: number;
  }

  const points: RawGpxPoint[] = [];

  for (const seg of segList) {
    const rawPoints = seg.trkpt;
    const ptList = Array.isArray(rawPoints) ? rawPoints : (rawPoints ? [rawPoints] : []);

    for (const pt of ptList) {
      if (!pt.time) continue;
      const timeSec = Math.floor(new Date(pt.time).getTime() / 1000);
      if (isNaN(timeSec)) continue;

      const lat = Number(pt["@_lat"]);
      const lng = Number(pt["@_lon"]);
      const ele = pt.ele !== undefined ? Number(pt.ele) : undefined;

      let hr: number | undefined;
      let cadence: number | undefined;
      let power: number | undefined;
      let temp: number | undefined;
      let speed: number | undefined;

      // Extensions
      const ext = pt.extensions;
      if (ext) {
        if (ext.power !== undefined) power = Number(ext.power);
        else if (ext["gpxtpx:power"] !== undefined) power = Number(ext["gpxtpx:power"]);
        else if (ext.watts !== undefined) power = Number(ext.watts);

        const tpx = ext["gpxtpx:TrackPointExtension"] || ext.TrackPointExtension || ext;
        if (tpx["gpxtpx:hr"] !== undefined) hr = Number(tpx["gpxtpx:hr"]);
        else if (tpx.hr !== undefined) hr = Number(tpx.hr);

        if (tpx["gpxtpx:cad"] !== undefined) cadence = Number(tpx["gpxtpx:cad"]);
        else if (tpx.cad !== undefined) cadence = Number(tpx.cad);

        if (tpx["gpxtpx:atemp"] !== undefined) temp = Number(tpx["gpxtpx:atemp"]);
        else if (tpx.atemp !== undefined) temp = Number(tpx.atemp);

        if (tpx["gpxtpx:speed"] !== undefined) speed = Number(tpx["gpxtpx:speed"]);
        else if (tpx.speed !== undefined) speed = Number(tpx.speed);
      }

      points.push({ time: timeSec, lat, lng, ele, hr, cadence, power, temp, speed });
    }
  }

  if (points.length === 0) {
    throw new Error("GPX-Datei enthält keine gültigen Trackpoints mit Zeitstempel");
  }

  points.sort((a, b) => a.time - b.time);
  const startTimeUtcSec = points[0].time;
  const durationSec = Math.max(1, points[points.length - 1].time - startTimeUtcSec);
  const localDate = new Date(startTimeUtcSec * 1000).toISOString().split("T")[0];

  const streams = initStreams(durationSec);

  let hrSum = 0;
  let hrCount = 0;
  let maxHr = 0;
  let powerSum = 0;
  let powerCount = 0;
  let maxPower = 0;
  let cadSum = 0;
  let cadCount = 0;
  let elevationGain = 0;
  let prevAlt: number | null = null;
  let totalDistanceM = 0;
  let prevLat: number | null = null;
  let prevLng: number | null = null;

  for (const pt of points) {
    const offset = pt.time - startTimeUtcSec;
    if (offset >= 0 && offset < Math.min(MAX_STREAM_DURATION_SEC, durationSec * 2)) {
      expandStreamsTo(streams, offset);

      streams.positionLat[offset] = pt.lat;
      streams.positionLng[offset] = pt.lng;

      if (prevLat !== null && prevLng !== null) {
        totalDistanceM += haversineDistanceM(prevLat, prevLng, pt.lat, pt.lng);
      }
      prevLat = pt.lat;
      prevLng = pt.lng;

      if (pt.ele !== undefined) {
        streams.altitude[offset] = pt.ele;
        if (prevAlt !== null && pt.ele > prevAlt) {
          elevationGain += (pt.ele - prevAlt);
        }
        prevAlt = pt.ele;
      }
      if (pt.hr !== undefined) {
        streams.heartRate[offset] = pt.hr;
        hrSum += pt.hr;
        hrCount++;
        if (pt.hr > maxHr) maxHr = pt.hr;
      }
      if (pt.power !== undefined) {
        streams.power[offset] = pt.power;
        powerSum += pt.power;
        powerCount++;
        if (pt.power > maxPower) maxPower = pt.power;
      }
      if (pt.cadence !== undefined) {
        streams.cadence[offset] = pt.cadence;
        cadSum += pt.cadence;
        cadCount++;
      }
      if (pt.temp !== undefined) streams.temperature[offset] = pt.temp;
      if (pt.speed !== undefined) streams.speed[offset] = pt.speed;
    }
  }

  streams.length = streams.time.length;

  const avgHr = hrCount > 0 ? Math.round(hrSum / hrCount) : undefined;
  const maxHrVal = maxHr > 0 ? maxHr : undefined;
  const avgPowerW = powerCount > 0 ? Math.round(powerSum / powerCount) : undefined;
  const maxPowerW = maxPower > 0 ? maxPower : undefined;
  const avgCadence = cadCount > 0 ? Math.round(cadSum / cadCount) : undefined;
  const elevationGainM = elevationGain > 0 ? Math.round(elevationGain) : undefined;

  const gpxAvgPace = totalDistanceM > 0 && durationSec > 0 ? Math.round((durationSec / totalDistanceM) * 1000) : undefined;
  const gpxMetricSources: ActivityMetricSources = {};
  if (typeof avgHr === "number") gpxMetricSources.avgHr = "CALCULATED";
  if (typeof maxHrVal === "number") gpxMetricSources.maxHr = "CALCULATED";
  if (typeof avgPowerW === "number") gpxMetricSources.avgPowerW = "CALCULATED";
  if (typeof maxPowerW === "number") gpxMetricSources.maxPowerW = "CALCULATED";
  if (typeof elevationGainM === "number") gpxMetricSources.elevationGainM = "CALCULATED";
  if (typeof gpxAvgPace === "number") gpxMetricSources.avgPaceSecPerKm = "CALCULATED";

  const gpxDataQuality = evaluateActivityDataQuality({
    movingTimeSec: durationSec,
    elapsedTimeSec: durationSec,
    heartRateStream: streams.heartRate,
    metricSources: gpxMetricSources,
  });

  return {
    sport,
    title: trackName,
    startTimeUtcSec,
    utcOffsetMinutes: 0,
    localDate,
    durationSec,
    movingTimeSec: durationSec,
    elapsedTimeSec: durationSec,
    distanceM: Math.round(totalDistanceM),
    summary: {
      avgHr,
      maxHr: maxHrVal,
      avgPowerW,
      maxPowerW,
      avgCadence,
      elevationGainM,
      avgPaceSecPerKm: gpxAvgPace,
    },
    dataQuality: gpxDataQuality,
    laps: [
      {
        index: 1,
        startTimeUtcSec,
        durationSec,
        distanceM: Math.round(totalDistanceM),
        avgHr,
        maxHr: maxHrVal,
        avgPowerW,
        maxPowerW,
        avgCadence,
        elevationGainM,
      },
    ],
    streams,
  };
}

/**
 * Prüft, ob für den Athleten eine aktive Trainer-Verknüpfung mit Aktivitäten-Freigabe existiert.
 */
export async function getActiveCoachIdForActivities(uid: string): Promise<string | null> {
  try {
    const db = admin.firestore();
    const userDoc = await db.collection("users").doc(uid).get();
    const coachId = userDoc.data()?.coachId;
    if (!coachId || typeof coachId !== "string") return null;

    const linkDoc = await db.collection("coachLinks").doc(`${uid}_${coachId}`).get();
    if (!linkDoc.exists) return null;
    const linkData = linkDoc.data();
    if (linkData?.status === "ACTIVE" && linkData?.permissions?.activities === true) {
      return coachId;
    }
    return null;
  } catch {
    return null;
  }
}

/**
 * Universeller Import- und Speicherablauf für .fit, .tcx und .gpx.
 * Komprimiert Streams als .json.gz in Storage und legt Activity in Firestore ab.
 * Erkennt Duplikate per Hash aus (athleteId, startTime, duration, sportType).
 */
export async function parseActivityAndSave(
  uid: string,
  activityId: string,
  buffer: Buffer,
  source: "FIT_UPLOAD" | "TCX_UPLOAD" | "GPX_UPLOAD" | "GARMIN" | "DEMO",
  originalFileName = ""
): Promise<{ activityId: string; isDuplicate: boolean }> {
  const parsed = await parseActivityBuffer(buffer, originalFileName);

  const db = admin.firestore();

  // 1. Duplikat-Hash berechnen: sha256(athleteId_startTime_duration_sport)
  const duplicateHash = crypto
    .createHash("sha256")
    .update(`${uid}_${parsed.startTimeUtcSec}_${Math.round(parsed.durationSec)}_${parsed.sport}`)
    .digest("hex");

  // Prüfung auf bestehendes Duplikat in Firestore
  const duplicateQuery = await db.collection("activities")
    .where("athleteId", "==", uid)
    .where("duplicateHash", "==", duplicateHash)
    .limit(1)
    .get();

  // Duplikat-Early-Return: Bei erkanntem Hash-Duplikat sofort abbrechen,
  // ohne Streams in Storage neu zu schreiben oder Firestore-/Aggregat-Trigger auszulösen.
  if (!duplicateQuery.empty) {
    const existingActivityId = duplicateQuery.docs[0].id;
    logger.info(
      `Duplikat erkannt für Aktivität ${existingActivityId} (Hash: ${duplicateHash}) – Early-Return ohne Folge-Writes`
    );
    return { activityId: existingActivityId, isDuplicate: true };
  }

  const targetActivityId = activityId;
  const isDuplicate = false;

  // 2. Streams als GZIP in Storage speichern
  const streamJson = JSON.stringify(parsed.streams);
  const streamGz = zlib.gzipSync(Buffer.from(streamJson, "utf-8"));

  const bucket = admin.storage().bucket();
  const streamsPath = `users/${uid}/streams/${targetActivityId}.json.gz`;
  const streamFile = bucket.file(streamsPath);

  await streamFile.save(streamGz, {
    contentType: "application/gzip",
    metadata: { contentEncoding: "gzip" },
  });

  // 2b. Unveränderte Originaldatei in Cloud Storage archivieren (AGENTS.md Regel 32.2)
  const ext = originalFileName.toLowerCase().endsWith(".tcx") || originalFileName.toLowerCase().endsWith(".tcx.gz")
    ? "tcx"
    : originalFileName.toLowerCase().endsWith(".gpx") || originalFileName.toLowerCase().endsWith(".gpx.gz")
    ? "gpx"
    : "fit";
  const rawFilePath = `users/${uid}/rawActivities/${targetActivityId}.${ext}`;
  if (source !== "GARMIN") {
    const rawFile = bucket.file(rawFilePath);
    await rawFile.save(buffer, {
      contentType: "application/octet-stream",
      metadata: {
        originalFileName,
        uploadedAt: new Date().toISOString(),
        athleteId: uid,
        activityId: targetActivityId,
        archivedByBackend: "true",
      },
    });
  }

  // Aktiven Coach mit Aktivitäten-Berechtigung ermitteln
  const activeCoachId = await getActiveCoachIdForActivities(uid);

  // Wissenschaftliche Metriken direkt aus den 1Hz-Streams berechnen (NP, IF, TSS, VI, EF, Decoupling, TRIMPexp, GAP, PRs)
  const { calculatePowerMetrics } = await import("../metrics/power");
  const { calculateAerobicDecoupling } = await import("../metrics/decoupling");
  const {
    calculateTrimpExpFrom1Hz,
    calculateGapMinetti2002,
    detectSlidingWindowPrs,
  } = await import("../metrics/trimpGapPr");

  let athleteFtp = 250;
  let thresholdPaceSecPerKm = 300;
  let restingHrBpm = 50;
  let maxHrBpm = 190;
  let trimpGender: "male" | "female" | "other" = "other";
  try {
    const userSnap = await db.collection("users").doc(uid).get();
    const uData = userSnap?.data();
    const profileHrRest = uData?.thresholds?.restingHrBpm ?? uData?.profile?.restingHrBpm;
    const profileHrMax = uData?.thresholds?.maxHrBpm ?? uData?.profile?.maxHrBpm;
    if (typeof profileHrRest === "number" && profileHrRest > 25 && profileHrRest < 110) {
      restingHrBpm = profileHrRest;
    }
    if (typeof profileHrMax === "number" && profileHrMax > 120 && profileHrMax < 230) {
      maxHrBpm = profileHrMax;
    }
    if (uData?.profile?.gender === "male" || uData?.profile?.gender === "female") {
      trimpGender = uData.profile.gender;
    }

    const threshSnap = await db
      .collection("users")
      .doc(uid)
      .collection("thresholdHistory")
      .orderBy("effectiveFrom", "desc")
      .limit(1)
      .get();
    if (threshSnap && !threshSnap.empty) {
      const tData = threshSnap.docs[0].data();
      if (tData?.ftpW && tData.ftpW > 0) athleteFtp = tData.ftpW;
      if (tData?.runThresholdPaceSecPerKm && tData.runThresholdPaceSecPerKm > 0) {
        thresholdPaceSecPerKm = tData.runThresholdPaceSecPerKm;
      }
    }
  } catch {
    // Standardwerte nutzen
  }

  // Pausen-Lücken (`null`) werden aus der Leistungsreihe ausgeklammert, statt als 0 W
  // den Leistungsmittelwert/NP zu verfälschen; echte 0-W-Rollphasen bleiben erhalten.
  const powerSeries = extractActivePowerSamples(parsed.streams?.power || []);
  const hasPower = powerSeries.some((v) => v > 0);
  const hrSeries = (parsed.streams?.heartRate || []).map((v) => (typeof v === "number" && v > 0 ? v : 0));
  const hasHr = hrSeries.some((v) => v > 0);
  const speedSeries = (parsed.streams?.speed || []).map((v) => (typeof v === "number" && v >= 0 ? v : 0));

  // Phase 2.4: Ehrliches TRIMPexp (1-Hz), Minetti-2002-GAP (nur mit Höhen-Stream) & Sliding-Window-PRs
  const trimpExp = calculateTrimpExpFrom1Hz({
    heartRateStream: parsed.streams?.heartRate || [],
    restingHrBpm,
    maxHrBpm,
    gender: trimpGender,
    sampleRateSec: parsed.streams?.sampleRateSec || 1,
  });
  const gapResult =
    parsed.sport === "RUN"
      ? calculateGapMinetti2002({
          speedStreamMps: parsed.streams?.speed || [],
          altitudeStreamM: parsed.streams?.altitude || [],
          sampleRateSec: parsed.streams?.sampleRateSec || 1,
        })
      : null;
  const detectedPrs =
    parsed.sport === "RUN"
      ? detectSlidingWindowPrs({
          speedStreamMps: parsed.streams?.speed || [],
          timeStreamSec: parsed.streams?.time
            ? parsed.streams.time.map((t, idx) => (typeof t === "number" ? t : idx))
            : undefined,
          sampleRateSec: parsed.streams?.sampleRateSec || 1,
        })
      : [];

  const computedMetrics: Record<string, any> = {
    quality: "COMPLETE",
    hrStatus: parsed.dataQuality.hrStatus,
    trimpRaw: trimpExp.rawTrimp,
    trimpNormalized: trimpExp.normalizedLoad,
    trimpAnchor: trimpExp.personalAnchor,
    ...(gapResult ? { gapSecPerKm: gapResult.avgGapSecPerKm } : {}),
    ...(detectedPrs.length > 0 ? { detectedPrs } : {}),
  };

  if (parsed.sport === "BIKE" && hasPower) {
    const pm = calculatePowerMetrics(powerSeries, athleteFtp);
    const npRounded = Math.round(pm.np);
    const iffRounded = Number(pm.iff.toFixed(3));
    const tssRounded = Number(pm.tss.toFixed(1));
    computedMetrics.np = npRounded;
    computedMetrics.intensityFactor = iffRounded;
    computedMetrics.tss = tssRounded;
    computedMetrics.vi = pm.vi;
    if (parsed.summary.avgHr && parsed.summary.avgHr > 0) {
      computedMetrics.ef = Number((npRounded / parsed.summary.avgHr).toFixed(2));
    }
    if (hasHr && powerSeries.length >= 600) {
      const dec = calculateAerobicDecoupling(powerSeries, hrSeries, athleteFtp);
      computedMetrics.aerobicDecouplingPercent = Number(dec.decouplingPercent.toFixed(1));
      computedMetrics.decouplingClassification = dec.classification;
    }
    (parsed.summary as Record<string, any>).normalizedPowerW = npRounded;
    (parsed.summary as Record<string, any>).orbitLoad = Math.round(tssRounded);
    (parsed.summary as Record<string, any>).intensityFactor = iffRounded;
    parsed.dataQuality.metricSources.normalizedPowerW = "CALCULATED";
    parsed.dataQuality.metricSources.orbitLoad = "CALCULATED";
    parsed.dataQuality.metricSources.intensityFactor = "CALCULATED";
  } else if (parsed.sport === "RUN" && parsed.distanceM > 0 && parsed.durationSec > 0) {
    const avgSpeedMps = parsed.distanceM / parsed.durationSec;
    const vThreshMps = 1000 / thresholdPaceSecPerKm;
    const iffRounded = Number((avgSpeedMps / vThreshMps).toFixed(3));
    const tssRounded = Number(((parsed.durationSec * Math.pow(iffRounded, 2)) / 36).toFixed(1));
    computedMetrics.intensityFactor = iffRounded;
    computedMetrics.tss = tssRounded;
    if (hasHr && speedSeries.length >= 600) {
      const dec = calculateAerobicDecoupling(speedSeries, hrSeries, vThreshMps);
      computedMetrics.aerobicDecouplingPercent = Number(dec.decouplingPercent.toFixed(1));
      computedMetrics.decouplingClassification = dec.classification;
    }
    (parsed.summary as Record<string, any>).orbitLoad = Math.round(tssRounded);
    (parsed.summary as Record<string, any>).intensityFactor = iffRounded;
    parsed.dataQuality.metricSources.orbitLoad = "CALCULATED";
    parsed.dataQuality.metricSources.intensityFactor = "CALCULATED";
  } else if (!parsed.dataQuality.hasHeartRate) {
    // Regel: Fehlt die Pulsreihe komplett (ohne Leistung/Pace), wird niemals Belastung 0 geschrieben.
    computedMetrics.quality = "INSUFFICIENT";
    computedMetrics.loadUnavailableReason = "NO_HR";
  }

  const cleanSummary = Object.fromEntries(
    Object.entries(parsed.summary || {}).filter(([, v]) => v !== undefined && !Number.isNaN(v))
  );
  const cleanLaps = (parsed.laps || []).map((lap) =>
    Object.fromEntries(
      Object.entries(lap || {}).filter(([, v]) => v !== undefined && !Number.isNaN(v))
    )
  );

  // 2b. Kompakte GPX-Vorschau (max. 48 Punkte) für COROS-artige Kachel-Vorschauen extrahieren
  const gpxPreviewPoints = buildGpxPreviewPoints(parsed.streams, 48);

  // 3. Aktivitäts-Dokument in Firestore anlegen/aktualisieren
  const activityData: Record<string, any> = {
    athleteId: uid,
    coachId: activeCoachId,
    startTimeUtc: Timestamp.fromMillis(parsed.startTimeUtcSec * 1000),
    utcOffsetMinutes: parsed.utcOffsetMinutes,
    localDate: parsed.localDate,
    sport: parsed.sport,
    title: parsed.title,
    source,
    externalId: targetActivityId,
    duplicateHash,
    durationSec: parsed.durationSec,
    movingTimeSec: parsed.movingTimeSec,
    elapsedTimeSec: parsed.elapsedTimeSec,
    distanceM: parsed.distanceM,
    summary: cleanSummary,
    dataQuality: parsed.dataQuality,
    metrics: computedMetrics,
    laps: cleanLaps,
    streamsPath,
    rawFilePath,
    ...(gpxPreviewPoints ? { gpxPreviewPoints } : {}),
    metricsVersion: null,
    createdAt: FieldValue.serverTimestamp(),
    processing: { state: "READY" },
  };

  if (parsed.subSport) {
    activityData.subSport = parsed.subSport;
  }

  // Kanonische Aktivitäts-Ablage ausschließlich in der Root-Collection `activities/{id}`
  // (kein veralteter Doppel-Spiegel unter `users/{uid}/activities/{id}`, halbiert Write-Kosten).
  await db.collection("activities").doc(targetActivityId).set(activityData, { merge: true });

  return { activityId: targetActivityId, isDuplicate };
}

/**
 * Abwärtskompatibler Wrapper für parseFitAndSave
 */
export async function parseFitAndSave(
  uid: string,
  activityId: string,
  buffer: Buffer,
  source: "GARMIN" | "FIT_UPLOAD" | "DEMO"
) {
  return parseActivityAndSave(uid, activityId, buffer, source, "activity.fit");
}

/**
 * Filtert Pausen-Lücken (`null`) aus einem 1-Hz-Leistungsstream, sodass Standpausen
 * nicht fälschlich als `0 W` in Durchschnittswerte/NP einfließen. Echte Rollphasen mit
 * explizit aufgezeichneten `0 W` bleiben als gültige Messpunkte erhalten.
 */
export function extractActivePowerSamples(stream: (number | null)[]): number[] {
  const out: number[] = [];
  for (const v of stream) {
    if (typeof v === "number" && Number.isFinite(v) && v >= 0) {
      out.push(v);
    }
  }
  return out;
}

/**
 * Initialisiert die 1-Hz-Telemetrie-Stream-Struktur mit gekappter Längenangabe (max. 48 h).
 */
export function initStreams(lengthSec: number): ActivityStreams {
  const safeLength = Math.max(0, Math.min(Math.floor(lengthSec), MAX_STREAM_DURATION_SEC));
  return {
    version: 1,
    sampleRateSec: 1,
    length: safeLength,
    time: [] as (number | null)[],
    heartRate: [] as (number | null)[],
    power: [] as (number | null)[],
    cadence: [] as (number | null)[],
    speed: [] as (number | null)[],
    altitude: [] as (number | null)[],
    positionLat: [] as (number | null)[],
    positionLng: [] as (number | null)[],
    temperature: [] as (number | null)[],
    coreTemperature: [] as (number | null)[],
    leftRightBalance: [] as (number | null)[],
    stanceTime: [] as (number | null)[],
    verticalOscillation: [] as (number | null)[],
    stepLength: [] as (number | null)[],
  };
}

/**
 * Erweitert alle 1-Hz-Stream-Arrays bis zum Ziel-Index, begrenzt jedoch strikt auf
 * `MAX_STREAM_DURATION_SEC - 1` (48 Stunden), um Speicher-DoS auszuschließen.
 */
export function expandStreamsTo(streams: ActivityStreams, targetOffset: number) {
  if (!Number.isFinite(targetOffset) || targetOffset < 0) return;
  const clampedTarget = Math.min(Math.floor(targetOffset), MAX_STREAM_DURATION_SEC - 1);
  while (streams.time.length <= clampedTarget) {
    const idx = streams.time.length;
    streams.time.push(idx);
    streams.heartRate.push(null);
    streams.power.push(null);
    streams.cadence.push(null);
    streams.speed.push(null);
    streams.altitude.push(null);
    streams.positionLat.push(null);
    streams.positionLng.push(null);
    streams.temperature.push(null);
    streams.coreTemperature.push(null);
    streams.leftRightBalance.push(null);
    streams.stanceTime.push(null);
    streams.verticalOscillation.push(null);
    streams.stepLength.push(null);
  }
}

function haversineDistanceM(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const R = 6371000;
  const dLat = (lat2 - lat1) * (Math.PI / 180);
  const dLon = (lon2 - lon1) * (Math.PI / 180);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(lat1 * (Math.PI / 180)) * Math.cos(lat2 * (Math.PI / 180)) *
    Math.sin(dLon / 2) * Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c;
}

/**
 * Extrahiert eine kompakte, gleichmäßig abgetastete GPS-Vorschau (Standard: max. 48 Punkte)
 * aus den geparsten 1-Hz-Positionsstreams für Kachel- und Chat-Vorschauen.
 *
 * Was: Filtert gültige Koordinatenpaare (`positionLat` / `positionLng`) und reduziert sie
 * gleichmäßig auf höchstens `maxPreview` Punkte (auf 5 Nachkommastellen gerundet).
 * Warum: Einheitliche Quelle für Erst-Import (`parseActivityAndSave`) und idempotentes
 * `.fit`-Reprocessing (`reprocessFitStreamsForUser`).
 *
 * @param streams Geparste 1-Hz-Telemetrie-Streams
 * @param maxPreview Maximale Anzahl Vorschau-Punkte (Standard: 48)
 * @returns Array aus `{ lat, lng }` oder `undefined`, falls weniger als 2 valide Punkte vorliegen
 */
export function buildGpxPreviewPoints(
  streams: ActivityStreams,
  maxPreview = 48
): { lat: number; lng: number }[] | undefined {
  const validGps: { lat: number; lng: number }[] = [];
  const latArr = streams.positionLat || [];
  const lngArr = streams.positionLng || [];
  const gpsLen = Math.min(latArr.length, lngArr.length);

  for (let i = 0; i < gpsLen; i++) {
    const la = latArr[i];
    const ln = lngArr[i];
    if (
      typeof la === "number" &&
      typeof ln === "number" &&
      Number.isFinite(la) &&
      Number.isFinite(ln)
    ) {
      validGps.push({ lat: Number(la.toFixed(5)), lng: Number(ln.toFixed(5)) });
    }
  }

  if (validGps.length < 2) {
    return undefined;
  }

  if (validGps.length <= maxPreview) {
    return validGps;
  }

  const preview: { lat: number; lng: number }[] = [];
  const step = (validGps.length - 1) / (maxPreview - 1);
  for (let i = 0; i < maxPreview; i++) {
    const idx = Math.min(validGps.length - 1, Math.round(i * step));
    preview.push(validGps[idx]);
  }
  return preview;
}
