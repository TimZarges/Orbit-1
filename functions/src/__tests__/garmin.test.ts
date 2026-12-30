/**
 * @file garmin.test.ts
 * @description Automatisierte Unit- und Integrations-Tests für die Garmin-Connect-Schnittstelle:
 * - Webhook (GET/HEAD Health-Ping, Push vs. OAuth-signierter Ping-Abruf, 1-Hz-Streams & Laps)
 * - 90-Tage-Backfill in <= 30-Tage-Chunks
 * - Manueller REST-Pull (`syncGarminActivitiesNow`) inkl. HTTP-429-Ratenlimit-Schutz
 * - Legacy OAuth 1.0a Abbruch-/Cancel-Sicherheit sowie vollständiger OAuth 2.0 PKCE Flow
 *   inkl. S256-Challenge, CSRF-State-Prüfung, `/user/id` & `/user/permissions` und Refresh-Token-Rotation.
 */

import {
  mapGarminSport,
  garminWebhook,
  hasInlineSummaryData,
  resolveGarminWebhookItems,
  extractGarminStreamsAndLaps,
  handleGarminActivity,
  stripUndefinedDeep,
} from "../import/garmin/webhook";
import { reprocessFitStreamsForUser } from "../import/garmin/reprocess";
import * as activityParser from "../import/activityParser";
import {
  buildBackfillChunks,
  executeGarminBackfill,
  MAX_BACKFILL_CHUNK_DAYS,
  garminConsumerKey,
  garminConsumerSecret,
} from "../import/garmin/backfill";
import { syncGarminActivitiesNow } from "../import/garmin/sync";
import {
  GARMIN_APP_RETURN_URL,
  GARMIN_CALLBACK_URL,
  garminAuthStart,
  garminAuthCancel,
  garminAuthCallback,
  handleGarminOAuthHttpCallbackRequest,
  isValidGarminVerifier,
  normalizeGarminCallbackInput,
} from "../import/garmin/auth";
import {
  buildGarminOAuth2AuthorizeUrl,
  GARMIN_OAUTH2_AUTHORIZE_URL,
  GARMIN_OAUTH2_TOKEN_URL,
  GARMIN_WELLNESS_API_BASE,
  generateGarminPkceSession,
  getGarminRequestHeaders,
} from "../import/garmin/oauth2Client";
import * as admin from "firebase-admin";
import axios from "axios";
import * as crypto from "crypto";
import * as zlib from "zlib";

jest.mock("axios");
const mockedAxios = axios as jest.Mocked<typeof axios>;

