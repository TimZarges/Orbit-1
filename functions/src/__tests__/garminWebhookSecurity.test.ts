/**
 * Datei-Header: `functions/src/__tests__/garminWebhookSecurity.test.ts`
 * Zweck: Negativ- und Sicherheitstests für Block 1.1 (Garmin-Webhook-SSRF,
 * OAuth2-Token-Diebstahl-Schutz, Redirect-Sperre, Auth/HMAC, Payload-Limit & Rate-Limit).
 * Architektur-Einordnung: Backend-Sicherheits-Testsuite (`functions/src/__tests__/`).
 */

import * as crypto from "crypto";
import * as admin from "firebase-admin";
import axios from "axios";
import {
  findDisallowedCallbackUrlInPayload,
  handleGarminActivityFile,
  handleGarminWebhookRequest,
  processGarminWebhookPayload,
  resetWebhookRateLimitForTesting,
  resolveGarminWebhookItems,
  sanitizeGarminCallbackUrlForLog,
  validateGarminCallbackUrl,
  verifyGarminWebhookAuth,
} from "../import/garmin/webhook";

jest.mock("axios");
const mockedAxios = axios as jest.Mocked<typeof axios>;

/**
 * Erzeugt ein minimales Express-ähnliches Mock-Response-Objekt für HTTP-Tests.
 *
 * @returns Mock-Response mit erfasstem `statusCode` und `body`
 */
function createMockRes() {
  const res: {
    statusCode: number;
    body: unknown;
    status: jest.Mock;
    send: jest.Mock;
  } = {
    statusCode: 0,
    body: null,
    status: jest.fn(),
    send: jest.fn(),
  };
  res.status.mockImplementation((code: number) => {
    res.statusCode = code;
    return res;
  });
  res.send.mockImplementation((payload: unknown) => {
    res.body = payload;
    return res;
  });
  return res;
}

