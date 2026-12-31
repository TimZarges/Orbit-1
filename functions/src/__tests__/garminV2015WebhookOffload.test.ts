/**
 * @file garminV2015WebhookOffload.test.ts
 * @description Unit-Tests für v2.0.15 (Storage-Offloading für große Garmin-Webhook-Payloads):
 * 1. Payload < 200 KB -> unveränderter Inline-Pfad in Firestore (0 Storage-Writes).
 * 2. Payload ~1,15 MiB -> Gzip-Upload nach `system/webhookPayloads/{eventId}.json.gz` VOR Firestore-Write,
 *    Pointer-Dokument < 1 KB in `webhookEvents`.
 * 3. Firestore-Write-Fehler nach Upload -> Storage-Cleanup wird ausgeführt + HTTP 500.
 * 4. `processGarminWebhookEventDoc` / `resolveWebhookPayloadFromEventData`:
 *    sichere Dekompression (`maxOutputLength`), Gzip-Bomben-Abwehr, `payloadStoragePath`-Guard
 *    und Temp-Datei-Löschung nach terminalem Status.
 * 5. `processFitUpload` Storage-Trigger überspringt `system/webhookPayloads/test.json.gz` lautlos.
 */

import * as admin from "firebase-admin";
import * as zlib from "zlib";
import {
  handleGarminWebhookRequest,
  isSafeWebhookPayloadStoragePath,
  processGarminWebhookEventDoc,
  resetWebhookRateLimitForTesting,
  resolveWebhookPayloadFromEventData,
  WEBHOOK_PAYLOAD_STORAGE_PREFIX,
} from "../import/garmin/webhook";
import { processFitUpload } from "../import/index";