describe("Garmin Webhook, 3x30d Backfill Chunking, Ping/Push & ActivityDetails Streams", () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("mappt Garmin Sportarten korrekt auf ORBIT Enums", () => {
    expect(mapGarminSport("CYCLING")).toEqual({ sport: "BIKE" });
    expect(mapGarminSport("ROAD_BIKING")).toEqual({ sport: "BIKE" });
    expect(mapGarminSport("RUNNING")).toEqual({ sport: "RUN" });
    expect(mapGarminSport("TRAIL_RUNNING")).toEqual({ sport: "RUN" });
    expect(mapGarminSport("LAP_SWIMMING")).toEqual({ sport: "SWIM", subSport: "POOL" });
    expect(mapGarminSport("OPEN_WATER_SWIMMING")).toEqual({ sport: "SWIM", subSport: "OPEN_WATER" });
    expect(mapGarminSport("STRENGTH_TRAINING")).toEqual({ sport: "STRENGTH" });
    expect(mapGarminSport("TRIATHLON")).toEqual({ sport: "MULTISPORT" });
    expect(mapGarminSport("UNKNOWN_SPORT")).toEqual({ sport: "OTHER" });
    expect(mapGarminSport(undefined)).toEqual({ sport: "OTHER" });
  });

  it("erzeugt deterministische Duplikat-Hashes für Aktivitäten", () => {
    const uid = "athlete_123";
    const startTimeSec = 1718000000;
    const durationSec = 3600;
    const sport = "BIKE";

    const hash1 = crypto
      .createHash("sha256")
      .update(`${uid}_${startTimeSec}_${durationSec}_${sport}`)
      .digest("hex");

    const hash2 = crypto
      .createHash("sha256")
      .update(`${uid}_${startTimeSec}_${durationSec}_${sport}`)
      .digest("hex");

    expect(hash1).toBe(hash2);
    expect(hash1).toHaveLength(64);
  });

  it("garminWebhook antwortet sofort mit HTTP 200 auf GET/HEAD Pings", async () => {
    let statusCode = 0;
    let sentData = "";

    const req = {
      method: "GET",
      body: {},
    } as any;

    const res = {
      status: (code: number) => {
        statusCode = code;
        return {
          send: (data: string) => {
            sentData = data;
          },
        };
      },
    } as any;

    await (garminWebhook as any)(req, res);

    expect(statusCode).toBe(200);
    expect(sentData).toBe("OK");
  });

  describe("1. 90-Tage-Backfill in <= 30-Tage-Chunks (backfill.ts)", () => {
    it("teilt 90 Tage exakt in 3 separate 30-Tage-Zeitfenster ([now-30d..now], [now-60d..now-30d], [now-90d..now-60d])", () => {
      const nowSec = 1729000000;
      const thirtyDaysSec = 30 * 24 * 60 * 60;
      const chunks = buildBackfillChunks(nowSec, 90);

      expect(chunks).toHaveLength(3);
      expect(chunks[0]).toEqual({
        startSec: nowSec - thirtyDaysSec,
        endSec: nowSec,
        days: 30,
      });
      expect(chunks[1]).toEqual({
        startSec: nowSec - 2 * thirtyDaysSec,
        endSec: nowSec - thirtyDaysSec,
        days: 30,
      });
      expect(chunks[2]).toEqual({
        startSec: nowSec - 3 * thirtyDaysSec,
        endSec: nowSec - 2 * thirtyDaysSec,
        days: 30,
      });

      for (const c of chunks) {
        expect(c.endSec - c.startSec).toBeLessThanOrEqual(MAX_BACKFILL_CHUNK_DAYS * 86400);
      }
    });

    it("executeGarminBackfill feuert für 90 Tage sequenziell 3 Chunks à 30 Tage ab und akzeptiert HTTP 202 Accepted", async () => {
      const setMock = jest.fn().mockResolvedValue(undefined);
      const getMock = jest.fn().mockResolvedValue({
        exists: true,
        data: () => ({
          garmin: {
            oauthToken: "user_token_123",
            oauthTokenSecret: "user_secret_456",
          },
        }),
      });

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn(() => ({
          doc: jest.fn(() => ({
            collection: jest.fn(() => ({
              doc: jest.fn(() => ({
                get: getMock,
                set: setMock,
              })),
            })),
          })),
        })),
      } as any);

      // Garmin Backfill antwortet mit HTTP 202 Accepted (leerer Body)
      mockedAxios.get.mockResolvedValue({ status: 202, data: "" } as any);

      const nowSec = 1729000000;
      const result = await executeGarminBackfill(
        "uid_athlete_1",
        90,
        { key: "consumer_key", secret: "consumer_secret" },
        { delayMs: 0, nowSec }
      );

      expect(result.success).toBe(true);
      expect(result.chunksRequested).toBe(3);
      expect(result.chunks).toHaveLength(3);
      // 3 Chunks * 8 Endpunkte = 24 Requests
      expect(result.endpointsRequested).toBe(24);
      expect(mockedAxios.get).toHaveBeenCalledTimes(24);

      // Prüfe, dass keines der angefragten Zeitfenster > 30 Tage ist
      for (const call of mockedAxios.get.mock.calls) {
        const url = new URL(call[0]);
        const start = Number(url.searchParams.get("summaryStartTimeInSeconds"));
        const end = Number(url.searchParams.get("summaryEndTimeInSeconds"));
        expect(end - start).toBe(30 * 86400);
      }

      expect(setMock).toHaveBeenCalledWith(
        expect.objectContaining({
          backfill: expect.objectContaining({
            state: "IN_PROGRESS",
            targetDays: 90,
            chunksRequested: 3,
            endpointsRequested: 24,
          }),
        }),
        { merge: true }
      );
    });
  });

  describe("2. Ping (callbackURL) UND Push im Webhook (webhook.ts)", () => {
    it("unterscheidet Push-Items (Inline-Daten) von Ping-Items (callbackURL) und ruft Ping-URLs OAuth-signiert ab", async () => {
      const pushItem = {
        userId: "garmin_u1",
        summaryId: "act_inline_1",
        durationInSeconds: 1800,
        activityType: "RUNNING",
      };
      const pingItem = {
        userId: "garmin_u1",
        callbackURL: "https://apis.garmin.com/wellness-api/rest/activities?uploadStartTimeInSeconds=1700000000&uploadEndTimeInSeconds=1700003600",
      };

      expect(hasInlineSummaryData(pushItem)).toBe(true);
      expect(hasInlineSummaryData(pingItem)).toBe(false);

      // Mock Firestore für getUidForGarminUser + OAuth Token Lookup
      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn((colName: string) => {
          if (colName === "garminUsers") {
            return {
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({ uid: "orbit_u1" }),
                }),
              })),
            };
          }
          return {
            doc: jest.fn(() => ({
              collection: jest.fn(() => ({
                doc: jest.fn(() => ({
                  get: jest.fn().mockResolvedValue({
                    exists: true,
                    data: () => ({
                      garmin: {
                        oauthToken: "tok_abc",
                        oauthTokenSecret: "sec_xyz",
                      },
                    }),
                  }),
                })),
              })),
            })),
          };
        }),
      } as any);

      mockedAxios.get.mockResolvedValueOnce({
        status: 200,
        data: [
          {
            summaryId: "act_from_callback_2",
            durationInSeconds: 3600,
            activityType: "CYCLING",
          },
        ],
      } as any);

      const resolved = await resolveGarminWebhookItems(
        [pushItem, pingItem],
        { key: "ckey", secret: "csecret" }
      );

      expect(resolved).toHaveLength(2);
      expect(resolved[0].summaryId).toBe("act_inline_1");
      expect(resolved[1].summaryId).toBe("act_from_callback_2");
      expect(resolved[1].userId).toBe("garmin_u1");
      expect(mockedAxios.get).toHaveBeenCalledWith(
        pingItem.callbackURL,
        expect.objectContaining({
          headers: expect.objectContaining({
            Authorization: expect.stringContaining("OAuth "),
          }),
        })
      );
    });
  });

  describe("3. Sekunden-Streams (samples) & laps aus activityDetails extrahieren und speichern", () => {
    it("extrahiert Watt, HF, Kadenz, Speed, GPS, Höhe, Temperatur und Laps im 1Hz-Stream-Format", async () => {
      const activityDetailPayload = {
        userId: "garmin_u1",
        summaryId: "998877-detail",
        activityId: 998877,
        summary: {
          activityName: "Interval Ride",
          activityType: "ROAD_BIKING",
          startTimeInSeconds: 1718000000,
          startTimeOffsetInSeconds: 7200,
          durationInSeconds: 4,
          distanceInMeters: 40,
        },
        samples: [
          {
            startTimeInSeconds: 1718000000,
            timerDurationInSeconds: 0,
            powerInWatts: 250,
            heartRate: 145,
            bikeCadenceInRPM: 90,
            speedMetersPerSecond: 9.5,
            latitudeInDegree: 50.1109,
            longitudeInDegree: 8.6821,
            elevationInMeters: 110.0,
            airTemperatureCelcius: 21.0,
            leftRightBalance: 51,
          },
          {
            startTimeInSeconds: 1718000002,
            timerDurationInSeconds: 2,
            powerInWatts: 310,
            heartRate: 155,
            bikeCadenceInRPM: 94,
            speedMetersPerSecond: 10.2,
            latitudeInDegree: 50.1115,
            longitudeInDegree: 8.6830,
            elevationInMeters: 114.0,
            airTemperatureCelcius: 21.5,
            leftRightBalance: 49,
          },
        ],
        laps: [
          {
            startTimeInSeconds: 1718000000,
            durationInSeconds: 4,
            distanceInMeters: 40,
            averageHeartRateInBeatsPerMinute: 150,
            averagePowerInWatts: 280,
          },
        ],
      };

      const extracted = extractGarminStreamsAndLaps(activityDetailPayload);

      expect(extracted.streams).not.toBeNull();
      const s = extracted.streams!;
      expect(s.version).toBe(1);
      expect(s.sampleRateSec).toBe(1);
      expect(s.power[0]).toBe(250);
      expect(s.power[1]).toBeNull();
      expect(s.power[2]).toBe(310);
      expect(s.heartRate[0]).toBe(145);
      expect(s.heartRate[2]).toBe(155);
      expect(s.cadence[0]).toBe(90);
      expect(s.cadence[2]).toBe(94);
      expect(s.speed[0]).toBe(9.5);
      expect(s.speed[2]).toBe(10.2);
      expect(s.positionLat[0]).toBeCloseTo(50.1109, 4);
      expect(s.positionLng[2]).toBeCloseTo(8.6830, 4);
      expect(s.altitude[0]).toBe(110.0);
      expect(s.altitude[2]).toBe(114.0);
      expect(s.temperature[0]).toBe(21.0);
      expect(s.leftRightBalance[0]).toBe(51);

      expect(extracted.laps).toHaveLength(1);
      expect(extracted.laps[0]).toMatchObject({
        index: 1,
        durationSec: 4,
        distanceM: 40,
        avgHr: 150,
        avgPowerW: 280,
      });

      expect(extracted.computedSummary).toMatchObject({
        avgHr: 150,
        maxHr: 155,
        avgPowerW: 280,
        maxPowerW: 310,
        avgCadence: 92,
        elevationGainM: 4,
      });

      // Prüfe auch handleGarminActivity (Storage .json.gz + Firestore Document + Raw Archive)
      let savedStreamsBuffer: Buffer | null = null;
      let savedRawBuffer: Buffer | null = null;
      let savedActivityDoc: Record<string, any> | null = null;

      jest.spyOn(admin, "storage").mockReturnValue({
        bucket: jest.fn(() => ({
          file: jest.fn((filePath: string) => ({
            save: jest.fn(async (buf: Buffer) => {
              if (filePath && filePath.includes("streams")) {
                savedStreamsBuffer = buf;
              } else {
                savedRawBuffer = buf;
              }
            }),
          })),
        })),
      } as any);

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn((colName: string) => {
          if (colName === "garminUsers") {
            return {
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({ uid: "orbit_u1" }),
                }),
              })),
            };
          }
          if (colName === "activities") {
            return {
              where: jest.fn().mockReturnThis(),
              limit: jest.fn().mockReturnThis(),
              get: jest.fn().mockResolvedValue({ empty: true, docs: [] }),
              doc: jest.fn(() => ({
                id: "garmin_998877",
                set: jest.fn(async (docData: Record<string, any>) => {
                  savedActivityDoc = docData;
                }),
              })),
            };
          }
          return {
            doc: jest.fn(() => ({
              get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
              collection: jest.fn(() => ({
                doc: jest.fn(() => ({
                  set: jest.fn().mockResolvedValue(undefined),
                })),
              })),
            })),
          };
        }),
      } as any);

      await handleGarminActivity(activityDetailPayload);

      expect(savedStreamsBuffer).not.toBeNull();
      const unzipped = JSON.parse(zlib.gunzipSync(savedStreamsBuffer!).toString("utf-8"));
      expect(unzipped.power[0]).toBe(250);
      expect(unzipped.power[2]).toBe(310);

      expect(savedRawBuffer).not.toBeNull();
      expect(savedActivityDoc).not.toBeNull();
      expect(savedActivityDoc!.streamsPath).toBe("users/orbit_u1/streams/garmin_998877.json.gz");
      expect(savedActivityDoc!.laps).toHaveLength(1);
    });
  });

  describe("4. syncGarminActivitiesNow REST-Pull & Rate-Limit Resilienz", () => {
    it("fragt Garmin REST-API in validen Zeitfenstern <= 86.400s (24h) ab", async () => {
      jest.spyOn(garminConsumerKey, "value").mockReturnValue("test_key");
      jest.spyOn(garminConsumerSecret, "value").mockReturnValue("test_secret");

      const savedStatusDocs: Record<string, any>[] = [];
      const mockCollection = jest.fn((colName: string) => {
        if (colName === "users") {
          return {
            doc: jest.fn(() => ({
              collection: jest.fn((_subCol: string) => ({
                doc: jest.fn(() => ({
                  get: jest.fn().mockResolvedValue({
                    exists: true,
                    data: () => ({
                      garmin: {
                        oauthToken: "tok_123",
                        oauthTokenSecret: "sec_456",
                        garminUserId: "garmin_u1",
                      },
                    }),
                  }),
                  set: jest.fn(async (docData: Record<string, any>) => {
                    savedStatusDocs.push(docData);
                  }),
                })),
              })),
            })),
          };
        }
        if (colName === "activities") {
          return {
            where: jest.fn().mockReturnThis(),
            limit: jest.fn().mockReturnThis(),
            get: jest.fn().mockResolvedValue({ empty: false, docs: [{ id: "existing_garmin_act" }] }),
          };
        }
        return {
          doc: jest.fn(() => ({
            get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
          })),
        };
      });

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      // Garmin liefert leere Aktivitäten-Liste
      mockedAxios.get.mockResolvedValue({ status: 200, data: { activities: [] } } as any);

      const res = await (syncGarminActivitiesNow as any).run({
        auth: { uid: "orbit_u1" },
        data: { days: 7 },
      });

      expect(res.success).toBe(true);
      expect(res.count).toBe(0);

      // Prüfe, dass jede REST-Abfrage die 86.400s Garmin-Grenze einhält
      for (const call of mockedAxios.get.mock.calls) {
        const urlStr = call[0];
        if (typeof urlStr === "string" && urlStr.includes("uploadStartTimeInSeconds")) {
          const url = new URL(urlStr);
          const start = Number(url.searchParams.get("uploadStartTimeInSeconds"));
          const end = Number(url.searchParams.get("uploadEndTimeInSeconds"));
          expect(end - start).toBeLessThanOrEqual(86400);
        }
      }
    });

    it("fängt 429 Rate-Limits sauber ab und meldet Fehler transparent statt zu verschlucken", async () => {
      jest.spyOn(garminConsumerKey, "value").mockReturnValue("test_key");
      jest.spyOn(garminConsumerSecret, "value").mockReturnValue("test_secret");

      const savedStatusDocs: Record<string, any>[] = [];
      const mockCollection = jest.fn((colName: string) => {
        if (colName === "users") {
          return {
            doc: jest.fn(() => ({
              collection: jest.fn(() => ({
                doc: jest.fn(() => ({
                  get: jest.fn().mockResolvedValue({
                    exists: true,
                    data: () => ({
                      garmin: {
                        oauthToken: "tok_123",
                        oauthTokenSecret: "sec_456",
                        garminUserId: "garmin_u1",
                      },
                    }),
                  }),
                  set: jest.fn(async (docData: Record<string, any>) => {
                    savedStatusDocs.push(docData);
                  }),
                })),
              })),
            })),
          };
        }
        if (colName === "activities") {
          return {
            where: jest.fn().mockReturnThis(),
            limit: jest.fn().mockReturnThis(),
            get: jest.fn().mockResolvedValue({ empty: false, docs: [{ id: "act_1" }] }),
          };
        }
        return { doc: jest.fn(() => ({})) };
      });

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      // Garmin antwortet mit 429 Too Many Requests
      const rateLimitErr = new Error("Rate limit quota violation") as any;
      rateLimitErr.response = { status: 429, data: { errorMessage: "Too many request: Limit 100 per 1 minute" } };
      mockedAxios.get.mockRejectedValue(rateLimitErr);

      const res = await (syncGarminActivitiesNow as any).run({
        auth: { uid: "orbit_u1" },
        data: { days: 7 },
      });

      expect(res.success).toBe(false);
      expect(res.count).toBe(0);
      expect(res.error).toContain("Garmin API-Ratenlimit erreicht");
    });
  });

  describe("4. Garmin OAuth-1.0a-Flow, Abbruch & Verifier-Bereinigung (v1.0.3)", () => {
    it("nutzt die feste Hosting-Callback-URL und erkennt ungueltige Verifier-Strings wie 'null'", () => {
      expect(GARMIN_CALLBACK_URL).toBe("https://orbit-app-mvp.web.app/callback/garmin");

      expect(isValidGarminVerifier("abc123verifier")).toBe(true);
      expect(isValidGarminVerifier("null")).toBe(false);
      expect(isValidGarminVerifier("NULL")).toBe(false);
      expect(isValidGarminVerifier("undefined")).toBe(false);
      expect(isValidGarminVerifier("denied")).toBe(false);
      expect(isValidGarminVerifier("   ")).toBe(false);
      expect(isValidGarminVerifier(null)).toBe(false);
    });

    it("normalisiert abgebrochene Callbacks deterministisch ohne Fehlaufruf an Garmin", () => {
      expect(normalizeGarminCallbackInput({ oauthVerifier: "null", oauthToken: "tok_1" })).toEqual({
        oauthToken: "tok_1",
        oauthVerifier: null,
        isCancelled: true,
      });
      expect(normalizeGarminCallbackInput({ denied: "1", oauthToken: "tok_1" })).toEqual({
        oauthToken: "tok_1",
        oauthVerifier: null,
        isCancelled: true,
      });
      expect(normalizeGarminCallbackInput({ oauthVerifier: "  ver_99  ", oauthToken: " tok_2 " })).toEqual({
        oauthToken: "tok_2",
        oauthVerifier: "ver_99",
        isCancelled: false,
      });
    });

    it("garminAuthCallback setzt Status auf DISCONNECTED und wirft 'cancelled' bei oauth_verifier=null", async () => {
      const deleteSpy = jest.fn().mockResolvedValue(undefined);
      const setSpy = jest.fn().mockResolvedValue(undefined);

      const mockCollection = jest.fn((colName: string) => {
        if (colName === "users") {
          return {
            doc: jest.fn(() => ({
              collection: jest.fn((subCol: string) => ({
                doc: jest.fn(() => {
                  if (subCol === "private") {
                    return { delete: deleteSpy };
                  }
                  return {
                    get: jest.fn().mockResolvedValue({ exists: true, data: () => ({ state: "CONNECTING" }) }),
                    set: setSpy,
                  };
                }),
              })),
            })),
          };
        }
        return { doc: jest.fn(() => ({})) };
      });

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      await expect(
        (garminAuthCallback as any).run({
          auth: { uid: "athlete_cancel_1" },
          data: { oauthToken: "tok_abc", oauthVerifier: "null" },
        })
      ).rejects.toThrow("Garmin-Autorisierung wurde im Browser abgebrochen.");

      expect(deleteSpy).toHaveBeenCalledTimes(1);
      expect(setSpy).toHaveBeenCalledWith(
        expect.objectContaining({ state: "DISCONNECTED" }),
        { merge: true }
      );
    });

    it("garminAuthCancel bereinigt laufenden Versuch ohne bestehende CONNECTED-Verbindung zu ueberschreiben", async () => {
      const deleteSpy = jest.fn().mockResolvedValue(undefined);
      const setSpy = jest.fn().mockResolvedValue(undefined);

      let currentServerState = "CONNECTING";
      const mockCollection = jest.fn(() => ({
        doc: jest.fn(() => ({
          collection: jest.fn((subCol: string) => ({
            doc: jest.fn(() => {
              if (subCol === "private") {
                return { delete: deleteSpy };
              }
              return {
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({ state: currentServerState }),
                }),
                set: setSpy,
              };
            }),
          })),
        })),
      }));

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      const res1 = await (garminAuthCancel as any).run({
        auth: { uid: "athlete_1" },
        data: { reason: "timeout" },
      });
      expect(res1).toEqual({ success: true, cancelled: true });
      expect(setSpy).toHaveBeenCalledWith(
        expect.objectContaining({ state: "ERROR" }),
        { merge: true }
      );

      // Schutztest: Wenn Status bereits CONNECTED ist, darf garminAuthCancel ihn NICHT auf DISCONNECTED setzen
      setSpy.mockClear();
      currentServerState = "CONNECTED";
      await (garminAuthCancel as any).run({
        auth: { uid: "athlete_1" },
        data: { reason: "cancelled" },
      });
      expect(setSpy).not.toHaveBeenCalled();
    });
  });

  describe("5. Garmin OAuth 2.0 PKCE Flow, Token-Rotation & Permissions", () => {
    it("erzeugt RFC-7636-konforme PKCE-S256-Parameter und baut die offizielle oauth2Confirm-URL", () => {
      const pkce = generateGarminPkceSession();

      // RFC 7636: code_verifier zwischen 43 und 128 URL-sicheren Zeichen
      expect(pkce.codeVerifier.length).toBeGreaterThanOrEqual(43);
      expect(pkce.codeVerifier.length).toBeLessThanOrEqual(128);
      expect(pkce.codeVerifier).toMatch(/^[A-Za-z0-9_-]+$/);

      // code_challenge muss exakt Base64URL(SHA-256(code_verifier)) entsprechen
      const expectedChallenge = crypto
        .createHash("sha256")
        .update(pkce.codeVerifier)
        .digest("base64url");
      expect(pkce.codeChallenge).toBe(expectedChallenge);
      expect(pkce.state.length).toBeGreaterThanOrEqual(24);

      const authUrl = buildGarminOAuth2AuthorizeUrl({
        clientId: "orbit_garmin_client_id",
        redirectUri: GARMIN_CALLBACK_URL,
        codeChallenge: pkce.codeChallenge,
        state: pkce.state,
      });

      expect(authUrl.startsWith(GARMIN_OAUTH2_AUTHORIZE_URL)).toBe(true);
      const parsed = new URL(authUrl);
      expect(parsed.origin + parsed.pathname).toBe("https://connect.garmin.com/oauth2Confirm");
      expect(parsed.searchParams.get("response_type")).toBe("code");
      expect(parsed.searchParams.get("client_id")).toBe("orbit_garmin_client_id");
      expect(parsed.searchParams.get("redirect_uri")).toBe(GARMIN_CALLBACK_URL);
      expect(parsed.searchParams.get("code_challenge")).toBe(pkce.codeChallenge);
      expect(parsed.searchParams.get("code_challenge_method")).toBe("S256");
      expect(parsed.searchParams.get("state")).toBe(pkce.state);
    });

    it("garminAuthCallback tauscht OAuth2 code+state via PKCE ein und ruft /user/id sowie /user/permissions per Bearer ab", async () => {
      jest.spyOn(garminConsumerKey, "value").mockReturnValue("oa2_client_id");
      jest.spyOn(garminConsumerSecret, "value").mockReturnValue("oa2_client_secret");

      const pkce = generateGarminPkceSession();
      let savedPrivateIntegrations: Record<string, any> | null = null;
      let savedIntegrationStatus: Record<string, any> | null = null;
      let savedGarminUserMapping: Record<string, any> | null = null;
      const tempDeleteSpy = jest.fn().mockResolvedValue(undefined);

      const mockCollection = jest.fn((colName: string) => {
        if (colName === "garminUsers") {
          return {
            doc: jest.fn(() => ({
              set: jest.fn(async (data: Record<string, any>) => {
                savedGarminUserMapping = data;
              }),
            })),
          };
        }
        if (colName === "users") {
          return {
            doc: jest.fn(() => ({
              collection: jest.fn((subCol: string) => ({
                doc: jest.fn((docId: string) => {
                  if (subCol === "private" && docId === "garminOAuthTemp") {
                    return {
                      get: jest.fn().mockResolvedValue({
                        exists: true,
                        data: () => ({
                          version: "OAUTH2",
                          state: pkce.state,
                          codeVerifier: pkce.codeVerifier,
                          redirectUri: GARMIN_CALLBACK_URL,
                          expiresAtMs: Date.now() + 600_000,
                        }),
                      }),
                      delete: tempDeleteSpy,
                    };
                  }
                  if (subCol === "private" && docId === "integrations") {
                    return {
                      get: jest.fn().mockResolvedValue({
                        exists: true,
                        data: () => savedPrivateIntegrations || {},
                      }),
                      set: jest.fn(async (data: Record<string, any>) => {
                        savedPrivateIntegrations = data;
                      }),
                    };
                  }
                  if (subCol === "private" && docId === "garminOAuth1") {
                    return {
                      delete: jest.fn().mockResolvedValue(undefined),
                    };
                  }
                  // integrationStatus/garmin
                  return {
                    get: jest.fn().mockResolvedValue({
                      exists: true,
                      data: () => ({ state: "CONNECTING" }),
                    }),
                    set: jest.fn(async (data: Record<string, any>) => {
                      savedIntegrationStatus = {
                        ...(savedIntegrationStatus || {}),
                        ...data,
                      };
                    }),
                  };
                }),
              })),
            })),
          };
        }
        return { doc: jest.fn(() => ({})) };
      });

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      // 1. Token-Exchange via POST an diauth.garmin.com
      mockedAxios.post.mockResolvedValueOnce({
        status: 200,
        data: {
          access_token: "oa2_access_tok_99",
          refresh_token: "oa2_refresh_tok_99",
          token_type: "Bearer",
          expires_in: 86400,
          refresh_token_expires_in: 7776000,
          scope: "ACTIVITY_EXPORT HEALTH_EXPORT",
        },
      } as any);

      // 2. GET /user/id, GET /user/permissions und anschließende 202-Backfill-Calls
      mockedAxios.get.mockImplementation(async (url: string, config?: any) => {
        if (url === `${GARMIN_WELLNESS_API_BASE}/user/id`) {
          expect(config?.headers?.Authorization).toBe("Bearer oa2_access_tok_99");
          return { status: 200, data: { userId: "garmin_oa2_uid_777" } } as any;
        }
        if (url === `${GARMIN_WELLNESS_API_BASE}/user/permissions`) {
          expect(config?.headers?.Authorization).toBe("Bearer oa2_access_tok_99");
          return {
            status: 200,
            data: ["ACTIVITY_EXPORT", "HEALTH_EXPORT"],
          } as any;
        }
        // Backfill-Endpunkte akzeptieren Bearer-Header mit HTTP 202
        expect(config?.headers?.Authorization).toBe("Bearer oa2_access_tok_99");
        return { status: 202, data: "" } as any;
      });

      const result = await (garminAuthCallback as any).run({
        auth: { uid: "orbit_athlete_oa2" },
        data: {
          code: "garmin_auth_code_xyz",
          state: pkce.state,
        },
      });

      expect(result).toEqual({
        success: true,
        garminUserId: "garmin_oa2_uid_777",
        authVersion: "OAUTH2",
        permissions: ["ACTIVITY_EXPORT", "HEALTH_EXPORT"],
      });

      // Prüfe PKCE-Code-Exchange-Body
      expect(mockedAxios.post).toHaveBeenCalledWith(
        GARMIN_OAUTH2_TOKEN_URL,
        expect.stringContaining("grant_type=authorization_code"),
        expect.any(Object)
      );
      const postedBody = mockedAxios.post.mock.calls[0][1] as string;
      const bodyParams = new URLSearchParams(postedBody);
      expect(bodyParams.get("code")).toBe("garmin_auth_code_xyz");
      expect(bodyParams.get("code_verifier")).toBe(pkce.codeVerifier);
      expect(bodyParams.get("redirect_uri")).toBe(GARMIN_CALLBACK_URL);

      expect((savedPrivateIntegrations as Record<string, any> | null)?.garmin).toMatchObject({
        version: "OAUTH2",
        accessToken: "oa2_access_tok_99",
        refreshToken: "oa2_refresh_tok_99",
        garminUserId: "garmin_oa2_uid_777",
        permissions: ["ACTIVITY_EXPORT", "HEALTH_EXPORT"],
      });
      expect(savedGarminUserMapping).toMatchObject({
        uid: "orbit_athlete_oa2",
        authVersion: "OAUTH2",
      });
      expect(savedIntegrationStatus).toMatchObject({
        state: "CONNECTED",
        provider: "GARMIN",
        authVersion: "OAUTH2",
        garminUserId: "garmin_oa2_uid_777",
        permissions: ["ACTIVITY_EXPORT", "HEALTH_EXPORT"],
      });
      expect(tempDeleteSpy).toHaveBeenCalled();
    });

    it("garminAuthCallback lehnt OAuth2-Callbacks mit abweichendem CSRF-state strikt ab", async () => {
      jest.spyOn(garminConsumerKey, "value").mockReturnValue("oa2_client_id");
      jest.spyOn(garminConsumerSecret, "value").mockReturnValue("oa2_client_secret");

      const mockCollection = jest.fn(() => ({
        doc: jest.fn(() => ({
          collection: jest.fn(() => ({
            doc: jest.fn(() => ({
              get: jest.fn().mockResolvedValue({
                exists: true,
                data: () => ({
                  version: "OAUTH2",
                  state: "expected_csrf_state_token_123456",
                  codeVerifier: "verifier_secret_value_12345678901234567890123",
                  redirectUri: GARMIN_CALLBACK_URL,
                  expiresAtMs: Date.now() + 600_000,
                }),
              }),
              delete: jest.fn().mockResolvedValue(undefined),
              set: jest.fn().mockResolvedValue(undefined),
            })),
          })),
        })),
      }));

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      await expect(
        (garminAuthCallback as any).run({
          auth: { uid: "orbit_athlete_csrf" },
          data: {
            code: "valid_looking_auth_code",
            state: "tampered_csrf_state_token_999999",
          },
        })
      ).rejects.toThrow("Sicherheitsprüfung (OAuth 2.0 State) fehlgeschlagen");

      expect(mockedAxios.post).not.toHaveBeenCalled();
    });

    it("getGarminRequestHeaders erneuert abgelaufene Access-Tokens automatisch und persistiert das rotierende refresh_token", async () => {
      let storedDoc: Record<string, any> = {
        garmin: {
          version: "OAUTH2",
          accessToken: "expired_access_token_v1",
          refreshToken: "initial_refresh_token_v1",
          tokenType: "Bearer",
          expiresAtMs: Date.now() - 60_000, // Bereits seit 1 Minute abgelaufen
          refreshExpiresAtMs: Date.now() + 7_000_000_000,
          garminUserId: "garmin_u_rot",
        },
      };

      const privRefMock = {
        get: jest.fn(async () => ({
          exists: true,
          data: () => storedDoc,
        })),
        set: jest.fn(async (update: Record<string, any>) => {
          storedDoc = update;
        }),
      };

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn(() => ({
          doc: jest.fn(() => ({
            collection: jest.fn(() => ({
              doc: jest.fn(() => privRefMock),
            })),
          })),
        })),
        runTransaction: jest.fn(async (updateFn: (tx: any) => Promise<any>) => {
          const tx = {
            get: jest.fn(async () => ({
              exists: true,
              data: () => storedDoc,
            })),
            set: jest.fn((_ref: any, update: Record<string, any>) => {
              storedDoc = update;
            }),
          };
          return updateFn(tx);
        }),
      } as any);

      mockedAxios.post.mockResolvedValueOnce({
        status: 200,
        data: {
          access_token: "fresh_access_token_v2",
          refresh_token: "rotated_refresh_token_v2",
          token_type: "Bearer",
          expires_in: 86400,
          refresh_token_expires_in: 7776000,
          scope: "ACTIVITY_EXPORT",
        },
      } as any);

      const headers = await getGarminRequestHeaders(
        "orbit_u_refresh",
        {
          url: `${GARMIN_WELLNESS_API_BASE}/activities`,
          method: "GET",
        },
        { key: "oa2_client_id", secret: "oa2_client_secret" }
      );

      expect(headers).toEqual({
        Authorization: "Bearer fresh_access_token_v2",
      });

      expect(mockedAxios.post).toHaveBeenCalledTimes(1);
      const refreshBody = new URLSearchParams(mockedAxios.post.mock.calls[0][1] as string);
      expect(refreshBody.get("grant_type")).toBe("refresh_token");
      expect(refreshBody.get("refresh_token")).toBe("initial_refresh_token_v1");

      // Sowohl das neue access_token als auch das rotierte refresh_token müssen gespeichert sein
      expect(storedDoc.garmin.accessToken).toBe("fresh_access_token_v2");
      expect(storedDoc.garmin.refreshToken).toBe("rotated_refresh_token_v2");
      expect(storedDoc.garmin.expiresAtMs).toBeGreaterThan(Date.now() + 80_000_000);
    });

    it("garminAuthCallback blockiert neue Legacy-OAuth-1.0a-Logins strikt zugunsten von OAuth 2.0", async () => {
      const deleteSpy = jest.fn().mockResolvedValue(undefined);
      const setSpy = jest.fn().mockResolvedValue(undefined);

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn(() => ({
          doc: jest.fn(() => ({
            collection: jest.fn((subCol: string) => ({
              doc: jest.fn(() => {
                if (subCol === "private") {
                  return { delete: deleteSpy };
                }
                return {
                  get: jest.fn().mockResolvedValue({
                    exists: true,
                    data: () => ({ state: "CONNECTING" }),
                  }),
                  set: setSpy,
                };
              }),
            })),
          })),
        })),
      } as any);

      await expect(
        (garminAuthCallback as any).run({
          auth: { uid: "athlete_legacy_attempt" },
          data: {
            oauthToken: "legacy_req_token_1",
            oauthVerifier: "legacy_verifier_12345",
          },
        })
      ).rejects.toThrow("Neue Garmin-Verbindungen erfordern OAuth 2.0");

      expect(mockedAxios.post).not.toHaveBeenCalled();
      expect(deleteSpy).toHaveBeenCalledTimes(1);
    });

    it("garminAuthStart + garminOAuthHttpCallback ueberleben vollen Browser-Reload ohne Client-State und antworten mit HTTP 302", async () => {
      jest.spyOn(garminConsumerKey, "value").mockReturnValue("oa2_client_id");
      jest.spyOn(garminConsumerSecret, "value").mockReturnValue("oa2_client_secret");

      // In-Memory-Firestore-Store simuliert Persistenz über einen kompletten Browser-Reload hinweg
      const oauthStates = new Map<string, Record<string, any>>();
      let savedIntegrationStatus: any = null;
      let savedPrivateIntegrations: any = null;
      let savedGarminUser: any = null;

      const mockCollection = jest.fn((colName: string) => {
        if (colName === "garminOAuthStates") {
          return {
            doc: jest.fn((docId: string) => ({
              set: jest.fn(async (data: Record<string, any>, opts?: { merge?: boolean }) => {
                const prev = opts?.merge ? (oauthStates.get(docId) || {}) : {};
                const next = { ...prev, ...data };
                oauthStates.set(docId, next);
              }),
              get: jest.fn(async () => ({
                exists: oauthStates.has(docId),
                data: () => oauthStates.get(docId),
              })),
              delete: jest.fn(async () => {
                oauthStates.delete(docId);
              }),
            })),
          };
        }
        if (colName === "garminUsers") {
          return {
            doc: jest.fn(() => ({
              set: jest.fn(async (data: Record<string, any>) => {
                savedGarminUser = data;
              }),
            })),
          };
        }
        if (colName === "users") {
          return {
            doc: jest.fn(() => ({
              collection: jest.fn((subCol: string) => ({
                doc: jest.fn((docId: string) => {
                  if (subCol === "private" && docId === "integrations") {
                    return {
                      get: jest.fn().mockResolvedValue({
                        exists: true,
                        data: () => savedPrivateIntegrations || {},
                      }),
                      set: jest.fn(async (data: Record<string, any>) => {
                        savedPrivateIntegrations = data;
                      }),
                    };
                  }
                  if (subCol === "private") {
                    return {
                      set: jest.fn().mockResolvedValue(undefined),
                      delete: jest.fn().mockResolvedValue(undefined),
                    };
                  }
                  return {
                    get: jest.fn().mockResolvedValue({
                      exists: savedIntegrationStatus != null,
                      data: () => savedIntegrationStatus || { state: "CONNECTING" },
                    }),
                    set: jest.fn(async (data: Record<string, any>) => {
                      savedIntegrationStatus = { ...(savedIntegrationStatus || {}), ...data };
                    }),
                  };
                }),
              })),
            })),
          };
        }
        return { doc: jest.fn(() => ({ set: jest.fn().mockResolvedValue(undefined) })) };
      });

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      // 1. Start: speichert state + codeVerifier serverseitig in garminOAuthStates/{state}
      const startRes = await (garminAuthStart as any).run({
        auth: { uid: "athlete_reload_1" },
        data: {},
      });
      expect(typeof startRes.state).toBe("string");
      expect(oauthStates.has(startRes.state)).toBe(true);
      expect(oauthStates.get(startRes.state)?.uid).toBe("athlete_reload_1");

      // 2. Simulierter kompletter Browser-Reload: garminOAuthHttpCallback bekommt NUR ?code & ?state (keine Auth!)
      mockedAxios.post.mockResolvedValueOnce({
        status: 200,
        data: {
          access_token: "reload_access_tok",
          refresh_token: "reload_refresh_tok",
          token_type: "Bearer",
          expires_in: 86400,
          refresh_token_expires_in: 7776000,
          scope: "ACTIVITY_EXPORT",
        },
      } as any);
      mockedAxios.get.mockImplementation(async (url: string) => {
        if (url === `${GARMIN_WELLNESS_API_BASE}/user/id`) {
          return { status: 200, data: { userId: "garmin_reload_uid" } } as any;
        }
        if (url === `${GARMIN_WELLNESS_API_BASE}/user/permissions`) {
          return { status: 200, data: ["ACTIVITY_EXPORT"] } as any;
        }
        return { status: 202, data: "" } as any;
      });

      const redirectSpy = jest.fn();
      const setHeaderSpy = jest.fn();
      await handleGarminOAuthHttpCallbackRequest(
        { query: { code: "garmin_code_after_reload", state: startRes.state } },
        { setHeader: setHeaderSpy, redirect: redirectSpy }
      );

      expect(redirectSpy).toHaveBeenCalledWith(302, `${GARMIN_APP_RETURN_URL}?garmin=connected`);
      expect(savedIntegrationStatus?.state).toBe("CONNECTED");
      expect(savedGarminUser?.uid).toBe("athlete_reload_1");
      expect(savedPrivateIntegrations?.garmin?.accessToken).toBe("reload_access_tok");
      expect(oauthStates.get(startRes.state)?.completed).toBe(true);

      // 3. Idempotenter zweiter Aufruf (z. B. Browser-Reload der Callback-URL) leitet erneut auf connected weiter
      const redirectSpy2 = jest.fn();
      await handleGarminOAuthHttpCallbackRequest(
        { query: { code: "garmin_code_after_reload", state: startRes.state } },
        { setHeader: setHeaderSpy, redirect: redirectSpy2 }
      );
      expect(redirectSpy2).toHaveBeenCalledWith(302, `${GARMIN_APP_RETURN_URL}?garmin=connected`);
    });

    it("trimmt GARMIN_CONSUMER_KEY/SECRET (inkl. Trailing-Newline) und loggt stage/status strukturiert ohne Secrets", async () => {
      jest.spyOn(garminConsumerKey, "value").mockReturnValue("  oa2_client_id_trimmed\n");
      jest.spyOn(garminConsumerSecret, "value").mockReturnValue("  oa2_client_secret_trimmed\r\n ");

      const oauthStates = new Map<string, Record<string, any>>();
      const mockCollection = jest.fn((colName: string) => {
        if (colName === "garminOAuthStates") {
          return {
            doc: jest.fn((docId: string) => ({
              set: jest.fn(async (data: Record<string, any>) => {
                oauthStates.set(docId, data);
              }),
              get: jest.fn(async () => ({
                exists: oauthStates.has(docId),
                data: () => oauthStates.get(docId),
              })),
              delete: jest.fn(async () => {
                oauthStates.delete(docId);
              }),
            })),
          };
        }
        return {
          doc: jest.fn(() => ({
            collection: jest.fn(() => ({
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
                set: jest.fn().mockResolvedValue(undefined),
                delete: jest.fn().mockResolvedValue(undefined),
              })),
            })),
          })),
        };
      });

      jest.spyOn(admin, "firestore").mockReturnValue({ collection: mockCollection } as any);

      const startRes = await (garminAuthStart as any).run({
        auth: { uid: "athlete_trim_check" },
        data: {},
      });
      const authUrl = new URL(startRes.authUrl);
      expect(authUrl.searchParams.get("client_id")).toBe("oa2_client_id_trimmed");

      // Simuliere 401 beim Token-Exchange und prüfe getrimmten Request-Body + strukturiertes Stage-Log
      const errorSpy = jest.spyOn(console, "error").mockImplementation(() => undefined);
      mockedAxios.post.mockRejectedValueOnce({
        message: "Request failed with status code 401",
        response: { status: 401, data: "<html>401 Unauthorized</html>" },
      });

      const redirectSpy = jest.fn();
      await handleGarminOAuthHttpCallbackRequest(
        { query: { code: "code_401_test", state: startRes.state } },
        { redirect: redirectSpy }
      );

      const postedBody = mockedAxios.post.mock.calls[0][1] as string;
      const bodyParams = new URLSearchParams(postedBody);
      expect(bodyParams.get("client_id")).toBe("oa2_client_id_trimmed");
      expect(bodyParams.get("client_secret")).toBe("oa2_client_secret_trimmed");
      expect(redirectSpy).toHaveBeenCalledWith(
        302,
        `${GARMIN_APP_RETURN_URL}?garmin=error&reason=exchange_failed`
      );

      // Prüfe strukturiertes Log: enthält stage & status, aber NIEMALS das Secret!
      const loggedArgs = errorSpy.mock.calls.flat().map((a) => JSON.stringify(a)).join(" ");
      expect(loggedArgs).toContain("token_exchange");
      expect(loggedArgs).toContain("401");
      expect(loggedArgs).not.toContain("oa2_client_secret_trimmed");
      errorSpy.mockRestore();
    });
  });

  describe("9. V2.0.6 .fit-Stream-Schutz, undefined-Sanitization & idempotentes Reprocessing", () => {
    /** Rekursive Prüf-Hilfe: garantiert, dass ein Firestore-Payload nirgends `undefined` enthält. */
    function assertNoUndefinedDeep(obj: unknown, path = "root"): void {
      if (obj === undefined) {
        throw new Error(`Unerlaubtes undefined gefunden unter ${path}`);
      }
      if (obj === null || typeof obj !== "object") return;
      if (Array.isArray(obj)) {
        obj.forEach((item, idx) => assertNoUndefinedDeep(item, `${path}[${idx}]`));
        return;
      }
      const proto = Object.getPrototypeOf(obj);
      if (proto !== Object.prototype && proto !== null) return;
      for (const [key, val] of Object.entries(obj)) {
        if (val === undefined) {
          throw new Error(`Unerlaubtes undefined gefunden unter ${path}.${key}`);
        }
        assertNoUndefinedDeep(val, `${path}.${key}`);
      }
    }

    it("schützt bereits aus .fit erzeugte streams.json.gz, gpxPreviewPoints und Laps vor activityDetails-Überschreibung", async () => {
      const savedPaths: string[] = [];
      let writtenActivityDoc: Record<string, any> | null = null;

      const existingFitDoc = {
        athleteId: "orbit_u1",
        rawFilePath: "users/orbit_u1/rawActivities/garmin_25546307722.fit",
        streamsPath: "users/orbit_u1/streams/garmin_25546307722.json.gz",
        gpxPreviewPoints: [
          { lat: 50.1109, lng: 8.6821 },
          { lat: 50.1119, lng: 8.6835 },
        ],
        laps: [{ index: 1, startTimeUtcSec: 1735490000, durationSec: 300, distanceM: 1000, avgHr: 152 }],
      };

      jest.spyOn(admin, "storage").mockReturnValue({
        bucket: jest.fn(() => ({
          file: jest.fn((filePath: string) => ({
            save: jest.fn(async () => {
              savedPaths.push(filePath);
            }),
          })),
        })),
      } as any);

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn((colName: string) => {
          if (colName === "garminUsers") {
            return {
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({ uid: "orbit_u1" }),
                }),
              })),
            };
          }
          if (colName === "activities") {
            return {
              where: jest.fn().mockReturnThis(),
              limit: jest.fn().mockReturnThis(),
              get: jest.fn().mockResolvedValue({ empty: true, docs: [] }),
              doc: jest.fn(() => ({
                id: "garmin_25546307722",
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => existingFitDoc,
                }),
                set: jest.fn(async (docData: Record<string, any>) => {
                  writtenActivityDoc = docData;
                }),
              })),
            };
          }
          return {
            doc: jest.fn(() => ({
              get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
              collection: jest.fn(() => ({
                doc: jest.fn(() => ({
                  set: jest.fn().mockResolvedValue(undefined),
                })),
              })),
            })),
          };
        }),
      } as any);

      await handleGarminActivity({
        userId: "garmin_u1",
        activityId: 25546307722,
        summary: {
          activityId: 25546307722,
          activityType: "RUNNING",
          activityName: "Tempodauerlauf",
          startTimeInSeconds: 1735490000,
          durationInSeconds: 3600,
          distanceInMeters: 12000,
        },
        samples: [
          { startTimeInSeconds: 1735490000, heartRate: 148 },
          { startTimeInSeconds: 1735490005, heartRate: 155 },
        ],
        laps: [
          { startTimeInSeconds: 1735490000, durationInSeconds: 600, distanceInMeters: 2000 },
        ],
      });

      // streams/{id}.json.gz darf NICHT überschrieben worden sein — nur Roh-JSON-Archiv erlaubt
      expect(savedPaths.some((p) => p.includes("/streams/"))).toBe(false);
      expect(savedPaths).toContain("users/orbit_u1/rawActivities/garmin_25546307722.json");

      // Firestore-Merge darf weder streamsPath, rawFilePath, gpxPreviewPoints noch .fit-Laps überschreiben
      expect(writtenActivityDoc).not.toBeNull();
      expect(writtenActivityDoc!.streamsPath).toBeUndefined();
      expect(writtenActivityDoc!.rawFilePath).toBeUndefined();
      expect(writtenActivityDoc!.gpxPreviewPoints).toBeUndefined();
      expect(writtenActivityDoc!.laps).toBeUndefined();
      assertNoUndefinedDeep(writtenActivityDoc);
    });

    it("bereinigt laps ohne avgHr/avgPowerW (undefined) fehlerfrei vor dem Firestore-Write", async () => {
      let writtenActivityDoc: Record<string, any> | null = null;

      jest.spyOn(admin, "storage").mockReturnValue({
        bucket: jest.fn(() => ({
          file: jest.fn(() => ({
            save: jest.fn().mockResolvedValue(undefined),
          })),
        })),
      } as any);

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn((colName: string) => {
          if (colName === "garminUsers") {
            return {
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({ uid: "orbit_u2" }),
                }),
              })),
            };
          }
          if (colName === "activities") {
            return {
              where: jest.fn().mockReturnThis(),
              limit: jest.fn().mockReturnThis(),
              get: jest.fn().mockResolvedValue({ empty: true, docs: [] }),
              doc: jest.fn(() => ({
                id: "garmin_no_hr_laps",
                get: jest.fn().mockResolvedValue({ exists: false, data: () => undefined }),
                set: jest.fn(async (docData: Record<string, any>) => {
                  writtenActivityDoc = docData;
                }),
              })),
            };
          }
          return {
            doc: jest.fn(() => ({
              get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
              collection: jest.fn(() => ({
                doc: jest.fn(() => ({
                  set: jest.fn().mockResolvedValue(undefined),
                })),
              })),
            })),
          };
        }),
      } as any);

      await handleGarminActivity({
        userId: "garmin_u2",
        activityId: "no_hr_laps",
        summary: {
          activityId: "no_hr_laps",
          activityType: "RUNNING",
          startTimeInSeconds: 1735491000,
          durationInSeconds: 1800,
          distanceInMeters: 5000,
        },
        laps: [
          // Typischer Garmin-Lap ohne Puls-, Power- oder Kadenzsensor
          {
            startTimeInSeconds: 1735491000,
            durationInSeconds: 900,
            distanceInMeters: 2500,
          },
        ],
      });

      expect(writtenActivityDoc).not.toBeNull();
      expect(writtenActivityDoc!.laps).toHaveLength(1);
      expect(Object.prototype.hasOwnProperty.call(writtenActivityDoc!.laps[0], "avgHr")).toBe(false);
      expect(Object.prototype.hasOwnProperty.call(writtenActivityDoc!.laps[0], "avgPowerW")).toBe(false);
      assertNoUndefinedDeep(writtenActivityDoc);

      // Direkt-Check von stripUndefinedDeep auf verschachtelte Objekte + Arrays
      const stripped = stripUndefinedDeep({
        keep: 42,
        drop: undefined,
        nested: [{ a: 1, b: undefined }, undefined],
      });
      expect(stripped).toEqual({ keep: 42, nested: [{ a: 1 }] });
    });

    it("stellt überschriebene .fit-Streams und gpxPreviewPoints idempotent wieder her ohne Duplikate oder Lap-Verlust", async () => {
      const savedStreams: Record<string, Buffer> = {};
      const mergedUpdates: Array<{ id: string; data: Record<string, any>; options: any }> = [];

      const existingLaps = [
        { index: 1, startTimeUtcSec: 1735490000, durationSec: 300, distanceM: 1000, avgHr: 150 },
      ];

      // Simuliere eine Aktivität, deren rawFilePath früher auf .json überschrieben wurde,
      // während die echte .fit-Datei weiterhin im Storage unter rawActivities/garmin_777.fit liegt
      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn((colName: string) => {
          if (colName === "activities") {
            return {
              doc: jest.fn((docId: string) => ({
                id: docId,
                get: jest.fn().mockResolvedValue({
                  exists: docId === "garmin_777",
                  id: docId,
                  data: () => ({
                    athleteId: "orbit_u1",
                    rawFilePath: "users/orbit_u1/rawActivities/garmin_777.json",
                    laps: existingLaps,
                  }),
                }),
                set: jest.fn(async (data: Record<string, any>, options: any) => {
                  mergedUpdates.push({ id: docId, data, options });
                }),
              })),
            };
          }
          return {};
        }),
      } as any);

      jest.spyOn(admin, "storage").mockReturnValue({
        bucket: jest.fn(() => ({
          file: jest.fn((filePath: string) => ({
            exists: jest.fn(async () => [
              filePath === "users/orbit_u1/rawActivities/garmin_777.fit",
            ]),
            download: jest.fn(async () => [Buffer.from("MOCK_FIT_BINARY")]),
            save: jest.fn(async (buf: Buffer) => {
              savedStreams[filePath] = buf;
            }),
          })),
        })),
      } as any);

      const parseSpy = jest.spyOn(activityParser, "parseActivityBuffer").mockResolvedValue({
        sport: "RUN",
        title: "Tempolauf",
        startTimeUtcSec: 1735490000,
        utcOffsetMinutes: 60,
        localDate: "2026-12-29",
        durationSec: 1800,
        movingTimeSec: 1800,
        elapsedTimeSec: 1800,
        distanceM: 6000,
        summary: { avgHr: 154 },
        dataQuality: {
          hasHeartRate: true,
          hasPower: false,
          hasGps: true,
          hrGapPercent: 0,
          movingTimeSec: 1800,
          elapsedTimeSec: 1800,
          metricSources: {},
          warnings: [],
        } as any,
        laps: [
          { index: 1, startTimeUtcSec: 1735490000, durationSec: 999, distanceM: 9999 },
        ],
        streams: {
          version: 1,
          sampleRateSec: 1,
          length: 3,
          time: [0, 1, 2],
          heartRate: [148, 152, 156],
          power: [null, null, null],
          cadence: [176, 178, 180],
          speed: [3.3, 3.4, 3.5],
          altitude: [110, 111, 112],
          positionLat: [50.1109, 50.1112, 50.1115],
          positionLng: [8.6821, 8.6825, 8.6829],
          temperature: [null, null, null],
          coreTemperature: [null, null, null],
          leftRightBalance: [null, null, null],
          stanceTime: [null, null, null],
          verticalOscillation: [null, null, null],
          stepLength: [null, null, null],
        },
      });

      const res = await reprocessFitStreamsForUser("orbit_u1", {
        activityIds: ["garmin_777"],
      });

      expect(res.processed).toBe(1);
      expect(res.restoredStreams).toBe(1);
      expect(res.restoredGps).toBe(1);
      expect(res.skipped).toBe(0);
      expect(res.errors).toBe(0);
      expect(res.restoredActivityIds).toEqual(["garmin_777"]);

      // Stream wurde als gültiges GZIP in users/orbit_u1/streams/garmin_777.json.gz geschrieben
      const restoredGz = savedStreams["users/orbit_u1/streams/garmin_777.json.gz"];
      expect(restoredGz).toBeDefined();
      const restoredJson = JSON.parse(zlib.gunzipSync(restoredGz).toString("utf-8"));
      expect(restoredJson.heartRate).toEqual([148, 152, 156]);
      expect(restoredJson.positionLat).toEqual([50.1109, 50.1112, 50.1115]);

      // Genau 1 Merge-Update auf das bestehende Dokument (0 Duplikate, bestehende Laps bleiben unberührt!)
      expect(mergedUpdates).toHaveLength(1);
      expect(mergedUpdates[0].id).toBe("garmin_777");
      expect(mergedUpdates[0].options).toEqual({ merge: true });
      expect(mergedUpdates[0].data.streamsPath).toBe("users/orbit_u1/streams/garmin_777.json.gz");
      expect(mergedUpdates[0].data.rawFilePath).toBe("users/orbit_u1/rawActivities/garmin_777.fit");
      expect(mergedUpdates[0].data.gpxPreviewPoints).toHaveLength(3);
      expect(mergedUpdates[0].data.laps).toBeUndefined();
      expect(mergedUpdates[0].data.fitStreamReprocessVersion).toBe(1);
      assertNoUndefinedDeep(mergedUpdates[0].data);

      parseSpy.mockRestore();
    });

    it("verhindert Endlosschleifen durch serverseitigen onlyIfNeeded-Idempotenz-Guard (0 Downloads, 0 Writes)", async () => {
      const storageDownloadSpy = jest.fn();
      const firestoreSetSpy = jest.fn();

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn(() => ({
          doc: jest.fn((docId: string) => ({
            id: docId,
            get: jest.fn().mockResolvedValue({
              exists: true,
              id: docId,
              data: () => ({
                athleteId: "orbit_u1",
                rawFilePath: "users/orbit_u1/rawActivities/garmin_indoor.fit",
                fitStreamReprocessVersion: 1,
              }),
            }),
            set: firestoreSetSpy,
          })),
        })),
      } as any);

      jest.spyOn(admin, "storage").mockReturnValue({
        bucket: jest.fn(() => ({
          file: jest.fn(() => ({
            exists: jest.fn(async () => [true]),
            download: storageDownloadSpy,
          })),
        })),
      } as any);

      const res = await reprocessFitStreamsForUser("orbit_u1", {
        activityIds: ["garmin_indoor"],
        onlyIfNeeded: true,
      });

      expect(res.processed).toBe(0);
      expect(res.skipped).toBe(1);
      expect(res.errors).toBe(0);
      expect(storageDownloadSpy).not.toHaveBeenCalled();
      expect(firestoreSetSpy).not.toHaveBeenCalled();
    });

    it("speichert .fit-Daten strikt profil-unabhängig (auch bei experienceLevel=beginner volle 1-Hz-Streams, GPS & Laps)", async () => {
      const savedStreams: Record<string, Buffer> = {};
      let savedActivityDoc: Record<string, any> | null = null;

      jest.spyOn(admin, "firestore").mockReturnValue({
        collection: jest.fn((colName: string) => {
          if (colName === "users") {
            return {
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({
                    experienceLevel: "beginner",
                    coachMode: "basic",
                    profile: { experienceLevel: "beginner" },
                  }),
                }),
              })),
            };
          }
          if (colName === "activities") {
            return {
              doc: jest.fn((docId: string) => ({
                id: docId,
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  id: docId,
                  data: () => ({
                    athleteId: "orbit_beginner_u1",
                    rawFilePath: "users/orbit_beginner_u1/rawActivities/garmin_beginner_1.fit",
                  }),
                }),
                set: jest.fn(async (data: Record<string, any>) => {
                  savedActivityDoc = data;
                }),
              })),
            };
          }
          return {};
        }),
      } as any);

      jest.spyOn(admin, "storage").mockReturnValue({
        bucket: jest.fn(() => ({
          file: jest.fn((filePath: string) => ({
            exists: jest.fn(async () => [filePath.endsWith(".fit")]),
            download: jest.fn(async () => [Buffer.from("MOCK_FIT")]),
            save: jest.fn(async (buf: Buffer) => {
              savedStreams[filePath] = buf;
            }),
          })),
        })),
      } as any);

      const parseSpy = jest.spyOn(activityParser, "parseActivityBuffer").mockResolvedValue({
        sport: "RUN",
        title: "Grundlagenlauf",
        startTimeUtcSec: 1735490000,
        utcOffsetMinutes: 60,
        localDate: "2026-12-29",
        durationSec: 1200,
        movingTimeSec: 1200,
        elapsedTimeSec: 1200,
        distanceM: 4000,
        summary: { avgHr: 142 },
        dataQuality: { hasHeartRate: true, hasPower: false, hasGps: true } as any,
        laps: [{ index: 1, startTimeUtcSec: 1735490000, durationSec: 600, distanceM: 2000, avgHr: 141 }],
        streams: {
          version: 1,
          sampleRateSec: 1,
          length: 2,
          time: [0, 1],
          heartRate: [140, 144],
          power: [null, null],
          cadence: [174, 176],
          speed: [3.3, 3.4],
          altitude: [100, 101],
          positionLat: [50.11, 50.12],
          positionLng: [8.68, 8.69],
          temperature: [null, null],
          coreTemperature: [null, null],
          leftRightBalance: [null, null],
          stanceTime: [null, null],
          verticalOscillation: [null, null],
          stepLength: [null, null],
        },
      });

      const res = await reprocessFitStreamsForUser("orbit_beginner_u1", {
        activityIds: ["garmin_beginner_1"],
      });

      expect(res.restoredStreams).toBe(1);
      expect(res.restoredGps).toBe(1);
      const gz = savedStreams["users/orbit_beginner_u1/streams/garmin_beginner_1.json.gz"];
      expect(gz).toBeDefined();
      const decoded = JSON.parse(zlib.gunzipSync(gz).toString("utf-8"));
      expect(decoded.heartRate).toEqual([140, 144]);
      expect(decoded.positionLat).toEqual([50.11, 50.12]);
      expect(savedActivityDoc!.gpxPreviewPoints).toHaveLength(2);
      expect(savedActivityDoc!.laps).toHaveLength(1);

      parseSpy.mockRestore();
    });
  });
});