describe("Block 1.1 — Garmin Webhook SSRF-, Redirect- & Auth-Härtung", () => {
  beforeEach(() => {
    jest.clearAllMocks();
    resetWebhookRateLimitForTesting();
  });

  test("validateGarminCallbackUrl akzeptiert ausschließlich offizielle Garmin-HTTPS-URLs", () => {
    expect(
      validateGarminCallbackUrl("https://apis.garmin.com/wellness-api/rest/activities?uploadStartTimeInSeconds=1")
    ).toEqual({ valid: true });
    expect(
      validateGarminCallbackUrl("https://healthapi.garmin.com/wellness-api/rest/dailies?id=123")
    ).toEqual({ valid: true });
  });

  test("validateGarminCallbackUrl blockiert Fremddomains, HTTP, Metadata-IPs, Ports, Credentials & Traversal", () => {
    const attacks = [
      "https://evil.example/steal",
      "https://apis.garmin.com.evil.example/steal",
      "http://apis.garmin.com/wellness-api/rest/activities",
      "http://169.254.169.254/latest/meta-data/",
      "https://169.254.169.254/computeMetadata/v1/",
      "https://127.0.0.1/admin",
      "https://localhost/internal",
      "https://user:pass@apis.garmin.com/wellness-api/rest/activities",
      "https://apis.garmin.com:8443/wellness-api/rest/activities",
      "https://apis.garmin.com/wellness-api/../../etc/passwd",
      "file:///etc/passwd",
      "",
    ];

    for (const url of attacks) {
      expect(validateGarminCallbackUrl(url).valid).toBe(false);
    }
  });

  test("handleGarminWebhookRequest lehnt gefälschte callbackURLs (evil.example & 169.254.169.254) mit 403 ab ohne axios.get aufzurufen", async () => {
    const res1 = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.10",
        headers: { "x-garmin-webhook-secret": "test-webhook-secret" },
        body: {
          activities: [
            { userId: "victim-garmin-id", callbackURL: "https://evil.example/steal" },
          ],
        },
      },
      res1,
      { webhookSecret: "test-webhook-secret" }
    );
    expect(res1.statusCode).toBe(403);
    expect(mockedAxios.get).not.toHaveBeenCalled();

    const res2 = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.11",
        headers: { "x-garmin-webhook-secret": "test-webhook-secret" },
        body: {
          activityFiles: [
            { userId: "victim-garmin-id", callbackURL: "http://169.254.169.254/latest/meta-data/" },
          ],
        },
      },
      res2,
      { webhookSecret: "test-webhook-secret" }
    );
    expect(res2.statusCode).toBe(403);
    expect(mockedAxios.get).not.toHaveBeenCalled();
  });

  test("handleGarminWebhookRequest verweigert Fail-Closed (500), wenn GARMIN_WEBHOOK_SECRET fehlt und keine HMAC-Signatur vorliegt", async () => {
    const prevSecret = process.env.GARMIN_WEBHOOK_SECRET;
    delete process.env.GARMIN_WEBHOOK_SECRET;
    try {
      const resNoSecret = createMockRes();
      await handleGarminWebhookRequest(
        {
          method: "POST",
          ip: "198.51.100.19",
          headers: {},
          body: { activities: [] },
        },
        resNoSecret
      );
      expect(resNoSecret.statusCode).toBe(500);
      expect(mockedAxios.get).not.toHaveBeenCalled();
    } finally {
      if (prevSecret !== undefined) process.env.GARMIN_WEBHOOK_SECRET = prevSecret;
    }
  });

  test("resolveGarminWebhookItems sendet bei bösartiger callbackURL niemals einen OAuth-Token nach außen", async () => {
    const items = await resolveGarminWebhookItems(
      [
        { userId: "victim-id", callbackURL: "https://evil.example/steal-bearer" },
        { userId: "victim-id", callbackURL: "http://169.254.169.254/computeMetadata/v1/" },
      ],
      { key: "test-key", secret: "test-secret" }
    );
    expect(items).toEqual([]);
    expect(mockedAxios.get).not.toHaveBeenCalled();
  });

  test("findDisallowedCallbackUrlInPayload erkennt versteckte SSRF-URLs in allen Payload-Arrays", () => {
    const hit = findDisallowedCallbackUrlInPayload({
      dailies: [{ userId: "u1", callbackURL: "https://apis.garmin.com/wellness-api/rest/dailies" }],
      sleeps: [{ userId: "u1", callbackURL: "https://attacker.tld/leak" }],
    });
    expect(hit).not.toBeNull();
    expect(hit?.reason).toBe("disallowed_host");
  });

  test("verifyGarminWebhookAuth & handleGarminWebhookRequest prüfen Shared-Secret und HMAC-SHA256", async () => {
    // Fehlender Secret-Header bei konfiguriertem Webhook-Secret -> 401
    const resMissing = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.20",
        headers: {},
        body: { activities: [] },
      },
      resMissing,
      { webhookSecret: "super-secret-webhook-token" }
    );
    expect(resMissing.statusCode).toBe(401);

    // Falscher Secret-Header -> 403
    const resWrong = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.21",
        headers: { "x-garmin-webhook-secret": "wrong-token" },
        body: { activities: [] },
      },
      resWrong,
      { webhookSecret: "super-secret-webhook-token" }
    );
    expect(resWrong.statusCode).toBe(403);

    // Ungültige HMAC-Signatur -> 403
    const badHmac = verifyGarminWebhookAuth(
      {
        headers: { "x-garmin-signature": "sha256=deadbeef" },
        rawBody: Buffer.from("{\"activities\":[]}"),
      },
      undefined,
      "consumer-secret-123"
    );
    expect(badHmac.ok).toBe(false);
    expect(badHmac.status).toBe(403);

    // Gültige HMAC-Signatur -> ok
    const raw = Buffer.from("{\"activities\":[]}");
    const validSig = crypto
      .createHmac("sha256", "consumer-secret-123")
      .update(raw)
      .digest("hex");
    const goodHmac = verifyGarminWebhookAuth(
      {
        headers: { "x-garmin-signature": `sha256=${validSig}` },
        rawBody: raw,
      },
      undefined,
      "consumer-secret-123"
    );
    expect(goodHmac.ok).toBe(true);
  });

  test("handleGarminWebhookRequest blockiert übergroße Payloads (413) und Rate-Limit-Überschreitungen (429)", async () => {
    const resBig = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.30",
        headers: {
          "content-length": "2000000",
          "x-garmin-webhook-secret": "test-webhook-secret",
        },
        body: { activities: [] },
      },
      resBig,
      { maxPayloadBytes: 1024, webhookSecret: "test-webhook-secret" }
    );
    expect(resBig.statusCode).toBe(413);

    // Rate-Limit testen (Limit = 2, 3. Anfrage muss 429 liefern)
    for (let i = 0; i < 2; i++) {
      const r = createMockRes();
      await handleGarminWebhookRequest(
        {
          method: "POST",
          ip: "198.51.100.31",
          headers: { "x-garmin-webhook-secret": "test-webhook-secret" },
          body: { activities: [{ userId: "u1", callbackURL: "https://evil.example/x" }] },
        },
        r,
        { maxRateLimit: 2, webhookSecret: "test-webhook-secret" }
      );
      expect(r.statusCode).toBe(403);
    }
    const resLimited = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.31",
        headers: { "x-garmin-webhook-secret": "test-webhook-secret" },
        body: { activities: [] },
      },
      resLimited,
      { maxRateLimit: 2, webhookSecret: "test-webhook-secret" }
    );
    expect(resLimited.statusCode).toBe(429);
  });

  test("verifyGarminWebhookAuth akzeptiert ?secret=... im Timing-Safe-Vergleich und bleibt Fail-Closed", () => {
    // Gültiger Query-Parameter `?secret=...` (Standard für Garmin PING-URLs ohne Custom-Header)
    expect(
      verifyGarminWebhookAuth(
        { headers: {}, query: { secret: "garmin-ping-secret-42" } },
        "garmin-ping-secret-42"
      )
    ).toEqual({ ok: true });

    // Falscher Query-Parameter `?secret=...` -> 403
    expect(
      verifyGarminWebhookAuth(
        { headers: {}, query: { secret: "wrong-secret" } },
        "garmin-ping-secret-42"
      )
    ).toEqual({ ok: false, status: 403, reason: "invalid_webhook_secret" });

    // Fehlender Parameter bei gesetztem Server-Secret -> 401
    expect(
      verifyGarminWebhookAuth(
        { headers: {}, query: {} },
        "garmin-ping-secret-42"
      )
    ).toEqual({ ok: false, status: 401, reason: "missing_webhook_secret" });

    // Kein Server-Secret konfiguriert -> 500 Fail-Closed
    expect(
      verifyGarminWebhookAuth(
        { headers: {}, query: { secret: "anything" } },
        ""
      )
    ).toEqual({ ok: false, status: 500, reason: "webhook_secret_not_configured" });
  });

  test("sanitizeGarminCallbackUrlForLog entfernt Query-Parameter inkl. token=... vollständig", () => {
    const raw =
      "https://apis.garmin.com/wellness-api/rest/activityFile?id=123&token=abc_xyz#frag";
    expect(sanitizeGarminCallbackUrlForLog(raw)).toBe(
      "https://apis.garmin.com/wellness-api/rest/activityFile"
    );
    expect(sanitizeGarminCallbackUrlForLog(raw)).not.toContain("abc_xyz");
    expect(sanitizeGarminCallbackUrlForLog(raw)).not.toContain("token=");
    expect(sanitizeGarminCallbackUrlForLog("not-a-url")).toBe("[invalid-url]");
  });

  test("OAuth-2.0-PING-Payload ohne userAccessToken erhält callbackURL inkl. token=... 1:1 und loggt kein token bei Fehlern", async () => {
    const callbackUrlWithToken =
      "https://apis.garmin.com/wellness-api/rest/activityFile?id=123&token=abc_xyz";

    expect(validateGarminCallbackUrl(callbackUrlWithToken)).toEqual({ valid: true });

    jest.spyOn(admin, "firestore").mockReturnValue({
      collection: jest.fn((colName: string) => {
        if (colName === "garminUsers") {
          return {
            doc: jest.fn(() => ({
              get: jest.fn().mockResolvedValue({
                exists: true,
                data: () => ({ uid: "orbit_oa2_user" }),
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
                      version: "OAUTH2",
                      accessToken: "bearer_tok_live_1",
                      refreshToken: "refresh_tok_live_1",
                      expiresAtMs: Date.now() + 3600_000,
                      garminUserId: "garmin_oa2_user_123",
                    },
                  }),
                }),
              })),
            })),
          })),
        };
      }),
    } as any);

    // 1. Erfolgreicher PING-Abruf ohne `userAccessToken` — URL inkl. `&token=abc_xyz` unverändert
    mockedAxios.get.mockResolvedValueOnce({
      status: 200,
      data: [{ summaryId: "sum_oa2_1", durationInSeconds: 1800, activityType: "RUNNING" }],
    } as any);

    const resolved = await resolveGarminWebhookItems(
      [{ userId: "garmin_oa2_user_123", callbackURL: callbackUrlWithToken }],
      { key: "client_id", secret: "client_secret" }
    );

    expect(resolved).toHaveLength(1);
    expect(resolved[0].userId).toBe("garmin_oa2_user_123");
    expect(mockedAxios.get).toHaveBeenCalledWith(
      callbackUrlWithToken,
      expect.objectContaining({
        headers: { Authorization: "Bearer bearer_tok_live_1" },
        maxRedirects: 0,
      })
    );

    // 2. Fehlerfall: `console.error` darf den `token=abc_xyz`-Query-Parameter niemals loggen
    const errorSpy = jest.spyOn(console, "error").mockImplementation(() => undefined);
    mockedAxios.get.mockRejectedValueOnce(new Error("Request failed with status 404"));

    await resolveGarminWebhookItems(
      [{ userId: "garmin_oa2_user_123", callbackURL: callbackUrlWithToken }],
      { key: "client_id", secret: "client_secret" }
    );

    expect(errorSpy).toHaveBeenCalledTimes(1);
    const loggedMsg = String(errorSpy.mock.calls[0][0]);
    expect(loggedMsg).toContain("https://apis.garmin.com/wellness-api/rest/activityFile");
    expect(loggedMsg).not.toContain("abc_xyz");
    expect(loggedMsg).not.toContain("token=");
    errorSpy.mockRestore();
  });

  test("handleGarminActivityFile & processGarminWebhookPayload funktionieren ohne userAccessToken nur mit userId", async () => {
    const callbackUrlWithToken =
      "https://apis.garmin.com/wellness-api/rest/activityFile?id=123&token=abc_xyz";

    const setSpy = jest.fn().mockResolvedValue(undefined);
    const deleteSpy = jest.fn().mockResolvedValue(undefined);

    jest.spyOn(admin, "storage").mockReturnValue({
      bucket: jest.fn(() => ({
        file: jest.fn(() => ({
          exists: jest.fn().mockResolvedValue([false]),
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
                data: () => ({ uid: "orbit_oa2_user" }),
              }),
              delete: deleteSpy,
            })),
          };
        }
        if (colName === "activities") {
          return {
            where: jest.fn().mockReturnThis(),
            limit: jest.fn().mockReturnThis(),
            get: jest.fn().mockResolvedValue({ empty: true, docs: [] }),
            doc: jest.fn(() => ({
              id: "garmin_123",
              get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
              set: setSpy,
            })),
          };
        }
        return {
          doc: jest.fn(() => ({
            get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
            collection: jest.fn(() => ({
              doc: jest.fn(() => ({
                get: jest.fn().mockResolvedValue({
                  exists: true,
                  data: () => ({
                    garmin: {
                      version: "OAUTH2",
                      accessToken: "bearer_tok_live_2",
                      refreshToken: "refresh_tok_live_2",
                      expiresAtMs: Date.now() + 3600_000,
                      garminUserId: "garmin_oa2_user_456",
                    },
                  }),
                }),
                set: setSpy,
                delete: deleteSpy,
              })),
            })),
          })),
        };
      }),
    } as any);

    // 1. activityFiles PING ohne userAccessToken -> ruft exakt callbackUrlWithToken per Bearer auf
    mockedAxios.get.mockRejectedValueOnce(new Error("Simulated 404 for fallback test"));
    await handleGarminActivityFile(
      {
        userId: "garmin_oa2_user_456",
        activityId: "123",
        callbackURL: callbackUrlWithToken,
      },
      { key: "client_id", secret: "client_secret" }
    );
    expect(mockedAxios.get).toHaveBeenCalledWith(
      callbackUrlWithToken,
      expect.objectContaining({
        headers: { Authorization: "Bearer bearer_tok_live_2" },
        responseType: "arraybuffer",
        maxRedirects: 0,
      })
    );

    // 2. Alle Webhook-Event-Typen komplett ohne userAccessToken (nur userId)
    const result = await processGarminWebhookPayload(
      {
        userPermissionsChange: [
          { userId: "garmin_oa2_user_456", permissions: ["ACTIVITY_EXPORT", "HEALTH_EXPORT"] },
        ],
        activities: [
          {
            userId: "garmin_oa2_user_456",
            summaryId: "act_oa2_1",
            activityType: "RUNNING",
            startTimeInSeconds: 1735000000,
            durationInSeconds: 1800,
            distanceInMeters: 5000,
          },
        ],
        dailies: [
          {
            userId: "garmin_oa2_user_456",
            calendarDate: "2026-12-28",
            restingHeartRateInBeatsPerMinute: 48,
            steps: 9500,
          },
        ],
        sleeps: [
          {
            userId: "garmin_oa2_user_456",
            calendarDate: "2026-12-28",
            durationInSeconds: 28800,
          },
        ],
        deregistrations: [{ userId: "garmin_oa2_user_456" }],
      },
      { key: "client_id", secret: "client_secret" }
    );

    expect(result.activitiesProcessed).toBe(1);
    expect(result.healthProcessed).toBe(2);
    expect(deleteSpy).toHaveBeenCalled();
  });

  test("moveIQActivities liefern HTTP 200 OK, legen 0 Aktivitäten an und stören echte Aktivitäten nicht", async () => {
    const infoSpy = jest.spyOn(console, "info").mockImplementation(() => undefined);
    const webhookAddSpy = jest.fn().mockResolvedValue({ id: "evt_1" });
    const activitySetSpy = jest.fn().mockResolvedValue(undefined);

    jest.spyOn(admin, "storage").mockReturnValue({
      bucket: jest.fn(() => ({
        file: jest.fn(() => ({
          exists: jest.fn().mockResolvedValue([false]),
          save: jest.fn().mockResolvedValue(undefined),
        })),
      })),
    } as any);

    jest.spyOn(admin, "firestore").mockReturnValue({
      collection: jest.fn((colName: string) => {
        if (colName === "webhookEvents") {
          return { add: webhookAddSpy };
        }
        if (colName === "garminUsers") {
          return {
            doc: jest.fn(() => ({
              get: jest.fn().mockResolvedValue({
                exists: true,
                data: () => ({ uid: "orbit_u_moveiq" }),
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
              id: "garmin_real_1",
              get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
              set: activitySetSpy,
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

    // 1. Reiner Move-IQ-Webhook -> 200 OK, 0 Firestore-Writes in webhookEvents/activities
    const resOnlyMoveIq = createMockRes();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.55",
        query: { secret: "moveiq-secret" },
        body: {
          moveIQActivities: [
            {
              userId: "garmin_u_moveiq",
              summaryId: "moveiq_passive_1",
              activityType: "WALKING",
              durationInSeconds: 900,
            },
          ],
        },
      },
      resOnlyMoveIq,
      { webhookSecret: "moveiq-secret" }
    );
    expect(resOnlyMoveIq.statusCode).toBe(200);
    expect(webhookAddSpy).not.toHaveBeenCalled();
    expect(activitySetSpy).not.toHaveBeenCalled();
    expect(infoSpy).toHaveBeenCalledWith(expect.stringContaining("ignored_moveiq_events"));

    // 2. Gemischter Payload (moveIQActivities + echte activities) -> Move-IQ ignoriert, echte Aktivität gespeichert
    const mixedResult = await processGarminWebhookPayload({
      moveIQActivities: [
        {
          userId: "garmin_u_moveiq",
          summaryId: "moveiq_passive_2",
          activityType: "CYCLING",
          durationInSeconds: 600,
        },
      ],
      activities: [
        {
          userId: "garmin_u_moveiq",
          summaryId: "real_act_1",
          activityType: "RUNNING",
          startTimeInSeconds: 1735100000,
          durationInSeconds: 2400,
          distanceInMeters: 8000,
        },
      ],
    });
    expect(mixedResult.activitiesProcessed).toBe(1);
    expect(activitySetSpy).toHaveBeenCalledTimes(1);
    infoSpy.mockRestore();
  });
});
