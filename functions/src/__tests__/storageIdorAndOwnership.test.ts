/**
 * Datei-Header: `functions/src/__tests__/storageIdorAndOwnership.test.ts`
 * Zweck: Negativ- und Sicherheitstests für Block 1.2 (Storage-IDOR, Path-Traversal
 * und Activity-ID-Hijacking in `downloadActivityFit`, `deleteActivity` und `processFitUpload`).
 * Architektur-Einordnung: Backend-Sicherheits-Testsuite (`functions/src/__tests__/`).
 */

import {
  isActivityOwnershipValidForUpload,
  isSafeAthleteStoragePath,
  isSafeDocumentId,
} from "../import/storagePathGuard";

describe("Block 1.2 — Storage-IDOR-, Traversal- & Ownership-Härtung", () => {
  test("isSafeAthleteStoragePath erlaubt nur kanonische eigene Pfade unter users/{athleteId}/", () => {
    expect(isSafeAthleteStoragePath("users/ath_1/rawActivities/act_123.fit", "ath_1")).toBe(true);
    expect(isSafeAthleteStoragePath("users/ath_1/fit/act_123.fit.gz", "ath_1")).toBe(true);
    expect(isSafeAthleteStoragePath("users/ath_1/streams/act_123.json.gz", "ath_1")).toBe(true);
    expect(isSafeAthleteStoragePath("users/ath_1/uploads/act_123.gpx", "ath_1")).toBe(true);
  });

  test("isSafeAthleteStoragePath blockiert fremde Athleten-Pfade, Traversal, URL-Encoding & Chats", () => {
    const attacks = [
      "users/victim_2/rawActivities/act_123.fit",
      "users/ath_1/../victim_2/rawActivities/act_123.fit",
      "users/ath_1/rawActivities/../../victim_2/fit/secret.fit",
      "users/ath_1/rawActivities/%2e%2e/victim_2/secret.fit",
      "users/ath_1/rawActivities/%2fsecret.fit",
      "users/ath_1\\rawActivities\\act_123.fit",
      "/users/ath_1/rawActivities/act_123.fit",
      "chats/chat_1/files/private.pdf",
      "users/ath_1/private/integrations",
      "users/ath_1/rawActivities/.hidden.fit",
      "users/ath_1/rawActivities/sub/act_123.fit",
      "",
    ];

    for (const p of attacks) {
      expect(isSafeAthleteStoragePath(p, "ath_1")).toBe(false);
    }
  });

  test("isSafeDocumentId blockiert Pfadtrenner und Traversal in activityId / athleteId", () => {
    expect(isSafeDocumentId("act_123-abc")).toBe(true);
    expect(isSafeDocumentId("../victim_act")).toBe(false);
    expect(isSafeDocumentId("ath_1/act_2")).toBe(false);
    expect(isSafeDocumentId("act%2f2")).toBe(false);
    expect(isSafeDocumentId("")).toBe(false);
  });

  test("isActivityOwnershipValidForUpload blockiert Activity-ID-Hijacking durch andere Nutzer", () => {
    // Neues Dokument (noch nicht vorhanden) -> zulässig
    expect(isActivityOwnershipValidForUpload(undefined, "ath_1")).toBe(true);
    // Bestehendes eigenes Dokument -> zulässig
    expect(isActivityOwnershipValidForUpload({ athleteId: "ath_1" }, "ath_1")).toBe(true);
    // Bestehendes fremdes Dokument -> strikt blockiert (Hijacking-Schutz)
    expect(isActivityOwnershipValidForUpload({ athleteId: "victim_2" }, "attacker_1")).toBe(false);
  });
});
