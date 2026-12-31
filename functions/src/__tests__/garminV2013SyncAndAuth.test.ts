/**
 * @file garminV2013SyncAndAuth.test.ts
 * @description Unit-Tests für v2.0.13:
 * 1. `verifyGarminWebhookAuth` (.trim(), secret-freies Reject-Logging, missing vs. invalid).
 * 2. `syncGarminActivitiesNow` (sauberes InvalidPullTokenException-/HISTORICAL_DATA_EXPORT-/409-/429-Handling).
 * 3. `executeGarminBackfill` (Early-Stop bei HISTORICAL_DATA_EXPORT und HTTP 429).
 */

import * as admin from "firebase-admin";
import axios from "axios";
import {
  verifyGarminWebhookAuth,
  handleGarminWebhookRequest,
  resetWebhookRateLimitForTesting,
} from "../import/garmin/webhook";
import { executeGarminBackfill } from "../import/garmin/backfill";

jest.mock("axios");
const mockedAxios = axios as jest.Mocked<typeof axios>;

describe("v2.0.13 Garmin Webhook Auth, Sync & Backfill", () => {
  beforeEach(() => {
    jest.clearAllMocks();
    resetWebhookRateLimitForTesting();
  });

  test("verifyGarminWebhookAuth trimmt Whitespace auf beiden Seiten und meldet missing vs. invalid sauber", () => {
    const okWithWhitespace = verifyGarminWebhookAuth(
      { query: { secret: "  super_secret_hex_123 \n" } },
      "super_secret_hex_123\n"
    );
    expect(okWithWhitespace.ok).toBe(true);

    const missing = verifyGarminWebhookAuth({ query: {} }, "super_secret_hex_123");
    expect(missing).toEqual({
      ok: false,
      status: 401,
      reason: "missing_webhook_secret",
    });

    const invalid = verifyGarminWebhookAuth(
      { query: { secret: "wrong_val " } },
      "super_secret_hex_123\n"
    );
    expect(invalid).toEqual({
      ok: false,
      status: 403,
      reason: "invalid_webhook_secret",
    });
  });

  test("handleGarminWebhookRequest loggt bei Check-3-Reject strukturiert und 100% secret-frei", async () => {
    const warnSpy = jest.spyOn(console, "warn").mockImplementation(() => {});
    const send = jest.fn();
    const status = jest.fn().mockReturnValue({ send });

    await handleGarminWebhookRequest(
      {
        method: "POST",
        headers: {},
        query: { secret: "WRONG_SECRET_DO_NOT_LOG" },
        body: { activities: [] },
        ip: "10.0.0.1",
      },
      { status },
      { webhookSecret: "REAL_SECRET_DO_NOT_LOG" }
    );

    expect(status).toHaveBeenCalledWith(403);
    expect(warnSpy).toHaveBeenCalledTimes(1);
    const logged = String(warnSpy.mock.calls[0][0]);
    expect(logged).not.toContain("WRONG_SECRET_DO_NOT_LOG");
    expect(logged).not.toContain("REAL_SECRET_DO_NOT_LOG");
    const parsed = JSON.parse(logged);
    expect(parsed).toEqual({
      stage: "webhook_auth",
      status: 403,
      reason: "invalid_webhook_secret",
      hasQuerySecret: true,
      hasQueryToken: false,
      hasHeaderSecret: false,
      hasPathSecret: false,
      hasOriginalUrlSecret: false,
      expectedHadWhitespace: false,
      providedHadWhitespace: false,
    });
    warnSpy.mockRestore();
  });

  test("v2.0.14: Pfad-Segment-Secret (/abc, /abc/), originalUrl-Fallback & Ablehnung mehrteiliger Pfade", async () => {
    // 1. Gültiges Pfad-Secret ohne und mit trailing Slash
    expect(
      verifyGarminWebhookAuth({ path: "/abc_hex_99" }, "abc_hex_99")
    ).toEqual({ ok: true });
    expect(
      verifyGarminWebhookAuth({ path: "/abc_hex_99/" }, "abc_hex_99\n")
    ).toEqual({ ok: true });

    // 2. Falsches Pfad-Secret -> 403 invalid_webhook_secret
    expect(
      verifyGarminWebhookAuth({ path: "/wrong_hex" }, "abc_hex_99")
    ).toEqual({ ok: false, status: 403, reason: "invalid_webhook_secret" });

    // 3. Fehlendes Secret (leerer Pfad `/`) -> 401 missing_webhook_secret
    expect(verifyGarminWebhookAuth({ path: "/" }, "abc_hex_99")).toEqual({
      ok: false,
      status: 401,
      reason: "missing_webhook_secret",
    });

    // 4. Mehrteiliger Pfad (`/abc_hex_99/extra`) oder URL-codierter Slash -> strikt abgewiesen
    expect(
      verifyGarminWebhookAuth({ path: "/abc_hex_99/extra" }, "abc_hex_99")
    ).toEqual({ ok: false, status: 401, reason: "missing_webhook_secret" });
    expect(
      verifyGarminWebhookAuth({ path: "/abc_hex_99%2fextra" }, "abc_hex_99")
    ).toEqual({ ok: false, status: 401, reason: "missing_webhook_secret" });

    // 5. originalUrl-Query-Fallback funktioniert bei leerem req.query
    expect(
      verifyGarminWebhookAuth(
        { query: {}, path: "/", originalUrl: "/?secret=abc_hex_99" },
        "abc_hex_99"
      )
    ).toEqual({ ok: true });

    // 6. Reject-Log bei falschem Pfad-Secret enthält hasPathSecret: true, aber niemals Secret/Pfad/originalUrl
    const warnSpy = jest.spyOn(console, "warn").mockImplementation(() => {});
    const send = jest.fn();
    const status = jest.fn().mockReturnValue({ send });

    await handleGarminWebhookRequest(
      {
        method: "POST",
        headers: {},
        query: {},
        path: "/WRONG_PATH_SECRET_DO_NOT_LOG",
        originalUrl: "/WRONG_PATH_SECRET_DO_NOT_LOG?foo=bar",
        body: { activities: [] },
        ip: "10.0.0.2",
      },
      { status },
      { webhookSecret: "REAL_PATH_SECRET_DO_NOT_LOG" }
    );

    expect(status).toHaveBeenCalledWith(403);
    expect(warnSpy).toHaveBeenCalledTimes(1);
    const logged = String(warnSpy.mock.calls[0][0]);
    expect(logged).not.toContain("WRONG_PATH_SECRET_DO_NOT_LOG");
    expect(logged).not.toContain("REAL_PATH_SECRET_DO_NOT_LOG");
    expect(logged).not.toContain("foo=bar");
    expect(JSON.parse(logged)).toEqual({
      stage: "webhook_auth",
      status: 403,
      reason: "invalid_webhook_secret",
      hasQuerySecret: false,
      hasQueryToken: false,
      hasHeaderSecret: false,
      hasPathSecret: true,
      hasOriginalUrlSecret: false,
      expectedHadWhitespace: false,
      providedHadWhitespace: false,
    });
    warnSpy.mockRestore();
  });

  test("executeGarminBackfill stoppt sofort bei HISTORICAL_DATA_EXPORT ohne weitere Chunk-Requests", async () => {
    const savedStatuses: Array<Record<string, unknown>> = [];
    const fakeDb = {
      collection: () => ({
        doc: () => ({
          collection: (sub: string) => ({
            doc: () => ({
              get: async () => ({
                exists: true,
                data: () =>
                  sub === "private"
                    ? {
                        garmin: {
                          authVersion: "OAUTH2",
                          accessToken: "valid_access_token",
                          expiresAt: Date.now() + 3600_000,
                          garminUserId: "g_user_1",
                        },
                      }
                    : {},
              }),
              set: async (data: Record<string, unknown>) => {
                savedStatuses.push(data);
              },
            }),
          }),
        }),
      }),
    };

    const firestoreSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(firestoreSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" },
    });

    mockedAxios.get.mockRejectedValue({
      response: {
        status: 403,
        data: { errorMessage: "Access denied for g_user_1 required HISTORICAL_DATA_EXPORT" },
      },
    });

    const warnSpy = jest.spyOn(console, "warn").mockImplementation(() => {});
    await executeGarminBackfill("uid_1", 90, { key: "k", secret: "s" }, { delayMs: 0 });
    warnSpy.mockRestore();

    // Muss nach dem allerersten Request sofort abbrechen (nicht 24 Requests abfeuern!)
    expect(mockedAxios.get).toHaveBeenCalledTimes(1);
    expect(savedStatuses.length).toBeGreaterThan(0);
    const notes = String((savedStatuses[0].backfill as Record<string, unknown>).notes ?? "");
    expect(notes).toContain("automatisch nach dem Speichern");
    expect(notes).not.toContain("HISTORICAL_DATA_EXPORT");
  });

  test("executeGarminBackfill stoppt sofort bei HTTP 429 ohne Folge-Requests", async () => {
    const fakeDb = {
      collection: () => ({
        doc: () => ({
          collection: () => ({
            doc: () => ({
              get: async () => ({
                exists: true,
                data: () => ({
                  garmin: {
                    authVersion: "OAUTH2",
                    accessToken: "valid_access_token",
                    expiresAt: Date.now() + 3600_000,
                    garminUserId: "g_user_1",
                  },
                }),
              }),
              set: async () => {},
            }),
          }),
        }),
      }),
    };
    const firestoreSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(firestoreSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" },
    });

    mockedAxios.get.mockRejectedValue({
      response: { status: 429, data: "Rate limit exceeded" },
    });

    const warnSpy = jest.spyOn(console, "warn").mockImplementation(() => {});
    await executeGarminBackfill("uid_1", 90, { key: "k", secret: "s" }, { delayMs: 0 });
    warnSpy.mockRestore();

    expect(mockedAxios.get).toHaveBeenCalledTimes(1);
  });

  test("syncGarminActivitiesNow bricht bei 400 InvalidPullTokenException sofort ab (kein 7-fach-Fehlersturm)", async () => {
    const { syncGarminActivitiesNow } = await import("../import/garmin/sync");
    const fakeDb = {
      collection: (col: string) => {
        if (col === "activities") {
          return {
            where: () => ({
              where: () => ({
                get: async () => ({ empty: true, docs: [] }),
              }),
            }),
          };
        }
        return {
          doc: () => ({
            collection: (sub: string) => ({
              doc: () => ({
                get: async () => ({
                  exists: true,
                  data: () =>
                    sub === "private"
                      ? {
                          garmin: {
                            authVersion: "OAUTH2",
                            accessToken: "valid_access_token",
                            expiresAt: Date.now() + 3600_000,
                            garminUserId: "g_user_1",
                          },
                        }
                      : {},
                }),
                set: async () => {},
              }),
            }),
          }),
        };
      },
    };
    const firestoreSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(firestoreSpy, {
      FieldValue: {
        serverTimestamp: () => "SERVER_TIMESTAMP",
        increment: (n: number) => n,
      },
    });

    // 1. Aufruf: direkter REST-Pull -> 400 InvalidPullTokenException
    // 2. Aufruf: kurzer 2-Tage-Backfill -> 403 HISTORICAL_DATA_EXPORT
    mockedAxios.get
      .mockRejectedValueOnce({
        response: { status: 400, data: "InvalidPullTokenException failure" },
      })
      .mockRejectedValueOnce({
        response: {
          status: 403,
          data: { errorMessage: "Access denied required HISTORICAL_DATA_EXPORT" },
        },
      });

    const prevKey = process.env.GARMIN_CONSUMER_KEY;
    const prevSec = process.env.GARMIN_CONSUMER_SECRET;
    process.env.GARMIN_CONSUMER_KEY = "test_key";
    process.env.GARMIN_CONSUMER_SECRET = "test_secret";

    const warnSpy = jest.spyOn(console, "warn").mockImplementation(() => {});
    const handler = (syncGarminActivitiesNow as unknown as {
      run: (req: unknown) => Promise<Record<string, unknown>>;
    }).run;

    try {
      const res = await handler({ auth: { uid: "uid_1" }, data: { days: 7 } });
      // Maximal 2 Requests (1 Pull + 1 kurzer Backfill), niemals 7 Tages-Requests
      expect(mockedAxios.get).toHaveBeenCalledTimes(2);
      expect(res.success).toBe(true);
      expect(res.error).toBeNull();
      expect(String(res.message)).toContain("automatisch nach dem Speichern");
      expect(String(res.message)).not.toContain("InvalidPullTokenException");
      expect(String(res.message)).not.toContain("HISTORICAL_DATA_EXPORT");
    } finally {
      warnSpy.mockRestore();
      if (prevKey !== undefined) process.env.GARMIN_CONSUMER_KEY = prevKey;
      else delete process.env.GARMIN_CONSUMER_KEY;
      if (prevSec !== undefined) process.env.GARMIN_CONSUMER_SECRET = prevSec;
      else delete process.env.GARMIN_CONSUMER_SECRET;
    }
  });
});