describe("v2.0.15 Garmin Large Webhook Storage-Offload", () => {
  beforeEach(() => {
    jest.restoreAllMocks();
    resetWebhookRateLimitForTesting();
  });

  test("Payload < 200 KB nutzt unverändert den Inline-Pfad ohne Storage-Upload", async () => {
    const addedDocs: Array<Record<string, unknown>> = [];
    const storageSaves: string[] = [];

    const fakeDb = {
      collection: () => ({
        add: async (doc: Record<string, unknown>) => {
          addedDocs.push(doc);
          return { id: "inline_evt_1" };
        },
      }),
    };
    const fakeStorage = {
      bucket: () => ({
        file: (p: string) => ({
          save: async () => {
            storageSaves.push(p);
          },
        }),
      }),
    };

    const fsSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(fsSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TS" },
    });
    jest
      .spyOn(admin, "storage")
      .mockReturnValue(fakeStorage as unknown as admin.storage.Storage);

    const send = jest.fn();
    const status = jest.fn().mockReturnValue({ send });

    await handleGarminWebhookRequest(
      {
        method: "POST",
        headers: {},
        path: "/valid_secret",
        body: { activities: [{ summaryId: "small_1", userId: "g_1" }] },
        ip: "10.0.0.1",
      },
      { status },
      { webhookSecret: "valid_secret" }
    );

    expect(status).toHaveBeenCalledWith(200);
    expect(storageSaves).toHaveLength(0);
    expect(addedDocs).toHaveLength(1);
    expect(addedDocs[0].payload).toBeDefined();
    expect(addedDocs[0].payloadStoragePath).toBeUndefined();
  });

  test("Payload ~1,15 MiB lädt Gzip zuerst nach system/webhookPayloads/{id}.json.gz und schreibt Pointer < 1 KB", async () => {
    const callOrder: string[] = [];
    let savedPath = "";
    let savedBuffer: Buffer | null = null;
    let pointerDoc: Record<string, unknown> | null = null;

    const fakeDb = {
      collection: () => ({
        doc: () => ({
          id: "evt_large_123",
          set: async (doc: Record<string, unknown>) => {
            callOrder.push("firestore_set");
            pointerDoc = doc;
          },
        }),
      }),
    };
    const fakeStorage = {
      bucket: () => ({
        file: (p: string) => ({
          save: async (buf: Buffer) => {
            callOrder.push("storage_save");
            savedPath = p;
            savedBuffer = buf;
          },
          delete: async () => {},
        }),
      }),
    };

    const fsSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(fsSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TS" },
    });
    jest
      .spyOn(admin, "storage")
      .mockReturnValue(fakeStorage as unknown as admin.storage.Storage);

    // ~1,15 MiB activityDetails-Payload erzeugen
    const bigSamples = Array.from({ length: 12000 }, (_, i) => ({
      startTimeInSeconds: 1767180000 + i,
      heartRate: 140 + (i % 20),
      speedMetersPerSecond: 3.5,
      elevationInMeters: 120.5,
    }));
    const largePayload = { activityDetails: [{ summaryId: "big_1", samples: bigSamples }] };
    const rawBody = Buffer.from(JSON.stringify(largePayload), "utf8");
    expect(rawBody.length).toBeGreaterThan(1_100_000);

    const send = jest.fn();
    const status = jest.fn().mockReturnValue({ send });

    await handleGarminWebhookRequest(
      {
        method: "POST",
        headers: {},
        path: "/valid_secret",
        body: largePayload,
        rawBody,
        ip: "10.0.0.2",
      },
      { status },
      { webhookSecret: "valid_secret" }
    );

    expect(status).toHaveBeenCalledWith(200);
    expect(callOrder).toEqual(["storage_save", "firestore_set"]);
    expect(savedPath).toBe(`${WEBHOOK_PAYLOAD_STORAGE_PREFIX}evt_large_123.json.gz`);
    expect(savedBuffer).not.toBeNull();
    expect(zlib.gunzipSync(savedBuffer!).length).toBe(rawBody.length);
    expect(pointerDoc).not.toBeNull();
    expect(pointerDoc!.payloadStoragePath).toBe(savedPath);
    expect(pointerDoc!.payload).toBeUndefined();
    expect(Buffer.byteLength(JSON.stringify(pointerDoc), "utf8")).toBeLessThan(1024);
  });

  test("Firestore-Write-Fehler nach Storage-Upload löscht hochgeladene Datei und antwortet mit HTTP 500", async () => {
    const deletedPaths: string[] = [];
    const errSpy = jest.spyOn(console, "error").mockImplementation(() => {});

    const fakeDb = {
      collection: () => ({
        doc: () => ({
          id: "evt_fail_999",
          set: async () => {
            throw new Error("Transient Firestore outage");
          },
        }),
      }),
    };
    const fakeStorage = {
      bucket: () => ({
        file: (p: string) => ({
          save: async () => {},
          delete: async () => {
            deletedPaths.push(p);
          },
        }),
      }),
    };

    jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    jest
      .spyOn(admin, "storage")
      .mockReturnValue(fakeStorage as unknown as admin.storage.Storage);

    const largePayload = {
      activityDetails: [{ summaryId: "fail_1", padding: "x".repeat(260_000) }],
    };
    const send = jest.fn();
    const status = jest.fn().mockReturnValue({ send });

    await handleGarminWebhookRequest(
      {
        method: "POST",
        headers: {},
        path: "/valid_secret",
        body: largePayload,
        ip: "10.0.0.3",
      },
      { status },
      { webhookSecret: "valid_secret" }
    );

    expect(status).toHaveBeenCalledWith(500);
    expect(deletedPaths).toEqual([`${WEBHOOK_PAYLOAD_STORAGE_PREFIX}evt_fail_999.json.gz`]);
    errSpy.mockRestore();
  });

  test("isSafeWebhookPayloadStoragePath & resolveWebhookPayloadFromEventData blocken Traversal und Gzip-Bomben", async () => {
    expect(isSafeWebhookPayloadStoragePath("system/webhookPayloads/abc123.json.gz")).toBe(true);
    expect(isSafeWebhookPayloadStoragePath("users/other/raw.fit")).toBe(false);
    expect(isSafeWebhookPayloadStoragePath("system/webhookPayloads/../secret.json.gz")).toBe(false);
    expect(isSafeWebhookPayloadStoragePath("system/webhookPayloads/sub/a.json.gz")).toBe(false);
    expect(isSafeWebhookPayloadStoragePath("system/webhookPayloads/a%2fb.json.gz")).toBe(false);

    // Ungültiger Pfad wird vor jedem Storage-Zugriff abgewiesen
    const storageSpy = jest.spyOn(admin, "storage");
    await expect(
      resolveWebhookPayloadFromEventData({ payloadStoragePath: "users/other/raw.fit" })
    ).rejects.toThrow("Invalid payloadStoragePath");
    expect(storageSpy).not.toHaveBeenCalled();

    // Gzip-Bombe (> maxOutputLength) wird von gunzipSync abgewiesen
    const bombCompressed = zlib.gzipSync(Buffer.alloc(2 * 1024 * 1024, "A"));
    storageSpy.mockReturnValue({
      bucket: () => ({
        file: () => ({
          download: async () => [bombCompressed],
        }),
      }),
    } as unknown as admin.storage.Storage);

    await expect(
      resolveWebhookPayloadFromEventData(
        { payloadStoragePath: "system/webhookPayloads/bomb.json.gz" },
        1024 * 64 // 64 KB Cap zum schnellen Test
      )
    ).rejects.toThrow();
  });

  test("processGarminWebhookEventDoc lädt Offload-Gzip, markiert PROCESSED und löscht Temp-Datei", async () => {
    const updates: Array<Record<string, unknown>> = [];
    const deletedPaths: string[] = [];
    const compressed = zlib.gzipSync(Buffer.from(JSON.stringify({}), "utf8"));

    jest.spyOn(admin, "storage").mockReturnValue({
      bucket: () => ({
        file: (p: string) => ({
          download: async () => [compressed],
          delete: async () => {
            deletedPaths.push(p);
          },
        }),
      }),
    } as unknown as admin.storage.Storage);

    const path = `${WEBHOOK_PAYLOAD_STORAGE_PREFIX}evt_ok_1.json.gz`;
    await processGarminWebhookEventDoc(
      {
        update: async (u) => {
          updates.push(u);
        },
      },
      {
        source: "GARMIN",
        status: "RECEIVED",
        payloadStoragePath: path,
      }
    );

    expect(updates).toHaveLength(1);
    expect(updates[0].status).toBe("PROCESSED");
    expect(deletedPaths).toEqual([path]);
  });

  test("processFitUpload Storage-Trigger ignoriert system/webhookPayloads/test.json.gz lautlos", async () => {
    const firestoreSpy = jest.spyOn(admin, "firestore");
    const handler = (processFitUpload as unknown as {
      run: (event: unknown) => Promise<void>;
    }).run;

    await handler({
      data: {
        name: "system/webhookPayloads/test.json.gz",
        metadata: { source: "GARMIN_WEBHOOK_OFFLOAD" },
      },
    });

    expect(firestoreSpy).not.toHaveBeenCalled();
  });
});
