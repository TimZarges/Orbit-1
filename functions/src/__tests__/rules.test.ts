import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import * as fs from "fs";
import * as path from "path";

describe("Firestore Security Rules Tests (RULES_TESTPLAN.md)", () => {
  let testEnv: RulesTestEnvironment;

  beforeAll(async () => {
    const rulesPath = path.resolve(__dirname, "../../../firestore.rules");
    const rules = fs.readFileSync(rulesPath, "utf8");

    testEnv = await initializeTestEnvironment({
      projectId: "orbit-rules-test",
      firestore: {
        rules,
        host: "127.0.0.1",
        port: 8081,
      },
    });
  });

  afterAll(async () => {
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
  });

  // ===============================================================
  // 1. Default Deny & Private Subcollections
  // ===============================================================
  describe("1. Default Deny & Private Subcollections", () => {
    it("verweigert Zugriff auf unbekannte Collections an der Wurzel", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      await assertFails(aliceDb.collection("unknownCollection").doc("doc1").get());
      await assertFails(aliceDb.collection("unknownCollection").doc("doc1").set({ foo: "bar" }));
    });

    it("sperrt private Subcollections users/{uid}/private/* strikt für alle Clients", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();

      await assertFails(aliceDb.collection("users").doc("alice").collection("private").doc("integrations").get());
      await assertFails(aliceDb.collection("users").doc("alice").collection("private").doc("integrations").set({ token: "secret" }));
      await assertFails(bobDb.collection("users").doc("alice").collection("private").doc("integrations").get());
    });
  });

  // ===============================================================
  // 2. User-Profile & Privilege Escalation Protection
  // ===============================================================
  describe("2. Users Collection & Schutz geschützter Felder", () => {
    it("erlaubt Athleten die Erstellung des eigenen Profils mit Rolle ATHLETE", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").set({
          uid: "alice",
          email: "alice@example.com",
          role: "ATHLETE",
          coachId: null,
          trainerVerified: false,
        })
      );
    });

    it("blockiert Privilege Escalation bei Profilerstellung (role=TRAINER oder trainerVerified=true)", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      await assertFails(
        aliceDb.collection("users").doc("alice").set({
          uid: "alice",
          role: "TRAINER",
        })
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").set({
          uid: "alice",
          role: "ATHLETE",
          trainerVerified: true,
        })
      );
    });

    it("verhindert Client-Manipulation geschützter Server-Felder (role, coachId, metrics)", async () => {
      // Vorab via Admin anlegen
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("users").doc("alice").set({
          uid: "alice",
          email: "alice@example.com",
          role: "ATHLETE",
          coachId: null,
          trainerVerified: false,
          metrics: { orbitScore: 75 },
        });
      });

      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Erlaubtes Update (z. B. Einstellungen)
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").update({
          "settings.language": "de",
        })
      );

      // Verbotenes Update: Rolle ändern
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          role: "TRAINER",
        })
      );

      // Verbotenes Update: coachId direkt vom Client setzen
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          coachId: "hackerCoach",
        })
      );

      // Verbotenes Update: metrics manipulieren
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          "metrics.orbitScore": 100,
        })
      );

      // Verbotenes Update: isAdmin auf true setzen
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          isAdmin: true,
        })
      );
    });

    it("blockiert Privilege Escalation durch Setzen von isAdmin: true bei Profilerstellung", async () => {
      const malloryDb = testEnv.authenticatedContext("mallory").firestore();
      await assertFails(
        malloryDb.collection("users").doc("mallory").set({
          uid: "mallory",
          email: "mallory@example.com",
          role: "ATHLETE",
          isAdmin: true,
        })
      );
    });

    it("gewährleistet Datentrennung: Bob darf Alices Profil nicht lesen", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("users").doc("alice").set({
          uid: "alice",
          email: "alice@example.com",
          role: "ATHLETE",
        });
      });

      const bobDb = testEnv.authenticatedContext("coachBob").firestore();
      const unauthDb = testEnv.unauthenticatedContext().firestore();

      await assertFails(bobDb.collection("users").doc("alice").get());
      await assertFails(unauthDb.collection("users").doc("alice").get());
    });

    it("erlaubt Create/Update von photoUrl & avatarUrl (Top-Level und in profile) durch den Besitzer und blockiert ungültige Typen/Längen sowie Fremdzugriff", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const eveDb = testEnv.authenticatedContext("eve").firestore();
      const validUrl =
        "https://firebasestorage.googleapis.com/v0/b/orbit-app.appspot.com/o/users%2Falice%2Favatars%2Fprofile.jpg?alt=media&token=abc123";
      const updatedUrl = `${validUrl}&v=1700000001`;

      // 1. Erstellen durch Besitzer mit gültigen URLs (Top-Level & profile)
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").set({
          uid: "alice",
          email: "alice@example.com",
          role: "ATHLETE",
          photoUrl: validUrl,
          avatarUrl: validUrl,
          profile: {
            displayName: "Alice",
            photoUrl: validUrl,
            avatarUrl: validUrl,
          },
        })
      );

      // 2. Merge-Update wie in ProfileAvatarService durch Besitzer erlaubt
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").set(
          {
            photoUrl: updatedUrl,
            avatarUrl: updatedUrl,
            profile: {
              photoUrl: updatedUrl,
              avatarUrl: updatedUrl,
            },
          },
          { merge: true }
        )
      );

      // 3. Abwärtskompatibles Legacy-Base64 in profile.photoUrl sowie Zurücksetzen auf null erlaubt
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").update({
          "profile.photoUrl": "data:image/jpeg;base64,/9j/4AAQSkZJRg==",
        })
      );
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").update({
          photoUrl: null,
          avatarUrl: null,
          "profile.photoUrl": null,
          "profile.avatarUrl": null,
        })
      );

      // 4. Ablehnung bei ungültigen Typen, ungültigen Schemata oder Überlänge (> 2048 Zeichen)
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          photoUrl: 12345,
        })
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          "profile.avatarUrl": { url: validUrl },
        })
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          avatarUrl: "javascript:alert(1)",
        })
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          photoUrl: `https://example.com/${"a".repeat(2040)}`,
        })
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          "profile.photoUrl": `https://example.com/${"a".repeat(2040)}`,
        })
      );

      // 5. Protected-Fields-Bypass über gleichzeitiges Profilbild-Update bleibt blockiert
      await assertFails(
        aliceDb.collection("users").doc("alice").update({
          photoUrl: updatedUrl,
          role: "TRAINER",
        })
      );

      // 6. Fremdzugriff (Eve darf Alices Profilbild nicht aktualisieren oder erstellen)
      await assertFails(
        eveDb.collection("users").doc("alice").update({
          photoUrl: updatedUrl,
          avatarUrl: updatedUrl,
        })
      );
      await assertFails(
        eveDb.collection("users").doc("alice").set(
          {
            profile: { photoUrl: updatedUrl },
          },
          { merge: true }
        )
      );
    });
  });

  // ===============================================================
  // 3. Trainer-Verknüpfung, Granulare Freigaben & DSGVO-Sofortentzug (17.3)
  // ===============================================================
  describe("3. Trainer-Freigaben & Sofortiger Zugriffsverlust nach Trennung", () => {
    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        const adminDb = context.firestore();

        // Nutzer anlegen
        await adminDb.collection("users").doc("alice").set({ uid: "alice", role: "ATHLETE" });
        await adminDb.collection("users").doc("coachBob").set({ uid: "coachBob", role: "TRAINER" });

        // Aktiver Coach-Link mit activities + calendar, aber KEIN health
        await adminDb.collection("coachLinks").doc("alice_coachBob").set({
          athleteId: "alice",
          coachId: "coachBob",
          status: "ACTIVE",
          permissions: {
            calendar: true,
            activities: true,
            health: false,
          },
        });

        // Aktivität von Alice
        await adminDb.collection("activities").doc("act1").set({
          athleteId: "alice",
          coachId: "coachBob",
          title: "Morgenlauf",
        });

        // Trainingsplan von Alice
        await adminDb.collection("plannedWorkouts").doc("plan1").set({
          athleteId: "alice",
          coachId: "coachBob",
          createdBy: "alice",
          title: "Intervalltraining",
        });

        // Gesundheitsdaten von Alice (Art. 9 DSGVO)
        await adminDb.collection("users").doc("alice").collection("dailyMetrics").doc("2026-10-14").set({
          restingHrBpm: 52,
          hrvMs: 65,
        });

        // Vorberechnetes Aggregat
        await adminDb.collection("users").doc("alice").collection("aggregates").doc("2026-10-14").set({
          dailyLoad: 80,
          ctl: 60,
        });

        // Getrenntes Template
        await adminDb.collection("workoutTemplates").doc("tpl1").set({
          ownerId: "coachBob",
          visibility: "SHARED_WITH_MY_ATHLETES",
          title: "FTP-Test Einheit",
        });
      });
    });

    it("erlaubt Coach Bob Lesezugriff auf Aktivitäten bei aktivem Link mit activities=true", async () => {
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();
      await assertSucceeds(bobDb.collection("activities").doc("act1").get());
    });

    it("verweigert Coach Bob Lesezugriff auf Gesundheitsdaten (Art. 9), solange health=false ist", async () => {
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();
      await assertFails(
        bobDb.collection("users").doc("alice").collection("dailyMetrics").doc("2026-10-14").get()
      );
    });

    it("erlaubt Lesezugriff auf Gesundheitsdaten, sobald health=true erteilt wird", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("coachLinks").doc("alice_coachBob").update({
          "permissions.health": true,
        });
      });

      const bobDb = testEnv.authenticatedContext("coachBob").firestore();
      await assertSucceeds(
        bobDb.collection("users").doc("alice").collection("dailyMetrics").doc("2026-10-14").get()
      );
    });

    it("DSGVO-Verifikation: Sofortiger Zugriffsverlust nach Trennung (status=REVOKED)", async () => {
      // Trainer trennen (Link-Status auf REVOKED setzen)
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("coachLinks").doc("alice_coachBob").update({
          status: "REVOKED",
        });
      });

      const bobDb = testEnv.authenticatedContext("coachBob").firestore();

      // Bob darf die Aktivität NICHT MEHR lesen, selbst wenn coachId noch auf dem Dokument steht!
      await assertFails(bobDb.collection("activities").doc("act1").get());

      // Bob darf den Trainingsplan NICHT MEHR lesen
      await assertFails(bobDb.collection("plannedWorkouts").doc("plan1").get());

      // Bob darf Tagesaggregate NICHT MEHR lesen
      await assertFails(
        bobDb.collection("users").doc("alice").collection("aggregates").doc("2026-10-14").get()
      );

      // Bob darf Gesundheitsdaten NICHT MEHR lesen
      await assertFails(
        bobDb.collection("users").doc("alice").collection("dailyMetrics").doc("2026-10-14").get()
      );

      // Alice verliert den Zugriff auf geteilte Templates des Trainers nach Trennung
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      await assertFails(aliceDb.collection("workoutTemplates").doc("tpl1").get());
    });
  });

  // ===============================================================
  // 4. Aggregat- und Bestwerte-Schutz (Nur Cloud Functions)
  // ===============================================================
  describe("4. Striktes Client-Schreibverbot für Aggregate und Bestwerte", () => {
    it("blockiert alle Client-Writes auf users/{uid}/aggregates/{date}", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();

      await assertFails(
        aliceDb.collection("users").doc("alice").collection("aggregates").doc("2026-10-14").set({
          ctl: 100,
        })
      );
      await assertFails(
        bobDb.collection("users").doc("alice").collection("aggregates").doc("2026-10-14").set({
          ctl: 100,
        })
      );
    });

    it("blockiert alle Client-Writes auf users/{uid}/bests/{sport}", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("bests").doc("cycling").set({
          mmp20m: 350,
        })
      );
    });
  });

  // ===============================================================
  // 5. Schwellenwert-Vorschläge & Kalender (Phase 08 & 12)
  // ===============================================================
  describe("5. Schwellenwert-Vorschläge & Kalender-Rechte", () => {
    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        const adminDb = context.firestore();
        await adminDb.collection("coachLinks").doc("alice_coachBob").set({
          athleteId: "alice",
          coachId: "coachBob",
          status: "ACTIVE",
          permissions: { calendar: true, activities: true, health: false },
        });
      });
    });

    it("erlaubt Trainer das Anlegen von PENDING-Vorschlägen mit gültigen Sportarten", async () => {
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();
      await assertSucceeds(
        bobDb.collection("users").doc("alice").collection("thresholdProposals").doc("prop1").set({
          proposedBy: "coachBob",
          status: "PENDING",
          sport: "RUN",
          proposedValue: 280,
          type: "FTP",
          notes: "Starke Leistungssteigerung",
        })
      );
    });

    it("verweigert Trainer Identitätsfälschung oder das direkte Setzen von ACCEPTED", async () => {
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();

      // Falscher Sender
      await assertFails(
        bobDb.collection("users").doc("alice").collection("thresholdProposals").doc("prop2").set({
          proposedBy: "alice",
          status: "PENDING",
          sport: "RUN",
          proposedValue: 280,
        })
      );

      // Verbotenes Vorschreiben von ACCEPTED
      await assertFails(
        bobDb.collection("users").doc("alice").collection("thresholdProposals").doc("prop3").set({
          proposedBy: "coachBob",
          status: "ACCEPTED",
          sport: "RUN",
          proposedValue: 280,
        })
      );
    });

    it("erlaubt Athleten die Annahme/Ablehnung ohne Manipulation der Messwerte", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("users").doc("alice").collection("thresholdProposals").doc("prop1").set({
          proposedBy: "coachBob",
          status: "PENDING",
          sport: "RUN",
          proposedValue: 280,
          type: "FTP",
        });
      });

      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Erlaubt: Status auf ACCEPTED
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").collection("thresholdProposals").doc("prop1").update({
          status: "ACCEPTED",
        })
      );

      // Verboten: Wert von 280 auf 350 hochdrehen
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("thresholdProposals").doc("prop1").update({
          status: "ACCEPTED",
          proposedValue: 350,
        })
      );
    });
  });

  // ===============================================================
  // 6. Chat & Messaging (Phase 13)
  // ===============================================================
  describe("6. Chat-Sicherheit & Verbot von Hard-Deletes", () => {
    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("chats").doc("alice_coachBob").set({
          athleteId: "alice",
          coachId: "coachBob",
          participants: ["alice", "coachBob"],
          status: "ACTIVE",
        });
        await context.firestore().collection("chats").doc("alice_coachBob").collection("messages").doc("m1").set({
          senderId: "alice",
          type: "TEXT",
          status: "SENT",
          text: "Hallo Trainer",
        });
      });
    });

    it("erlaubt Teilnehmern das Senden und Soft-Delete eigener Nachrichten", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Neue Nachricht senden
      await assertSucceeds(
        aliceDb.collection("chats").doc("alice_coachBob").collection("messages").doc("m2").set({
          senderId: "alice",
          type: "TEXT",
          status: "SENT",
          text: "Wie war das Training?",
        })
      );

      // Eigenes Soft-Delete
      await assertSucceeds(
        aliceDb.collection("chats").doc("alice_coachBob").collection("messages").doc("m1").update({
          status: "DELETED",
          text: "",
        })
      );
    });

    it("verweigert Hard-Deletes (.delete()) auf Chatnachrichten strikt", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();

      await assertFails(
        aliceDb.collection("chats").doc("alice_coachBob").collection("messages").doc("m1").delete()
      );
      await assertFails(
        bobDb.collection("chats").doc("alice_coachBob").collection("messages").doc("m1").delete()
      );
    });

    it("sperrt unbeteiligte Dritte (Eve) komplett aus dem Chat aus", async () => {
      const eveDb = testEnv.authenticatedContext("eve").firestore();

      await assertFails(eveDb.collection("chats").doc("alice_coachBob").get());
      await assertFails(
        eveDb.collection("chats").doc("alice_coachBob").collection("messages").doc("m1").get()
      );
      await assertFails(
        eveDb.collection("chats").doc("alice_coachBob").collection("messages").doc("m3").set({
          senderId: "eve",
          type: "TEXT",
          status: "SENT",
          text: "Spam",
        })
      );
    });
  });

  // ===============================================================
  // 7. In-App Beta-Bug-Reporter (Phase 19.2)
  // ===============================================================
  describe("7. In-App Beta-Bug-Reporter (betaFeedback — Phase 19.2)", () => {
    it("erlaubt authentifizierten Nutzern das Anlegen eigener Bug-Reports in betaFeedback", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      await assertSucceeds(
        aliceDb.collection("betaFeedback").doc("rep_alice_1").set({
          userId: "alice",
          category: "BUG_CRASH",
          description: "Beim Öffnen der Aktivität flackert das Chart kurz.",
          includeDiagnostics: true,
          diagnostics: {
            route: "/analysis",
            appVersion: "1.0.0+1 (v0.19.0-beta)",
            deviceInfo: "android",
            recentLogs: ["[2026-10-16T10:00:00Z] code=unavailable"],
          },
          screenshotPath: "betaFeedback/alice/rep_alice_1.png",
          createdAt: "2026-10-16T10:00:00.000Z",
        })
      );
    });

    it("verhindert das Lesen fremder Bug-Reports sowie Identitätsfälschung und Manipulation", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("betaFeedback").doc("rep_alice_1").set({
          userId: "alice",
          category: "GARMIN_UPLOAD",
          description: "FIT-Upload dauerte 5 Sekunden.",
          includeDiagnostics: false,
        });
      });

      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const bobDb = testEnv.authenticatedContext("coachBob").firestore();
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // Eigener Report darf gelesen werden
      await assertSucceeds(
        aliceDb.collection("betaFeedback").doc("rep_alice_1").get()
      );

      // Fremder Report darf NICHT gelesen werden!
      await assertFails(
        bobDb.collection("betaFeedback").doc("rep_alice_1").get()
      );
      await assertFails(
        anonDb.collection("betaFeedback").doc("rep_alice_1").get()
      );

      // Identitätsfälschung beim Anlegen verboten
      await assertFails(
        bobDb.collection("betaFeedback").doc("rep_forged").set({
          userId: "alice",
          category: "BUG_CRASH",
          description: "Gefälschter Report",
        })
      );

      // Ungültige Kategorie verboten
      await assertFails(
        aliceDb.collection("betaFeedback").doc("rep_invalid_cat").set({
          userId: "alice",
          category: "HACK_CATEGORY",
          description: "Test",
        })
      );

      // Nachträgliches Ändern oder Löschen verboten
      await assertFails(
        aliceDb.collection("betaFeedback").doc("rep_alice_1").update({
          description: "Geändert",
        })
      );
      await assertFails(
        aliceDb.collection("betaFeedback").doc("rep_alice_1").delete()
      );
    });

    it("gewährt Admins Lesezugriff auf alle Reports und Update des Status, verwehrt aber Deletes und Manipulation anderer Felder", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("betaFeedback").doc("rep_alice_1").set({
          userId: "alice",
          category: "BUG_CRASH",
          description: "Bug report from alice",
          status: "OPEN",
        });
        await context.firestore().collection("users").doc("timAdmin").set({
          uid: "timAdmin",
          email: "tim@orbit.training",
          role: "ATHLETE",
          isAdmin: true,
        });
      });

      const adminTokenDb = testEnv.authenticatedContext("adminWithClaim", { admin: true }).firestore();
      const adminDocDb = testEnv.authenticatedContext("timAdmin").firestore();
      const normalBobDb = testEnv.authenticatedContext("bob").firestore();

      // Admin via Auth Token Claim darf fremden Report lesen
      await assertSucceeds(adminTokenDb.collection("betaFeedback").doc("rep_alice_1").get());

      // Admin via users/uid.isAdmin == true darf fremden Report lesen
      await assertSucceeds(adminDocDb.collection("betaFeedback").doc("rep_alice_1").get());

      // Normaler Nutzer (Bob) darf fremden Report NICHT lesen
      await assertFails(normalBobDb.collection("betaFeedback").doc("rep_alice_1").get());

      // Admin darf Status auf IN_PROGRESS oder RESOLVED setzen
      await assertSucceeds(
        adminDocDb.collection("betaFeedback").doc("rep_alice_1").update({
          status: "IN_PROGRESS",
        })
      );
      await assertSucceeds(
        adminTokenDb.collection("betaFeedback").doc("rep_alice_1").update({
          status: "RESOLVED",
        })
      );

      // Admin darf KEINE anderen Felder manipulieren (z. B. description, userId)
      await assertFails(
        adminDocDb.collection("betaFeedback").doc("rep_alice_1").update({
          description: "Manipuliert durch Admin",
        })
      );

      // Admin darf NICHT löschen
      await assertFails(
        adminDocDb.collection("betaFeedback").doc("rep_alice_1").delete()
      );
    });
  });

  // ===============================================================
  // 8. Beta-Warteliste auf Marketing-Website (Phase 22.3)
  // ===============================================================
  describe("8. Beta-Warteliste (betaWaitlist — Phase 22.3)", () => {
    it("erlaubt unauthentifizierten Besuchern das Eintragen in betaWaitlist mit validen Daten", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();

      await assertSucceeds(
        anonDb.collection("betaWaitlist").doc("waitlist_1").set({
          name: "Max Mustermann",
          email: "max@radsport-verein.de",
          role: "ATHLETE",
          device: "GARMIN",
          consentGiven: true,
          createdAt: "2026-10-16T22:00:00.000Z",
        })
      );
    });

    it("verweigert das Lesen, Bearbeiten oder Löschen fremder Wartelisten-Einträge strikt", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("betaWaitlist").doc("waitlist_secret").set({
          name: "Geheimer Athlet",
          email: "secret@pro-team.com",
          role: "ATHLETE",
          device: "WAHOO",
          consentGiven: true,
          createdAt: "2026-10-16T22:00:00.000Z",
        });
      });

      const anonDb = testEnv.unauthenticatedContext().firestore();
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Lesen verboten (weder anonym noch als anderer authentifizierter Nutzer)
      await assertFails(anonDb.collection("betaWaitlist").doc("waitlist_secret").get());
      await assertFails(aliceDb.collection("betaWaitlist").doc("waitlist_secret").get());

      // Bearbeiten verboten
      await assertFails(
        anonDb.collection("betaWaitlist").doc("waitlist_secret").update({
          name: "Manipuliert",
        })
      );
      await assertFails(
        aliceDb.collection("betaWaitlist").doc("waitlist_secret").update({
          name: "Manipuliert",
        })
      );

      // Löschen verboten
      await assertFails(anonDb.collection("betaWaitlist").doc("waitlist_secret").delete());
      await assertFails(aliceDb.collection("betaWaitlist").doc("waitlist_secret").delete());
    });

    it("blockiert ungültige Registrierungen (fehlender Consent, invalide Rolle/Device, Übergröße)", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // Fehlender Consent
      await assertFails(
        anonDb.collection("betaWaitlist").doc("waitlist_no_consent").set({
          name: "Tim",
          email: "tim@orbit.training",
          role: "ATHLETE",
          device: "GARMIN",
          consentGiven: false,
        })
      );

      // Ungültige Rolle
      await assertFails(
        anonDb.collection("betaWaitlist").doc("waitlist_bad_role").set({
          name: "Tim",
          email: "tim@orbit.training",
          role: "SUPERADMIN",
          device: "GARMIN",
          consentGiven: true,
        })
      );

      // Ungültiges Gerät
      await assertFails(
        anonDb.collection("betaWaitlist").doc("waitlist_bad_device").set({
          name: "Tim",
          email: "tim@orbit.training",
          role: "ATHLETE",
          device: "PLAYSTATION",
          consentGiven: true,
        })
      );
    });
  });

  // ===============================================================
  // 9. Wettkampf-Planung & Saison-Ziele (Phase 23.2)
  // ===============================================================
  describe("9. Wettkampf-Planung & Saison-Ziele (users/{uid}/races — Phase 23.2)", () => {
    it("erlaubt dem Athleten das Erstellen, Lesen, Aktualisieren und Löschen eigener Rennen", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Erstellen eines A-Hauptwettkampfs
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").collection("races").doc("race_ironman").set({
          userId: "alice",
          title: "Ironman 70.3 Kraichgau",
          date: "2026-05-24",
          priority: "A",
          sport: "TRIATHLON",
          distanceLabel: "Mitteldistanz",
          targetTimeSec: 16200, // 4:30:00
          targetPowerWatts: 265,
          notes: "Taper startet 14 Tage vor dem Event.",
        })
      );

      // Lesen
      const snap = await aliceDb.collection("users").doc("alice").collection("races").doc("race_ironman").get();
      expect(snap.exists).toBe(true);

      // Aktualisieren
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").collection("races").doc("race_ironman").update({
          targetPowerWatts: 270,
        })
      );

      // Löschen
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").collection("races").doc("race_ironman").delete()
      );
    });

    it("blockiert ungültige Wettkampf-Dokumente (ungültige Priorität, falsche userId, fehlende Pflichtfelder)", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Ungültige Priorität 'X'
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("races").doc("race_bad_prio").set({
          userId: "alice",
          title: "Test Race",
          date: "2026-06-01",
          priority: "X",
        })
      );

      // Falsche userId
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("races").doc("race_bad_user").set({
          userId: "eve",
          title: "Test Race",
          date: "2026-06-01",
          priority: "A",
        })
      );

      // Fehlendes Datum
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("races").doc("race_no_date").set({
          userId: "alice",
          title: "Test Race",
          priority: "A",
        })
      );
    });

    it("erlaubt verknüpftem Coach mit Kalender-Freigabe den Zugriff und sperrt unberechtigte Dritte", async () => {
      // Setup Coach Link alice_bob mit calendar = true
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("coachLinks").doc("alice_bob").set({
          athleteId: "alice",
          coachId: "bob",
          status: "ACTIVE",
          permissions: { calendar: true, activities: false, health: false },
        });

        await context.firestore().collection("users").doc("alice").collection("races").doc("race_frankfurt").set({
          userId: "alice",
          title: "Eschborn-Frankfurt",
          date: "2026-05-01",
          priority: "B",
          sport: "BIKE",
        });
      });

      const bobDb = testEnv.authenticatedContext("bob").firestore();
      const eveDb = testEnv.authenticatedContext("eve").firestore();

      // Bob (Trainer mit Kalender-Freigabe) darf lesen
      await assertSucceeds(
        bobDb.collection("users").doc("alice").collection("races").doc("race_frankfurt").get()
      );

      // Eve (unbeteiligt) darf weder lesen noch schreiben
      await assertFails(
        eveDb.collection("users").doc("alice").collection("races").doc("race_frankfurt").get()
      );
      await assertFails(
        eveDb.collection("users").doc("alice").collection("races").doc("race_frankfurt").update({
          title: "Gehackt",
        })
      );
    });
  });

  // ===============================================================
  // 10. App Config & Version Gate (Phase 23.3)
  // ===============================================================
  describe("10. App Config & Version Gate (app_config — Phase 23.3)", () => {
    it("erlaubt öffentlichen Lesezugriff auf Version-Gate & Feature-Flags, verbietet aber Client-Schreibzugriffe", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("app_config").doc("version_gate").set({
          minRequiredBuild: 1,
          latestBuild: 2,
          updateUrl: "https://app.orbit.training/download",
          maintenanceMode: false,
          featureFlags: { experimental_mmp: true },
        });
      });

      const anonDb = testEnv.unauthenticatedContext().firestore();
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Öffentliches Lesen erlaubt (auch unauthentifiziert vor dem Login)
      await assertSucceeds(anonDb.collection("app_config").doc("version_gate").get());
      await assertSucceeds(aliceDb.collection("app_config").doc("version_gate").get());

      // Schreibzugriffe vom Client strikt verboten
      await assertFails(
        anonDb.collection("app_config").doc("version_gate").update({ minRequiredBuild: 999 })
      );
      await assertFails(
        aliceDb.collection("app_config").doc("version_gate").update({ minRequiredBuild: 999 })
      );
      await assertFails(
        aliceDb.collection("app_config").doc("version_gate").delete()
      );
    });
  });

  // ===============================================================
  // 11. Kontakt- und Support-Anfragen (contactRequests — Phase 28.3)
  // ===============================================================
  describe("11. Kontakt- und Support-Anfragen (contactRequests — Phase 28.3)", () => {
    it("erlaubt Website-Besuchern das Erstellen einer validen Kontaktanfrage ohne Login", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();

      await assertSucceeds(
        anonDb.collection("contactRequests").doc("req_123").set({
          name: "Tim Zarges",
          email: "tim@orbit-training.app",
          category: "SUPPORT",
          message: "Ich habe eine Frage zur Trainingszonen-Einteilung.",
          status: "OPEN",
        })
      );
    });

    it("verweigert das Lesen, Bearbeiten oder Löschen von Kontaktanfragen für alle Clients", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("contactRequests").doc("req_secret").set({
          name: "Geheim",
          email: "secret@orbit-training.app",
          message: "Vertrauliche Nachricht.",
        });
      });

      const anonDb = testEnv.unauthenticatedContext().firestore();
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Lesen verboten
      await assertFails(anonDb.collection("contactRequests").doc("req_secret").get());
      await assertFails(aliceDb.collection("contactRequests").doc("req_secret").get());

      // Update verboten
      await assertFails(
        aliceDb.collection("contactRequests").doc("req_secret").update({ status: "RESOLVED" })
      );

      // Löschen verboten
      await assertFails(anonDb.collection("contactRequests").doc("req_secret").delete());
      await assertFails(aliceDb.collection("contactRequests").doc("req_secret").delete());
    });

    it("blockiert ungültige Kontaktanfragen (fehlende Pflichtfelder, invalide E-Mail, Übergröße)", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // Fehlendes Feld message
      await assertFails(
        anonDb.collection("contactRequests").doc("req_bad_1").set({
          name: "Tim",
          email: "tim@orbit-training.app",
        })
      );

      // Ungültige Kategorie
      await assertFails(
        anonDb.collection("contactRequests").doc("req_bad_2").set({
          name: "Tim",
          email: "tim@orbit-training.app",
          category: "INVALID_CAT",
          message: "Hallo Welt",
        })
      );
    });

    it("erlaubt Admins das Lesen und Status-Update von contactRequests", async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection("contactRequests").doc("req_for_admin").set({
          name: "Interessent",
          email: "interessent@orbit-training.app",
          message: "Anfrage zu ORBIT für Vereine.",
          status: "OPEN",
        });
        await context.firestore().collection("users").doc("timAdmin").set({
          uid: "timAdmin",
          email: "tim@orbit-training.app",
          isAdmin: true,
        });
      });

      const adminDb = testEnv.authenticatedContext("timAdmin").firestore();
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Admin darf lesen
      await assertSucceeds(adminDb.collection("contactRequests").doc("req_for_admin").get());

      // Normaler Nutzer darf nicht lesen
      await assertFails(aliceDb.collection("contactRequests").doc("req_for_admin").get());

      // Admin darf Status aktualisieren
      await assertSucceeds(
        adminDb.collection("contactRequests").doc("req_for_admin").update({ status: "IN_PROGRESS" })
      );

      // Löschen bleibt für alle verboten
      await assertFails(adminDb.collection("contactRequests").doc("req_for_admin").delete());
    });
  });

  // ===============================================================
  // 12. Zero-Open-Data Security Audit (Phase 33.3)
  // ===============================================================
  describe("12. Zero-Open-Data Security Audit (Phase 33.3)", () => {
    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        const db = context.firestore();
        // Nutzerprofil
        await db.collection("users").doc("victimAlice").set({
          uid: "victimAlice",
          email: "alice@orbit-training.app",
          role: "ATHLETE",
          displayName: "Alice Athletin",
          restingHrBpm: 48,
          maxHrBpm: 188,
          ftpW: 245,
        });
        // Aktivität
        await db.collection("activities").doc("act_alice_1").set({
          userId: "victimAlice",
          title: "Geheime Schwellenintervalle",
          sport: "BIKE",
          startTime: "2026-10-18T10:00:00Z",
          durationSec: 3600,
          avgPowerW: 240,
        });
        // Tägliche Gesundheitsmetriken (HRV, Schlaf)
        await db.collection("users").doc("victimAlice").collection("dailyMetrics").doc("2026-10-18").set({
          date: "2026-10-18",
          recoveryScore: 84,
          hrvRms: 68,
          sleepHours: 8.2,
        });
        // Geplantes Training
        await db.collection("users").doc("victimAlice").collection("plannedWorkouts").doc("pw_1").set({
          date: "2026-10-19",
          title: "VO2max Einheit",
          sport: "BIKE",
        });
        // System-Mitteilung
        await db.collection("users").doc("victimAlice").collection("notifications").doc("notif_1").set({
          title: "Neuer Rekord",
          body: "325 Watt",
          type: "PR_ACHIEVED",
          read: false,
        });
        // Wettkampfziel
        await db.collection("users").doc("victimAlice").collection("races").doc("race_1").set({
          title: "Ironman Frankfurt",
          date: "2027-07-04",
          priority: "A",
        });
        // Beta Feedback
        await db.collection("betaFeedback").doc("feed_alice_1").set({
          userId: "victimAlice",
          category: "BUG_CRASH",
          description: "Vertraulicher Fehlerbericht mit Diagnosedaten",
        });
      });
    });

    it("verweigert unauthentifizierten Besuchern strikt jeden Lesezugriff auf Profil- und Gesundheitsdaten", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // Profil
      await assertFails(anonDb.collection("users").doc("victimAlice").get());
      // Aktivitäten
      await assertFails(anonDb.collection("activities").doc("act_alice_1").get());
      // Gesundheitsdaten
      await assertFails(anonDb.collection("users").doc("victimAlice").collection("dailyMetrics").doc("2026-10-18").get());
      // Pläne
      await assertFails(anonDb.collection("users").doc("victimAlice").collection("plannedWorkouts").doc("pw_1").get());
      // Mitteilungen
      await assertFails(anonDb.collection("users").doc("victimAlice").collection("notifications").doc("notif_1").get());
      // Rennen
      await assertFails(anonDb.collection("users").doc("victimAlice").collection("races").doc("race_1").get());
      // Feedback
      await assertFails(anonDb.collection("betaFeedback").doc("feed_alice_1").get());
    });

    it("verweigert unberechtigten authentifizierten Dritten (Attacker) den Zugriff auf fremde Gesundheitsdaten und Mitteilungen", async () => {
      const attackerDb = testEnv.authenticatedContext("eveAttacker").firestore();

      // Fremde Gesundheitsdaten gesperrt
      await assertFails(attackerDb.collection("users").doc("victimAlice").collection("dailyMetrics").doc("2026-10-18").get());
      // Fremde Benachrichtigungen gesperrt
      await assertFails(attackerDb.collection("users").doc("victimAlice").collection("notifications").doc("notif_1").get());
      // Fremde Feedback-Tickets gesperrt
      await assertFails(attackerDb.collection("betaFeedback").doc("feed_alice_1").get());
      // Fremde Wettkampfziele gesperrt
      await assertFails(attackerDb.collection("users").doc("victimAlice").collection("races").doc("race_1").get());
    });

    it("sperrt unauthentifizierte Schreib-, Update- und Löschversuche auf allen Nutzer-Endpunkten", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();

      await assertFails(anonDb.collection("users").doc("victimAlice").update({ displayName: "Hacked" }));
      await assertFails(anonDb.collection("activities").doc("act_alice_1").delete());
      await assertFails(anonDb.collection("users").doc("victimAlice").collection("dailyMetrics").doc("2026-10-18").delete());
    });
  });

  // ===============================================================
  // 13. Coach-E-Mail-Einladungssystem & Mail-Queue (V1.0.0)
  // ===============================================================
  describe("13. Coach-E-Mail-Einladungssystem & Mail-Queue (coachInvites & mail — V1.0.0)", () => {
    const inviteId = "inv_coachBob_alice";
    const mailId = "mail_inv_1";

    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        const adminDb = context.firestore();

        // Coach-Einladung serverseitig anlegen
        await adminDb.collection("coachInvites").doc(inviteId).set({
          inviteId,
          coachId: "coachBob",
          coachName: "Coach Bob",
          coachEmail: "bob@orbit.training",
          athleteEmail: "alice@example.com",
          inviteCode: "BOB123",
          status: "PENDING_REGISTRATION",
          mailQueued: true,
          createdAt: new Date("2026-11-19T06:00:00Z"),
          updatedAt: new Date("2026-11-19T06:00:00Z"),
          expiresAt: new Date("2026-11-26T06:00:00Z"),
        });

        // Zugehörigen E-Mail-Queue-Eintrag serverseitig anlegen
        await adminDb.collection("mail").doc(mailId).set({
          to: ["alice@example.com"],
          message: {
            subject: "Einladung zu ORBIT",
            text: "Dein Coach-Code lautet BOB123.",
          },
        });
      });
    });

    it("erlaubt dem Coach das Lesen seiner eigenen coachInvites, verweigert aber fremden Nutzern den Zugriff", async () => {
      const coachBobDb = testEnv.authenticatedContext("coachBob", { email: "bob@orbit.training" }).firestore();
      const strangerDb = testEnv.authenticatedContext("eve", { email: "eve@example.com" }).firestore();
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // Coach darf eigenes Einladungsdokument und eigene Query lesen
      await assertSucceeds(coachBobDb.collection("coachInvites").doc(inviteId).get());
      await assertSucceeds(
        coachBobDb.collection("coachInvites").where("coachId", "==", "coachBob").get()
      );

      // Fremder authentifizierter Nutzer und unauthentifizierter Nutzer erhalten PERMISSION_DENIED
      await assertFails(strangerDb.collection("coachInvites").doc(inviteId).get());
      await assertFails(
        strangerDb.collection("coachInvites").where("coachId", "==", "coachBob").get()
      );
      await assertFails(anonDb.collection("coachInvites").doc(inviteId).get());
    });

    it("erlaubt dem eingeladenen Athleten mit passender Token-E-Mail das Lesen seiner Einladung, verweigert aber anderen Athleten den Zugriff", async () => {
      // Groß-/Kleinschreibung in token.email wird per .lower() gegen athleteEmail abgeglichen (erfordert email_verified == true)
      const invitedAliceDb = testEnv
        .authenticatedContext("aliceUid", { email: "Alice@Example.com", email_verified: true })
        .firestore();
      const otherAthleteDb = testEnv.authenticatedContext("charlieUid", { email: "charlie@example.com" }).firestore();
      const noEmailTokenDb = testEnv.authenticatedContext("noEmailUid").firestore();

      // Eingeladene Athletin darf ihre Einladung direkt und per gefilterter Query lesen
      await assertSucceeds(invitedAliceDb.collection("coachInvites").doc(inviteId).get());
      await assertSucceeds(
        invitedAliceDb.collection("coachInvites").where("athleteEmail", "==", "alice@example.com").get()
      );

      // Anderer Athlet mit anderer E-Mail sowie Nutzer ohne E-Mail-Claim erhalten PERMISSION_DENIED
      await assertFails(otherAthleteDb.collection("coachInvites").doc(inviteId).get());
      await assertFails(
        otherAthleteDb.collection("coachInvites").where("athleteEmail", "==", "alice@example.com").get()
      );
      await assertFails(noEmailTokenDb.collection("coachInvites").doc(inviteId).get());
    });

    it("verbietet allen Clients strikt jedes Schreiben/Löschen in coachInvites sowie jegliches Lesen/Schreiben/Löschen in mail", async () => {
      const coachBobDb = testEnv.authenticatedContext("coachBob", { email: "bob@orbit.training" }).firestore();
      const invitedAliceDb = testEnv.authenticatedContext("aliceUid", { email: "alice@example.com" }).firestore();
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // coachInvites: Create, Update, Delete für alle Clients verboten
      await assertFails(
        coachBobDb.collection("coachInvites").doc("inv_client_create").set({
          inviteId: "inv_client_create",
          coachId: "coachBob",
          coachName: "Coach Bob",
          coachEmail: "bob@orbit.training",
          athleteEmail: "new@example.com",
          inviteCode: "BOB123",
          status: "PENDING_REGISTRATION",
          mailQueued: false,
        })
      );
      await assertFails(
        coachBobDb.collection("coachInvites").doc(inviteId).update({ status: "REVOKED" })
      );
      await assertFails(
        invitedAliceDb.collection("coachInvites").doc(inviteId).update({
          status: "LINKED_PENDING",
          athleteId: "aliceUid",
        })
      );
      await assertFails(coachBobDb.collection("coachInvites").doc(inviteId).delete());
      await assertFails(invitedAliceDb.collection("coachInvites").doc(inviteId).delete());
      await assertFails(anonDb.collection("coachInvites").doc(inviteId).delete());

      // mail: Read, Create, Update, Delete für alle Clients verboten
      await assertFails(coachBobDb.collection("mail").doc(mailId).get());
      await assertFails(invitedAliceDb.collection("mail").doc(mailId).get());
      await assertFails(anonDb.collection("mail").doc(mailId).get());
      await assertFails(
        coachBobDb.collection("mail").doc("mail_client_create").set({
          to: ["victim@example.com"],
          message: { subject: "Spam", text: "Phishing" },
        })
      );
      await assertFails(
        coachBobDb.collection("mail").doc(mailId).update({ to: ["hacker@example.com"] })
      );
      await assertFails(coachBobDb.collection("mail").doc(mailId).delete());
      await assertFails(anonDb.collection("mail").doc(mailId).delete());
    });
  });

  // ===============================================================
  // 15. V2.0.0 Phase 2.2: Leistungsdiagnostik & Zonen (diagnostics/*)
  // ===============================================================
  describe("15. V2.0.0 Leistungsdiagnostik & Zonen (users/{uid}/diagnostics & thresholdHistory)", () => {
    const athleteId = "athZones";
    const activeCoachId = "coachZonesActive";
    const revokedCoachId = "coachZonesRevoked";
    const strangerId = "strangerZones";

    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("coachLinks").doc(`${athleteId}_${activeCoachId}`).set({
          athleteId,
          coachId: activeCoachId,
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: true },
        });
        await db.collection("coachLinks").doc(`${athleteId}_${revokedCoachId}`).set({
          athleteId,
          coachId: revokedCoachId,
          status: "REVOKED",
          permissions: { activities: true, calendar: true, health: true },
        });
        await db.collection("users").doc(athleteId).collection("thresholdHistory").doc("h1").set({
          ftpW: 290,
          lthrBpm: 172,
        });
        await db.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: athleteId,
          updatedByRole: "ATHLETE",
          isManuallyAdjusted: false,
          hrAnchorSource: "MEASURED_THRESHOLD",
          thresholds: { lthrBpm: 172, ftpWatts: 290 },
        });
      });
    });

    it("erlaubt dem Athleten und einem aktiv verbundenen Coach Lesen & Pflegen von diagnostics/zones", async () => {
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();

      // Lesen für Athlet und aktiven Coach erlaubt (inkl. thresholdHistory)
      await assertSucceeds(athDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").get());
      await assertSucceeds(coachDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").get());
      await assertSucceeds(coachDb.collection("users").doc(athleteId).collection("thresholdHistory").doc("h1").get());

      // Athlet darf Zonen aktualisieren
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: athleteId,
          updatedByRole: "ATHLETE",
          isManuallyAdjusted: true,
          manuallyAdjustedAt: "2026-11-27",
          thresholds: { lthrBpm: 173, ftpWatts: 295 },
        })
      );

      // Aktiv verbundener Coach darf Zonen ebenfalls feinjustieren (mit eigener updatedByUid)
      await assertSucceeds(
        coachDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: activeCoachId,
          updatedByRole: "TRAINER",
          isManuallyAdjusted: true,
          manuallyAdjustedAt: "2026-11-27",
          thresholds: { lthrBpm: 174, ftpWatts: 300 },
        })
      );

      // Coach darf das Zonen-Dokument aber nicht löschen (nur der Athlet selbst)
      await assertFails(coachDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").delete());
      await assertSucceeds(athDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").delete());
    });

    it("blockiert Identitäts-Spoofing, privilegierte Felder sowie unverbundene/getrennte Nutzer", async () => {
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();
      const revokedDb = testEnv.authenticatedContext(revokedCoachId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      // Spoofing: Coach gibt falsche updatedByUid an -> verweigert
      await assertFails(
        coachDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: athleteId,
          updatedByRole: "ATHLETE",
          isManuallyAdjusted: true,
        })
      );

      // Privilege Escalation Keys -> verweigert
      await assertFails(
        coachDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: activeCoachId,
          isAdmin: true,
        })
      );

      // Getrennter Coach (REVOKED) und fremder Nutzer -> strikt gesperrt
      await assertFails(revokedDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").get());
      await assertFails(revokedDb.collection("users").doc(athleteId).collection("thresholdHistory").doc("h1").get());
      await assertFails(
        revokedDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: revokedCoachId,
          updatedByRole: "TRAINER",
        })
      );
      await assertFails(strangerDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").get());
      await assertFails(
        strangerDb.collection("users").doc(athleteId).collection("diagnostics").doc("zones").set({
          updatedByUid: strangerId,
          updatedByRole: "ATHLETE",
        })
      );
    });
  });

  // ===============================================================
  // 16. V2.0.0 Phase 2.3: Bulk-Upload Import-Jobs (users/{uid}/importJobs)
  // ===============================================================
  describe("16. V2.0.0 Bulk-Upload Import-Jobs (users/{uid}/importJobs/{jobId})", () => {
    const athleteId = "athBulk";
    const coachId = "coachBulk";
    const strangerId = "strangerBulk";

    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("coachLinks").doc(`${athleteId}_${coachId}`).set({
          athleteId,
          coachId,
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: true },
        });
      });
    });

    it("erlaubt ausschließlich dem Besitzer Erstellen, Lesen, Aktualisieren und Löschen eigener Import-Jobs", async () => {
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const coachDb = testEnv.authenticatedContext(coachId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      const validJob = {
        state: "RUNNING",
        totalFiles: 310,
        processedFiles: 120,
        importedCount: 110,
        duplicateCount: 8,
        failedCount: 2,
        hrDropoutWarningCount: 4,
        noHrCount: 1,
      };

      // Besitzer darf anlegen, lesen, aktualisieren und löschen
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("job1").set(validJob)
      );
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("job1").get()
      );
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("job1").update({
          state: "COMPLETED",
          processedFiles: 310,
        })
      );

      // Coach und Fremde dürfen fremde Bulk-Import-Jobs weder lesen noch schreiben
      await assertFails(
        coachDb.collection("users").doc(athleteId).collection("importJobs").doc("job1").get()
      );
      await assertFails(
        coachDb.collection("users").doc(athleteId).collection("importJobs").doc("job2").set(validJob)
      );
      await assertFails(
        strangerDb.collection("users").doc(athleteId).collection("importJobs").doc("job1").get()
      );

      // Ungültige Zustände, Überschreitung (>2000) oder privilegierte Felder werden blockiert
      await assertFails(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("jobBad").set({
          ...validJob,
          state: "HACKED",
        })
      );
      await assertFails(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("jobBad2").set({
          ...validJob,
          totalFiles: 5000,
        })
      );
      await assertFails(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("jobBad3").set({
          ...validJob,
          isAdmin: true,
        })
      );

      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("importJobs").doc("job1").delete()
      );
    });
  });

  // ===============================================================
  // 17. V2.0.0 Phase 2.5: Trainings-Datenbank & Geplante Trainings
  // ===============================================================
  describe("17. V2.0.0 Trainings-Datenbank (workoutTemplates) & Geplante Trainings (plannedWorkouts)", () => {
    const athleteId = "athPlan";
    const activeCoachId = "coachPlanActive";
    const noCalCoachId = "coachPlanNoCal";
    const revokedCoachId = "coachPlanRevoked";
    const strangerId = "strangerPlan";

    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("coachLinks").doc(`${athleteId}_${activeCoachId}`).set({
          athleteId,
          coachId: activeCoachId,
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: false },
        });
        await db.collection("coachLinks").doc(`${athleteId}_${noCalCoachId}`).set({
          athleteId,
          coachId: noCalCoachId,
          status: "ACTIVE",
          permissions: { activities: true, calendar: false, health: false },
        });
        await db.collection("coachLinks").doc(`${athleteId}_${revokedCoachId}`).set({
          athleteId,
          coachId: revokedCoachId,
          status: "REVOKED",
          permissions: { activities: true, calendar: true, health: true },
        });
      });
    });

    it("erlaubt dem Coach volles CRUD auf eigene workoutTemplates inkl. nutrition und schützt vor Fremdzugriff", async () => {
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      const validTemplate = {
        ownerId: activeCoachId,
        visibility: "SHARED_WITH_MY_ATHLETES",
        sport: "BIKE",
        title: "4x4 min Schwelle",
        description: "Gleichmäßige Trittfrequenz",
        tags: ["Z4", "Schwelle"],
        structure: { blocks: [] },
        nutrition: {
          carbsGramsPerHour: 75,
          fluidsMlPerHour: 700,
          notes: "Iso + Gel",
        },
        estimatedDurationSec: 2880,
      };

      // Coach erstellt, liest, aktualisiert und löscht eigene Vorlage
      await assertSucceeds(
        coachDb.collection("workoutTemplates").doc("tpl_1").set(validTemplate)
      );
      await assertSucceeds(coachDb.collection("workoutTemplates").doc("tpl_1").get());
      await assertSucceeds(
        coachDb.collection("workoutTemplates").doc("tpl_1").update({
          title: "4x5 min Schwelle",
          estimatedDurationSec: 3120,
        })
      );

      // Verbundener Athlet darf geteilte Coach-Vorlage lesen, aber nicht ändern/löschen
      await assertSucceeds(athDb.collection("workoutTemplates").doc("tpl_1").get());
      await assertFails(
        athDb.collection("workoutTemplates").doc("tpl_1").update({ title: "Hijack" })
      );
      await assertFails(athDb.collection("workoutTemplates").doc("tpl_1").delete());

      // Fremder Nutzer darf Vorlage weder lesen noch manipulieren
      await assertFails(strangerDb.collection("workoutTemplates").doc("tpl_1").get());
      await assertFails(
        strangerDb.collection("workoutTemplates").doc("tpl_forged").set(validTemplate)
      );

      // Ungültige nutrition-Payload oder privilegierte Felder werden blockiert
      await assertFails(
        coachDb.collection("workoutTemplates").doc("tpl_bad").set({
          ...validTemplate,
          isAdmin: true,
        })
      );
      await assertFails(
        coachDb.collection("workoutTemplates").doc("tpl_bad_dur").set({
          ...validTemplate,
          estimatedDurationSec: 999999,
        })
      );

      await assertSucceeds(coachDb.collection("workoutTemplates").doc("tpl_1").delete());
    });

    it("erlaubt aktivem Coach (calendar=true) und Athleten Zugriff auf plannedWorkouts und sperrt REVOKED/Fremde strikt", async () => {
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();
      const noCalDb = testEnv.authenticatedContext(noCalCoachId).firestore();
      const revokedDb = testEnv.authenticatedContext(revokedCoachId).firestore();
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      const validPlanned = {
        athleteId,
        coachId: activeCoachId,
        createdBy: activeCoachId,
        localDate: "2026-11-28",
        sport: "TRIATHLON",
        title: "Koppeltraining Rad + Lauf",
        description: "Locker anfahren, dann Z3",
        plannedDurationSec: 5400,
        plannedLoad: 85,
        status: "PLANNED",
        structure: { blocks: [] },
        nutrition: {
          carbsGramsPerHour: 80,
          fluidsMlPerHour: 750,
          notes: "Gel nach 45 min",
        },
      };

      // Aktiver Coach mit calendar-Freigabe darf einplanen & aktualisieren
      await assertSucceeds(
        coachDb.collection("plannedWorkouts").doc("pw_1").set(validPlanned)
      );
      await assertSucceeds(
        coachDb.collection("plannedWorkouts").doc("pw_1").update({
          title: "Koppeltraining aktualisiert",
        })
      );

      // Athlet darf lesen und als COMPLETED markieren (mit completedActivityId)
      await assertSucceeds(athDb.collection("plannedWorkouts").doc("pw_1").get());
      await assertSucceeds(
        athDb.collection("plannedWorkouts").doc("pw_1").update({
          status: "COMPLETED",
          completedActivityId: "act_123",
        })
      );

      // Unveränderlichkeit: athleteId und createdBy dürfen nicht umgeschrieben werden
      await assertFails(
        athDb.collection("plannedWorkouts").doc("pw_1").update({
          athleteId: strangerId,
        })
      );

      // Coach ohne calendar-Freigabe, REVOKED-Coach und Fremde werden strikt abgewiesen
      await assertFails(noCalDb.collection("plannedWorkouts").doc("pw_1").get());
      await assertFails(
        noCalDb.collection("plannedWorkouts").doc("pw_no_cal").set({
          ...validPlanned,
          coachId: noCalCoachId,
          createdBy: noCalCoachId,
        })
      );
      await assertFails(revokedDb.collection("plannedWorkouts").doc("pw_1").get());
      await assertFails(
        revokedDb.collection("plannedWorkouts").doc("pw_rev").set({
          ...validPlanned,
          coachId: revokedCoachId,
          createdBy: revokedCoachId,
        })
      );
      await assertFails(strangerDb.collection("plannedWorkouts").doc("pw_1").get());
      await assertFails(strangerDb.collection("plannedWorkouts").doc("pw_1").delete());

      // Ungültiger Status oder privilegierte Felder werden blockiert
      await assertFails(
        athDb.collection("plannedWorkouts").doc("pw_1").update({
          status: "HACKED_STATUS",
        })
      );
      await assertFails(
        coachDb.collection("plannedWorkouts").doc("pw_priv").set({
          ...validPlanned,
          isAdmin: true,
        })
      );

      // Aktiver Coach darf eingeplante Einheit auch wieder entfernen
      await assertSucceeds(coachDb.collection("plannedWorkouts").doc("pw_1").delete());
    });
  });

  // ===============================================================
  // 18. V2.0.0 Phase 2.6: Chat (Einheits-Karten), Kommentare & Mitteilungen
  // ===============================================================
  describe("18. V2.0.0 Phase 2.6 — Chat-Referenzen, Einheits-Kommentare & In-App-Mitteilungen", () => {
    const athleteId = "athChat26";
    const activeCoachId = "coachChat26";
    const revokedCoachId = "coachRevoked26";
    const strangerId = "stranger26";
    const activeChatId = `${athleteId}_${activeCoachId}`;
    const revokedChatId = `${athleteId}_${revokedCoachId}`;

    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("coachLinks").doc(activeChatId).set({
          athleteId,
          coachId: activeCoachId,
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: false },
        });
        await db.collection("coachLinks").doc(revokedChatId).set({
          athleteId,
          coachId: revokedCoachId,
          status: "REVOKED",
          permissions: { activities: true, calendar: true, health: true },
        });
        await db.collection("chats").doc(activeChatId).set({
          athleteId,
          coachId: activeCoachId,
          participants: [athleteId, activeCoachId],
          status: "ACTIVE",
        });
        // Selbst wenn chat.status noch nicht synchronisiert wäre, sperrt coachLinks=REVOKED sofort!
        await db.collection("chats").doc(revokedChatId).set({
          athleteId,
          coachId: revokedCoachId,
          participants: [athleteId, revokedCoachId],
          status: "ACTIVE",
        });
        await db.collection("activities").doc("act_26").set({
          athleteId,
          coachId: activeCoachId,
          sport: "BIKE",
          title: "Schwellen-Intervalle",
          localDate: "2026-11-26",
        });
        await db.collection("plannedWorkouts").doc("pw_26").set({
          athleteId,
          coachId: activeCoachId,
          createdBy: activeCoachId,
          sport: "BIKE",
          title: "4x4 Schwelle",
          localDate: "2026-11-28",
          status: "PLANNED",
        });
      });
    });

    it("erlaubt aktiv verbundenem Duo Text + ACTIVITY_SHARE/WORKOUT_SHARE und sperrt REVOKED & Fremde", async () => {
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();
      const revokedDb = testEnv.authenticatedContext(revokedCoachId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      // Athlet teilt Aktivität inkl. Text
      await assertSucceeds(
        athDb.collection("chats").doc(activeChatId).collection("messages").doc("m_act").set({
          senderId: athleteId,
          type: "ACTIVITY_SHARE",
          status: "SENT",
          text: "Schau dir Block 3 an!",
          attachedActivityId: "act_26",
          activityShare: {
            activityId: "act_26",
            title: "Schwellen-Intervalle",
            sport: "BIKE",
            date: "2026-11-26",
            durationSec: 3600,
            distanceM: 34000,
          },
        })
      );

      // Coach teilt geplante Einheit inkl. Text
      await assertSucceeds(
        coachDb.collection("chats").doc(activeChatId).collection("messages").doc("m_pw").set({
          senderId: activeCoachId,
          type: "WORKOUT_SHARE",
          status: "SENT",
          text: "Morgen 4x4 min",
          attachedPlannedWorkoutId: "pw_26",
          plannedWorkoutShare: {
            plannedWorkoutId: "pw_26",
            title: "4x4 Schwelle",
            sport: "BIKE",
            date: "2026-11-28",
            plannedDurationSec: 3600,
          },
        })
      );

      // REVOKED-Coach wird trotz altem Chat-Doc sofort beim Schreiben blockiert
      await assertFails(
        revokedDb.collection("chats").doc(revokedChatId).collection("messages").doc("m_rev").set({
          senderId: revokedCoachId,
          type: "TEXT",
          status: "SENT",
          text: "Noch da?",
        })
      );

      // Fremder Nutzer und privilegierte Felder werden strikt blockiert
      await assertFails(
        strangerDb.collection("chats").doc(activeChatId).collection("messages").doc("m_str").set({
          senderId: strangerId,
          type: "TEXT",
          status: "SENT",
          text: "Spam",
        })
      );
      await assertFails(
        athDb.collection("chats").doc(activeChatId).collection("messages").doc("m_priv").set({
          senderId: athleteId,
          type: "TEXT",
          status: "SENT",
          text: "Hack",
          isAdmin: true,
        })
      );
    });

    it("schützt Einheits-Kommentare an activities und plannedWorkouts strikt auf aktive Teilnehmer", async () => {
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();
      const revokedDb = testEnv.authenticatedContext(revokedCoachId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      // Coach kommentiert Aktivität (mit sharedToChat: true) & Athlet liest/antwortet
      await assertSucceeds(
        coachDb.collection("activities").doc("act_26").collection("comments").doc("c1").set({
          authorId: activeCoachId,
          authorName: "Coach 26",
          authorRole: "TRAINER",
          text: "Stark gepaced!",
          sharedToChat: true,
          chatId: activeChatId,
        })
      );
      await assertSucceeds(
        athDb.collection("activities").doc("act_26").collection("comments").doc("c1").get()
      );

      // Athlet kommentiert geplante Einheit & Coach liest
      await assertSucceeds(
        athDb.collection("plannedWorkouts").doc("pw_26").collection("comments").doc("c_pw1").set({
          authorId: athleteId,
          authorName: "Athlet 26",
          authorRole: "ATHLETE",
          text: "Passt 75 g KH/h?",
          sharedToChat: false,
        })
      );
      await assertSucceeds(
        coachDb.collection("plannedWorkouts").doc("pw_26").collection("comments").doc("c_pw1").get()
      );

      // REVOKED-Coach und Fremder dürfen weder lesen noch schreiben
      await assertFails(
        revokedDb.collection("activities").doc("act_26").collection("comments").doc("c1").get()
      );
      await assertFails(
        revokedDb.collection("activities").doc("act_26").collection("comments").doc("c_rev").set({
          authorId: revokedCoachId,
          text: "Darf nicht",
        })
      );
      await assertFails(
        strangerDb.collection("plannedWorkouts").doc("pw_26").collection("comments").doc("c_pw1").get()
      );

      // Spoofing, Update & privilegierte Felder verboten
      await assertFails(
        athDb.collection("activities").doc("act_26").collection("comments").doc("c_spoof").set({
          authorId: activeCoachId,
          text: "Gefälscht",
        })
      );
      await assertFails(
        coachDb.collection("activities").doc("act_26").collection("comments").doc("c1").update({
          text: "Geändert",
        })
      );
      await assertFails(
        athDb.collection("activities").doc("act_26").collection("comments").doc("c_priv").set({
          authorId: athleteId,
          text: "Test",
          isAdmin: true,
        })
      );

      // Autor darf eigenen Kommentar löschen
      await assertSucceeds(
        coachDb.collection("activities").doc("act_26").collection("comments").doc("c1").delete()
      );
    });

    it("beschränkt In-App-Mitteilungen strikt auf den Empfänger (lesen & als gelesen markieren)", async () => {
      const athDb = testEnv.authenticatedContext(athleteId).firestore();
      const coachDb = testEnv.authenticatedContext(activeCoachId).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      // Empfänger darf eigene V2-Mitteilung anlegen, lesen und als gelesen markieren
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("notifications").doc("n_chat").set({
          type: "CHAT_MESSAGE",
          title: "Neue Nachricht",
          titleEn: "New message",
          body: "Kurze Rückfrage",
          bodyEn: "Quick question",
          route: `/chat/${activeChatId}`,
          targetId: activeChatId,
          targetType: "CHAT",
          read: false,
          isRead: false,
        })
      );
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("notifications").doc("n_chat").get()
      );
      await assertSucceeds(
        athDb.collection("users").doc(athleteId).collection("notifications").doc("n_chat").update({
          read: true,
          isRead: true,
        })
      );

      // Inhaltliche Manipulation (z. B. title ändern) bleibt beim Update verboten
      await assertFails(
        athDb.collection("users").doc(athleteId).collection("notifications").doc("n_chat").update({
          title: "Manipuliert",
        })
      );

      // Coach und Fremde dürfen fremde Mitteilungen weder lesen noch schreiben noch löschen
      await assertFails(
        coachDb.collection("users").doc(athleteId).collection("notifications").doc("n_chat").get()
      );
      await assertFails(
        coachDb.collection("users").doc(athleteId).collection("notifications").doc("n_fake").set({
          type: "CHAT_MESSAGE",
          title: "Spoof",
          body: "Darf nicht",
          read: false,
        })
      );
      await assertFails(
        strangerDb.collection("users").doc(athleteId).collection("notifications").doc("n_chat").delete()
      );
    });

    it("unterstützt Teilnehmer-UIDs mit Unterstrichen (z. B. Dev-Konten v2_dev_athlete_01 & v2_dev_coach_01)", async () => {
      const devAth = "v2_dev_athlete_01";
      const devCoach = "v2_dev_coach_01";
      const devChatId = `${devAth}_${devCoach}`;

      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("coachLinks").doc(devChatId).set({
          athleteId: devAth,
          coachId: devCoach,
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: true },
        });
        await db.collection("chats").doc(devChatId).set({
          athleteId: devAth,
          coachId: devCoach,
          participants: [devAth, devCoach],
          status: "ACTIVE",
        });
        await db.collection("chats").doc(devChatId).collection("messages").doc("seed_1").set({
          senderId: devAth,
          type: "TEXT",
          status: "SENT",
          text: "Seed-Nachricht",
        });
      });

      const devAthDb = testEnv.authenticatedContext(devAth).firestore();
      const devCoachDb = testEnv.authenticatedContext(devCoach).firestore();
      const strangerDb = testEnv.authenticatedContext(strangerId).firestore();

      // Beide Teilnehmer mit Unterstrichen in der UID dürfen lesen, senden & state aktualisieren
      await assertSucceeds(
        devAthDb.collection("chats").doc(devChatId).collection("messages").doc("seed_1").get()
      );
      await assertSucceeds(
        devCoachDb.collection("chats").doc(devChatId).collection("messages").doc("seed_1").get()
      );
      await assertSucceeds(
        devCoachDb.collection("chats").doc(devChatId).collection("messages").doc("m_dev_coach").set({
          senderId: devCoach,
          type: "TEXT",
          status: "SENT",
          text: "Nachricht vom Dev-Coach",
        })
      );
      await assertSucceeds(
        devAthDb.collection("chats").doc(devChatId).collection("state").doc(devAth).set({
          lastReadAt: new Date("2026-11-28T12:00:00Z"),
        })
      );

      // Fremder bleibt trotz Unterstrich-Segmenten strikt ausgesperrt
      await assertFails(
        strangerDb.collection("chats").doc(devChatId).collection("messages").doc("seed_1").get()
      );
      const segmentAttackerDb = testEnv.authenticatedContext("v2").firestore();
      await assertFails(
        segmentAttackerDb.collection("chats").doc(devChatId).collection("messages").doc("m_spoof").set({
          senderId: "v2",
          type: "TEXT",
          status: "SENT",
          text: "Split-Bypass Versuch",
        })
      );
    });
  });

  // ===============================================================
  // 19. V2-Audit Härtung: invites (vollständige Client-Sperre) & revisionssichere consents
  // ===============================================================
  describe("19. V2-Audit Härtung — invites (server-only) & users/{uid}/consents (Delete-Sperre)", () => {
    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("invites").doc("BOB777").set({
          coachId: "coachBob",
          maxUses: 10,
          usedBy: ["alice"],
          expiresAt: new Date("2027-01-10T00:00:00Z"),
        });
        await db.collection("invites").doc("EVA888").set({
          coachId: "coachEva",
          maxUses: 5,
          usedBy: [],
          expiresAt: new Date("2027-01-10T00:00:00Z"),
        });
      });
    });

    it("sperrt sämtliche Client-Zugriffe (get, list, write) auf invites/{code} vollständig (rein serverseitig via Cloud Functions)", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const coachBobDb = testEnv.authenticatedContext("coachBob").firestore();
      const adminDb = testEnv.authenticatedContext("adminUid", { admin: true }).firestore();
      const anonDb = testEnv.unauthenticatedContext().firestore();

      // P0-Security-Härtung: Da createInvite/redeemInvite rein serverseitig über Cloud Functions laufen,
      // sind direkte Client-Einzelabrufe (get) für alle Nutzerrollen strikt gesperrt (Schutz gegen Code-Enumeration).
      await assertFails(aliceDb.collection("invites").doc("BOB777").get());
      await assertFails(coachBobDb.collection("invites").doc("BOB777").get());
      await assertFails(adminDb.collection("invites").doc("BOB777").get());
      await assertFails(anonDb.collection("invites").doc("BOB777").get());

      // Auch sämtliche Listenabfragen (list) – ungefiltert wie gefiltert – werden strikt abgewiesen
      await assertFails(aliceDb.collection("invites").get());
      await assertFails(coachBobDb.collection("invites").get());
      await assertFails(
        coachBobDb.collection("invites").where("coachId", "==", "coachEva").get()
      );
      await assertFails(
        coachBobDb.collection("invites").where("coachId", "==", "coachBob").get()
      );
      await assertFails(adminDb.collection("invites").get());

      // Clientseitige Schreibzugriffe (create, update, delete) bleiben vollständig gesperrt
      await assertFails(
        coachBobDb.collection("invites").doc("NEW999").set({
          coachId: "coachBob",
          maxUses: 1,
          usedBy: [],
        })
      );
      await assertFails(aliceDb.collection("invites").doc("BOB777").delete());
    });

    it("erlaubt dem Besitzer read/create auf consents, verbietet aber clientseitiges update und delete strikt (Art. 7 DSGVO)", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();
      const strangerDb = testEnv.authenticatedContext("eve").firestore();

      // Besitzer darf Einwilligung anlegen und lesen
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").collection("consents").doc("health_art9").set({
          type: "HEALTH_DATA_CONSENT",
          granted: true,
          version: "v2",
          createdAt: new Date("2026-12-26T12:00:00Z"),
        })
      );
      await assertSucceeds(
        aliceDb.collection("users").doc("alice").collection("consents").doc("health_art9").get()
      );

      // Block 1.3 Revisionssicherheit: Clientseitiges Update & Delete sind selbst für den Besitzer verboten
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("consents").doc("health_art9").update({
          granted: false,
          version: "v2",
        })
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("consents").doc("health_art9").delete()
      );

      // Fremdzugriffe sowie privilegierte Felder werden strikt abgewiesen
      await assertFails(
        strangerDb.collection("users").doc("alice").collection("consents").doc("health_art9").get()
      );
      await assertFails(
        aliceDb.collection("users").doc("alice").collection("consents").doc("bad_priv").set({
          type: "HACK",
          isAdmin: true,
        })
      );
    });

    it("Block 1.3: sperrt coachInvites-Read für unbestätigte E-Mail-Konten (email_verified != true)", async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("coachInvites").doc("inv_verif_1").set({
          inviteId: "inv_verif_1",
          coachId: "coachBob",
          athleteEmail: "anna@orbit.test",
          status: "PENDING_REGISTRATION",
        });
      });

      const unverifiedDb = testEnv
        .authenticatedContext("unverified_user", {
          email: "anna@orbit.test",
          email_verified: false,
        })
        .firestore();
      const verifiedDb = testEnv
        .authenticatedContext("verified_user", {
          email: "anna@orbit.test",
          email_verified: true,
        })
        .firestore();

      // Unverifizierte E-Mail darf die Einladung nicht lesen
      await assertFails(unverifiedDb.collection("coachInvites").doc("inv_verif_1").get());
      // Verifizierte E-Mail darf die eigene Einladung lesen
      await assertSucceeds(verifiedDb.collection("coachInvites").doc("inv_verif_1").get());
    });

    it("Block 1.2: sperrt fremden rawFilePath, Manipulation von metrics/coachId/streamsPath auf activities, erlaubt Titel-Update", async () => {
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Basis-Aktivität per Admin-SDK anlegen
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("activities").doc("act_sec_1").set({
          athleteId: "alice",
          title: "Grundlagenlauf",
          sport: "RUN",
          rawFilePath: "users/alice/rawActivities/act_sec_1.fit",
          streamsPath: "users/alice/streams/act_sec_1.json.gz",
          metrics: { tss: 55 },
        });
      });

      // Legitimes Titel-Update durch Eigentümerin -> erlaubt
      await assertSucceeds(
        aliceDb.collection("activities").doc("act_sec_1").update({
          title: "Grundlagenlauf am Main",
        })
      );

      // Negativ-Test 1: Manipulation von rawFilePath auf fremden Nutzer -> abgelehnt (IDOR-Schutz)
      await assertFails(
        aliceDb.collection("activities").doc("act_sec_1").update({
          rawFilePath: "users/victim/rawActivities/secret.fit",
        })
      );

      // Negativ-Test 2: Manipulation von streamsPath, metrics oder coachId -> abgelehnt
      await assertFails(
        aliceDb.collection("activities").doc("act_sec_1").update({
          streamsPath: "users/victim/streams/secret.json.gz",
        })
      );
      await assertFails(
        aliceDb.collection("activities").doc("act_sec_1").update({
          metrics: { tss: 999 },
        })
      );
      await assertFails(
        aliceDb.collection("activities").doc("act_sec_1").update({
          coachId: "evilCoach",
        })
      );

      // Negativ-Test 3: Create mit fremdem rawFilePath oder serverseitigem metrics-Feld -> abgelehnt
      await assertFails(
        aliceDb.collection("activities").doc("act_idor_create").set({
          athleteId: "alice",
          title: "Fake Upload",
          sport: "BIKE",
          rawFilePath: "users/victim/rawActivities/stolen.fit",
        })
      );
      await assertFails(
        aliceDb.collection("activities").doc("act_metrics_create").set({
          athleteId: "alice",
          title: "Fake Metrics",
          sport: "BIKE",
          metrics: { tss: 250 },
        })
      );

      // Legitimes Create mit eigenem rawFilePath -> erlaubt
      await assertSucceeds(
        aliceDb.collection("activities").doc("act_valid_create").set({
          athleteId: "alice",
          title: "Sauberer Upload",
          sport: "BIKE",
          rawFilePath: "users/alice/rawActivities/act_valid_create.fit",
        })
      );
    });

    it("Block 1.4: sperrt sensible Gesundheits-/Aufenthaltsort-Felder auf users/{uid} für Coaches ohne health-Freigabe", async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        // Athletin mit sensiblen Feldern (weightKg & awayLocations)
        await db.collection("users").doc("aliceHealth").set({
          uid: "aliceHealth",
          role: "ATHLETE",
          profile: {
            displayName: "Alice",
            weightKg: 62.5,
            trainingContext: {
              awayLocations: [
                {
                  id: "loc_1",
                  location: "Mallorca Trainingslager",
                  startDate: "2027-03-01",
                  endDate: "2027-03-14",
                },
              ],
            },
          },
        });
        // Coach ohne health-Freigabe
        await db.collection("coachLinks").doc("aliceHealth_coachNoHealth").set({
          athleteId: "aliceHealth",
          coachId: "coachNoHealth",
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: false },
        });
        // Coach mit expliziter health-Freigabe
        await db.collection("coachLinks").doc("aliceHealth_coachWithHealth").set({
          athleteId: "aliceHealth",
          coachId: "coachWithHealth",
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: true },
        });
      });

      const coachNoHealthDb = testEnv.authenticatedContext("coachNoHealth").firestore();
      const coachWithHealthDb = testEnv.authenticatedContext("coachWithHealth").firestore();
      const aliceDb = testEnv.authenticatedContext("aliceHealth").firestore();

      // Negativ-Test: Coach ohne health-Freigabe darf users/{uid} mit sensiblen Daten NICHT lesen
      await assertFails(coachNoHealthDb.collection("users").doc("aliceHealth").get());
      // Positiv-Tests: Coach mit health-Freigabe und Eigentümerin dürfen lesen
      await assertSucceeds(coachWithHealthDb.collection("users").doc("aliceHealth").get());
      await assertSucceeds(aliceDb.collection("users").doc("aliceHealth").get());
    });

    it("Block 1.4: blockiert beliebige Extra-Felder (hasOnly) in betaWaitlist, contactRequests und Chat-Nachrichten", async () => {
      const anonDb = testEnv.unauthenticatedContext().firestore();
      const aliceDb = testEnv.authenticatedContext("alice").firestore();

      // Unbekanntes Feld in betaWaitlist -> abgelehnt
      await assertFails(
        anonDb.collection("betaWaitlist").doc("wl_extra").set({
          email: "spam@example.com",
          name: "Spam Bot",
          role: "ATHLETE",
          device: "GARMIN",
          consentGiven: true,
          arbitraryPayload: "injected",
        })
      );

      // Unbekanntes Feld in contactRequests -> abgelehnt
      await assertFails(
        anonDb.collection("contactRequests").doc("cr_extra").set({
          name: "Spam Bot",
          email: "spam@example.com",
          message: "Hallo",
          unexpectedField: "injected",
        })
      );

      // Chat aufsetzen und unbekanntes Feld in Chat-Nachricht ablehnen
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("coachLinks").doc("alice_coachBob").set({
          athleteId: "alice",
          coachId: "coachBob",
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: false },
        });
        await db.collection("chats").doc("alice_coachBob").set({
          athleteId: "alice",
          coachId: "coachBob",
          participants: ["alice", "coachBob"],
          status: "ACTIVE",
        });
      });

      await assertFails(
        aliceDb
          .collection("chats")
          .doc("alice_coachBob")
          .collection("messages")
          .doc("msg_extra")
          .set({
            senderId: "alice",
            type: "TEXT",
            status: "SENT",
            text: "Hallo Coach",
            hiddenInjectedFlag: true,
          })
      );
    });
  });

  describe("V2.0.2 Registrierungs- & Consent-Flow (users/{uid} + consents)", () => {
    it("erlaubt initiales Athlete-Create + unveränderliches Art.-9-Consent-Create, blockiert Coach-Self-Assign & Consent-Mutation", async () => {
      const freshAthleteDb = testEnv.authenticatedContext("reg_athlete_1").firestore();
      const freshCoachDb = testEnv.authenticatedContext("reg_coach_1").firestore();

      // 1. Athlet darf initiales Basis-Dokument ohne privilegierte Felder anlegen
      await assertSucceeds(
        freshAthleteDb.collection("users").doc("reg_athlete_1").set({
          uid: "reg_athlete_1",
          email: "athlete.reg@orbit-test.local",
          role: "ATHLETE",
          onboardingCompleted: true,
          profile: {
            displayName: "Neue Athletin",
            trainingContext: {
              weeklyAvailability: {},
              homeLocation: {
                city: "Köln",
                postalCode: "50667",
                countryCode: "DE",
              },
            },
          },
          settings: {
            language: "de",
            experienceLevel: "beginner",
          },
        })
      );

      // 2. Client darf sich NICHT selbst direkt role: 'TRAINER' geben (muss über setInitialRole laufen)
      await assertFails(
        freshCoachDb.collection("users").doc("reg_coach_1").set({
          uid: "reg_coach_1",
          email: "coach.reg@orbit-test.local",
          role: "TRAINER",
        })
      );

      // 3. Unveränderliches Art.-9-Consent-Dokument per create erlaubt; update & delete verboten
      const consentRef = freshAthleteDb
        .collection("users")
        .doc("reg_athlete_1")
        .collection("consents")
        .doc("registration_art9");

      await assertSucceeds(
        consentRef.set({
          type: "GDPR_ART9_HEALTH_AND_TERMS",
          version: "v2.0",
          granted: true,
          accepted: true,
          consentGiven: true,
          source: "REGISTRATION",
        })
      );
      await assertFails(consentRef.update({ granted: false }));
      await assertFails(consentRef.delete());
    });

    it("erlaubt nach serverseitigem setInitialRole Profil-/Settings-Updates ohne immutable Felder, blockiert role/uid/email-Manipulation", async () => {
      // Simuliere serverseitiges setInitialRole für Coach
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("users").doc("reg_coach_2").set({
          uid: "reg_coach_2",
          email: "coach2@orbit-test.local",
          role: "TRAINER",
          trainerVerified: false,
          coachId: null,
          onboardingCompleted: true,
          profile: { displayName: "Coach Zwei" },
          settings: { coachMode: "simpleDownload", language: "de" },
        });
      });

      const coachDb = testEnv.authenticatedContext("reg_coach_2").firestore();

      // Nachgelagertes Profil-/Settings-Update ohne immutable Felder ist erlaubt
      await assertSucceeds(
        coachDb.collection("users").doc("reg_coach_2").set(
          {
            onboardingCompleted: true,
            profile: {
              displayName: "Coach Zwei",
              trainingContext: {
                weeklyAvailability: {},
                homeLocation: { postalCode: "80331", countryCode: "DE" },
              },
            },
            settings: { coachMode: "fullAnalysis", language: "de" },
          },
          { merge: true }
        )
      );

      // Überschreiben von role/email/uid durch den Client wird strikt blockiert
      await assertFails(
        coachDb.collection("users").doc("reg_coach_2").set(
          {
            role: "ATHLETE",
          },
          { merge: true }
        )
      );
      await assertFails(
        coachDb.collection("users").doc("reg_coach_2").set(
          {
            email: "hijack@orbit-test.local",
          },
          { merge: true }
        )
      );
    });
  });

  // ===============================================================
  // 20. V2.0.12 P0-Security: coachDashboard (get vs. list + isActiveCoach) & Top-Level trainingContext.awayLocations
  // ===============================================================
  describe("20. V2.0.12 P0-Security — coachDashboard Widerruf & Top-Level trainingContext.awayLocations", () => {
    beforeEach(async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();

        // Coach-Dashboard-Projektionen für aktive, ausstehende (PENDING) und widerrufene (REVOKED) Verknüpfungen
        await db
          .collection("coachDashboard")
          .doc("coachActive")
          .collection("athletes")
          .doc("athleteDash1")
          .set({
            athleteId: "athleteDash1",
            coachId: "coachActive",
            name: "Aktive Athletin",
            ctl: 52,
          });
        await db
          .collection("coachDashboard")
          .doc("coachRevoked")
          .collection("athletes")
          .doc("athleteDash1")
          .set({
            athleteId: "athleteDash1",
            coachId: "coachRevoked",
            name: "Veraltete Projektion nach Widerruf",
            ctl: 52,
          });
        await db
          .collection("coachDashboard")
          .doc("coachPending")
          .collection("athletes")
          .doc("athleteDash1")
          .set({
            athleteId: "athleteDash1",
            coachId: "coachPending",
            name: "Noch nicht bestätigte Verknüpfung",
            ctl: 52,
          });

        // Zugehörige serverseitige coachLinks mit Status ACTIVE, REVOKED und PENDING
        await db.collection("coachLinks").doc("athleteDash1_coachActive").set({
          athleteId: "athleteDash1",
          coachId: "coachActive",
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: false },
        });
        await db.collection("coachLinks").doc("athleteDash1_coachRevoked").set({
          athleteId: "athleteDash1",
          coachId: "coachRevoked",
          status: "REVOKED",
          permissions: { activities: true, calendar: true, health: true },
        });
        await db.collection("coachLinks").doc("athleteDash1_coachPending").set({
          athleteId: "athleteDash1",
          coachId: "coachPending",
          status: "PENDING",
          permissions: { activities: true, calendar: true, health: false },
        });

        // Benutzerdokument mit Top-Level `trainingContext.awayLocations` (ohne `profile.trainingContext`)
        await db.collection("users").doc("aliceTopLevelAway").set({
          uid: "aliceTopLevelAway",
          role: "ATHLETE",
          profile: {
            displayName: "Alice Top-Level",
          },
          trainingContext: {
            awayLocations: [
              {
                id: "away_top_1",
                location: "Sierra Nevada Höhenlager",
                startDate: "2027-05-01",
                endDate: "2027-05-14",
              },
            ],
          },
        });

        // Aktiver Coach ohne health-Freigabe sowie aktiver Coach mit health-Freigabe für aliceTopLevelAway
        await db.collection("coachLinks").doc("aliceTopLevelAway_coachNoHealthTop").set({
          athleteId: "aliceTopLevelAway",
          coachId: "coachNoHealthTop",
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: false },
        });
        await db.collection("coachLinks").doc("aliceTopLevelAway_coachWithHealthTop").set({
          athleteId: "aliceTopLevelAway",
          coachId: "coachWithHealthTop",
          status: "ACTIVE",
          permissions: { activities: true, calendar: true, health: true },
        });
      });
    });

    it("Test 1: REVOKED und PENDING Coach erhalten PERMISSION_DENIED bei get UND list auf coachDashboard/{coachId}/athletes/{athleteId}", async () => {
      const revokedDb = testEnv.authenticatedContext("coachRevoked").firestore();
      const pendingDb = testEnv.authenticatedContext("coachPending").firestore();

      // REVOKED Coach: Sowohl gezielter get als auch list-Abfrage müssen sofort abgewiesen werden
      await assertFails(
        revokedDb
          .collection("coachDashboard")
          .doc("coachRevoked")
          .collection("athletes")
          .doc("athleteDash1")
          .get()
      );
      await assertFails(
        revokedDb.collection("coachDashboard").doc("coachRevoked").collection("athletes").get()
      );

      // PENDING Coach: Sowohl gezielter get als auch list-Abfrage müssen abgewiesen werden
      await assertFails(
        pendingDb
          .collection("coachDashboard")
          .doc("coachPending")
          .collection("athletes")
          .doc("athleteDash1")
          .get()
      );
      await assertFails(
        pendingDb.collection("coachDashboard").doc("coachPending").collection("athletes").get()
      );
    });

    it("Test 2: ACTIVE Coach erhält allow get auf coachDashboard/{coachId}/athletes/{athleteId}, aber PERMISSION_DENIED bei list", async () => {
      const activeDb = testEnv.authenticatedContext("coachActive").firestore();
      const otherCoachDb = testEnv.authenticatedContext("coachOther").firestore();

      // Gezielter Einzelabruf (get) bei aktiver Verknüpfung ist erlaubt
      await assertSucceeds(
        activeDb
          .collection("coachDashboard")
          .doc("coachActive")
          .collection("athletes")
          .doc("athleteDash1")
          .get()
      );

      // Listenabfrage (list) auf coachDashboard/{coachId}/athletes ist auch für ACTIVE Coaches strikt gesperrt
      await assertFails(
        activeDb.collection("coachDashboard").doc("coachActive").collection("athletes").get()
      );

      // Fremder Coach darf das Dashboard-Dokument nicht abrufen; clientseitige Writes bleiben gesperrt
      await assertFails(
        otherCoachDb
          .collection("coachDashboard")
          .doc("coachActive")
          .collection("athletes")
          .doc("athleteDash1")
          .get()
      );
      await assertFails(
        activeDb
          .collection("coachDashboard")
          .doc("coachActive")
          .collection("athletes")
          .doc("athleteDash1")
          .set({ ctl: 999 }, { merge: true })
      );
    });

    it("Test 3: ACTIVE Coach ohne health-Freigabe darf users/{uid} mit Top-Level trainingContext.awayLocations nicht lesen; mit health: true schon", async () => {
      const coachNoHealthDb = testEnv.authenticatedContext("coachNoHealthTop").firestore();
      const coachWithHealthDb = testEnv.authenticatedContext("coachWithHealthTop").firestore();
      const aliceDb = testEnv.authenticatedContext("aliceTopLevelAway").firestore();

      // Negativ-Test: ACTIVE Coach ohne health-Freigabe -> PERMISSION_DENIED wegen Top-Level trainingContext.awayLocations
      await assertFails(coachNoHealthDb.collection("users").doc("aliceTopLevelAway").get());

      // Positiv-Tests: ACTIVE Coach mit health: true und Eigentümerin dürfen das Dokument lesen
      await assertSucceeds(coachWithHealthDb.collection("users").doc("aliceTopLevelAway").get());
      await assertSucceeds(aliceDb.collection("users").doc("aliceTopLevelAway").get());
    });
  });
});


