/**
 * Datei-Header: `functions/src/__tests__/garminWebhookSecurity.test.ts`
 * Zweck: Negativ- und Sicherheitstests für Block 1.1 (Garmin-Webhook-SSRF,
 * OAuth2-Token-Diebstahl-Schutz, Redirect-Sperre, Auth/HMAC, Payload-Limit & Rate-Limit).
 * Architektur-Einordnung: Backend-Sicherheits-Testsuite (`functions/src/__tests__/`).
 */

import * as crypto from "crypto";
import axios from "axios";
import {
  findDisallowedCallbackUrlInPayload,
  handleGarminWebhookRequest,
  resetWebhookRateLimitForTesting,
  resolveGarminWebhookItems,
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
});
