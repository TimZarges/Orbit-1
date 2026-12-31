import * as admin from "firebase-admin";
import { onDocumentWritten } from "firebase-functions/v2/firestore";

/**
 * Schnittstelle für ein aggregiertes Athleten-Dokument im Trainer-Dashboard.
 * Pfad: `coachDashboard/{coachId}/athletes/{athleteId}`
 */
export interface CoachDashboardAthlete {
  athleteId: string;
  coachId: string;
  name: string;
  avatarUrl: string | null;
  sport: string;
  formStatus: "wellLoaded" | "optimal" | "caution" | "fresh" | "building";
  ctl: number;
  atl: number;
  tsb: number;
  compliance7d: number;
  actualLoad7d: number;
  plannedLoad7d: number;
  unreadMessagesCount: number;
  pendingProposalsCount: number;
  latestActivity: {
    date: string;
    title: string;
    sport: string;
    load: number;
    distanceM?: number;
  } | null;
  raceGoal: {
    title: string;
    date: string;
    distance?: string;
    daysRemaining: number;
  } | null;
  alert: "NO_ACTIVITY_7D" | "LOAD_SPIKE" | null;
  updatedAt: admin.firestore.FieldValue;
}

/**
 * Berechnet den FormStatus exakt nach derselben relativen `FormCalculator`-Logik (`TSB / CTL`)
 * wie im Athleten-Screen (`lib/features/analysis/domain/form_calculator.dart`):
 * - `CTL < 10.0` -> `building` (`lowBaseline`)
 * - `TSB / CTL < -0.30` -> `caution` (`veryTired`)
 * - `TSB / CTL < -0.10` -> `wellLoaded` (`wellLoaded`)
 * - `TSB / CTL <= 0.15` -> `optimal` (`balanced`)
 * - `TSB / CTL > 0.15` -> `fresh` (`fresh`)
 */
export function determineFormStatus(
  ctl: number,
  tsb: number
): "wellLoaded" | "optimal" | "caution" | "fresh" | "building" {
  if (ctl < 10.0) return "building";
  const ratio = tsb / ctl;
  if (ratio < -0.30) return "caution";
  if (ratio < -0.10) return "wellLoaded";
  if (ratio <= 0.15) return "optimal";
  return "fresh";
}

/**
 * Berechnet und synchronisiert ein einzelnes Athleten-Dashboard-Dokument für einen Coach.
 */
export async function syncCoachDashboardAthlete(coachId: string, athleteId: string): Promise<void> {
  const db = admin.firestore();

  // 1. Prüfe, ob die Verknüpfung aktiv ist und ermittle granulare Freigaben (DSGVO)
  const linkDoc = await db.collection("coachLinks").doc(`${athleteId}_${coachId}`).get();
  const linkData = linkDoc.data();
  if (!linkDoc.exists || linkData?.status !== "ACTIVE") {
    // Wenn nicht aktiv, entferne aus dem Dashboard
    await db.collection("coachDashboard").doc(coachId).collection("athletes").doc(athleteId).delete();
    return;
  }

  // Granulare Berechtigungen aus der aktiven Trainer-Verknüpfung auslesen.
  // Ohne explizites `true` werden die zugehörigen Kennzahlen strikt unterdrückt.
  const permissions = (linkData?.permissions ?? {}) as Record<string, unknown>;
  const canViewActivities = permissions.activities === true;
  const canViewCalendar = permissions.calendar === true;

  // 2. Athleten-Profil laden (unterstützt displayName, firstName/lastName sowie Legacy name)
  const userDoc = await db.collection("users").doc(athleteId).get();
  const userData = userDoc.data() || {};
  const profile = userData.profile || {};
  const fullName = [profile.firstName, profile.lastName].filter(Boolean).join(" ").trim();
  const athleteName =
    profile.displayName || fullName || profile.name || userData.email || "Athlet";
  const avatarUrl = profile.avatarUrl || profile.photoUrl || profile.photoURL || null;
  const primarySport = profile.primarySport || "TRIATHLON";

  // Wettkampfziel nur bei bestehender Kalender-Freigabe ins Coach-Dashboard projizieren
  let raceGoalObj: CoachDashboardAthlete["raceGoal"] = null;
  if (canViewCalendar && profile.raceGoal && profile.raceGoal.date) {
    const targetDate = new Date(profile.raceGoal.date);
    const diffDays = Math.ceil((targetDate.getTime() - Date.now()) / (1000 * 60 * 60 * 24));
    raceGoalObj = {
      title: profile.raceGoal.title || "Wettkampf",
      date: profile.raceGoal.date,
      distance: profile.raceGoal.distance,
      daysRemaining: diffDays,
    };
  }

  // 3. Neuestes Aggregat ohne Collection-Group-Index-Abhängigkeit laden (nur bei Aktivitäten-Freigabe)
  const today = new Date();
  const todayStr = today.toISOString().split("T")[0];
  const thirtyDaysAgoStr = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000)
    .toISOString()
    .split("T")[0];

  let ctl = 0;
  let atl = 0;
  let tsb = 0;
  if (canViewActivities) {
    try {
      // Bereichsabfrage auf __name__ (aufsteigend) benötigt keinen Composite- oder CollectionGroup-Index
      const aggSnap = await db
        .collection("users")
        .doc(athleteId)
        .collection("aggregates")
        .where(admin.firestore.FieldPath.documentId(), ">=", thirtyDaysAgoStr)
        .get();

      if (!aggSnap.empty) {
        const sortedDocs = [...aggSnap.docs].sort((a, b) =>
          b.id.localeCompare(a.id)
        );
        const aggData = sortedDocs[0].data();
        ctl = aggData.ctl || 0;
        atl = aggData.atl || 0;
        tsb = aggData.tsb || 0;
      }
    } catch (_) {
      // Fallback auf Basiswerte 0, falls noch keine Aggregate vorliegen
    }
  }
  const formStatus = determineFormStatus(ctl, tsb);

  // 4. 7-Tage-Historie für Soll-Ist-Compliance (strikt nach Kalender-/Aktivitäten-Freigabe getrennt)
  const sevenDaysAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000);
  const sevenDaysAgoStr = sevenDaysAgo.toISOString().split("T")[0];

  const [planSnap, actSnap] = await Promise.all([
    canViewCalendar
      ? db
          .collection("plannedWorkouts")
          .where("athleteId", "==", athleteId)
          .where("localDate", ">=", sevenDaysAgoStr)
          .where("localDate", "<=", todayStr)
          .get()
      : Promise.resolve(null),
    canViewActivities
      ? db
          .collection("activities")
          .where("athleteId", "==", athleteId)
          .where("localDate", ">=", sevenDaysAgoStr)
          .where("localDate", "<=", todayStr)
          .get()
      : Promise.resolve(null),
  ]);

  let plannedLoad7d = 0;
  planSnap?.forEach((doc) => {
    plannedLoad7d += doc.data().plannedLoad || 0;
  });

  let actualLoad7d = 0;
  actSnap?.forEach((doc) => {
    const d = doc.data();
    const actLoad = d.metrics?.tss ?? d.summary?.orbitLoad ?? d.load ?? 0;
    actualLoad7d += typeof actLoad === "number" ? actLoad : 0;
  });

  const compliance7d =
    canViewActivities && canViewCalendar && plannedLoad7d > 0
      ? Math.min(100, Math.round((actualLoad7d / plannedLoad7d) * 100))
      : canViewActivities && canViewCalendar
        ? 100
        : 0;

  // 5. Letzte Aktivität (nur bei bestehender Aktivitäten-Freigabe)
  let latestActivity: CoachDashboardAthlete["latestActivity"] = null;
  if (canViewActivities) {
    const latestActSnap = await db
      .collection("activities")
      .where("athleteId", "==", athleteId)
      .orderBy("startTimeUtc", "desc")
      .limit(1)
      .get();

    if (!latestActSnap.empty) {
      const actData = latestActSnap.docs[0].data();
      const latestLoad =
        actData.metrics?.tss ?? actData.summary?.orbitLoad ?? actData.load ?? 0;
      latestActivity = {
        date: actData.localDate || actData.startTimeUtc?.toDate()?.toISOString()?.split("T")[0] || "",
        title: actData.title || "Aktivität",
        sport: actData.sport || "BIKE",
        load: typeof latestLoad === "number" ? Math.round(latestLoad) : 0,
        distanceM: actData.distanceM,
      };
    }
  }

  // 6. Offene Schwellenwert-Vorschläge (nur bei bestehender Aktivitäten-Freigabe)
  let pendingProposalsCount = 0;
  if (canViewActivities) {
    const propSnap = await db
      .collection("users")
      .doc(athleteId)
      .collection("thresholdProposals")
      .where("status", "==", "PENDING")
      .get();
    pendingProposalsCount = propSnap.docs.length;
  }

  // 7. Ungelesene Chat-Nachrichten (V2 `unreadCount` mit Legacy-Fallback `unread`)
  let unreadMessagesCount = 0;
  const chatSnap = await db.collection("chats").doc(`${athleteId}_${coachId}`).get();
  if (chatSnap.exists) {
    const chatData = chatSnap.data() || {};
    unreadMessagesCount =
      chatData.unreadCount?.[coachId] ?? chatData.unread?.[coachId] ?? 0;
  }

  // 8. Alerts (nur bei Aktivitäten-Freigabe, um keine Trainingsdaten indirekt zu leaken)
  let alert: CoachDashboardAthlete["alert"] = null;
  if (canViewActivities) {
    if (actualLoad7d === 0 && (!latestActivity || new Date(latestActivity.date).getTime() < sevenDaysAgo.getTime())) {
      alert = "NO_ACTIVITY_7D";
    } else if (ctl > 0 && actualLoad7d > ctl * 10) {
      alert = "LOAD_SPIKE";
    }
  }

  // 9. Speichern im Coach-Dashboard
  const dashboardDoc: CoachDashboardAthlete = {
    athleteId,
    coachId,
    name: athleteName,
    avatarUrl,
    sport: primarySport,
    formStatus,
    ctl: Math.round(ctl),
    atl: Math.round(atl),
    tsb: Math.round(tsb),
    compliance7d,
    actualLoad7d: Math.round(actualLoad7d),
    plannedLoad7d: Math.round(plannedLoad7d),
    unreadMessagesCount,
    pendingProposalsCount,
    latestActivity,
    raceGoal: raceGoalObj,
    alert,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  await db
    .collection("coachDashboard")
    .doc(coachId)
    .collection("athletes")
    .doc(athleteId)
    .set(dashboardDoc, { merge: true });
}

/**
 * Cloud Function Trigger: Aktualisiert oder löscht das Dashboard-Dokument bei Änderungen an coachLinks.
 */
export const onCoachLinkChanged = onDocumentWritten("coachLinks/{linkId}", async (event) => {
  const afterData = event.data?.after?.data();
  const beforeData = event.data?.before?.data();

  const athleteId = afterData?.athleteId || beforeData?.athleteId;
  const coachId = afterData?.coachId || beforeData?.coachId;

  if (!athleteId || !coachId) return;

  if (!event.data?.after?.exists || afterData?.status !== "ACTIVE") {
    // Jede nicht-aktive Verknüpfung (z. B. REVOKED, DECLINED, PENDING, INACTIVE oder gelöscht)
    // entfernt sofort das aggregierte Coach-Dashboard-Dokument und archiviert beide möglichen Chat-IDs.
    const db = admin.firestore();
    await db
      .collection("coachDashboard")
      .doc(coachId)
      .collection("athletes")
      .doc(athleteId)
      .delete();

    const chatIds = [`${athleteId}_${coachId}`, `${coachId}_${athleteId}`];
    for (const chatId of chatIds) {
      const chatRef = db.collection("chats").doc(chatId);
      const chatSnap = await chatRef.get();
      if (chatSnap.exists) {
        await chatRef.set(
          {
            status: "REVOKED",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }
    }
  } else if (afterData?.status === "ACTIVE") {
    await syncCoachDashboardAthlete(coachId, athleteId);

    // 1:1-Chat-Dokument für das aktive Coach-Athleten-Duo sicherstellen (Phase 2.6)
    const db = admin.firestore();
    await db
      .collection("chats")
      .doc(`${athleteId}_${coachId}`)
      .set(
        {
          athleteId,
          coachId,
          ...(typeof afterData?.athleteName === "string" && afterData.athleteName.trim()
            ? { athleteName: afterData.athleteName.trim() }
            : {}),
          ...(typeof afterData?.coachName === "string" && afterData.coachName.trim()
            ? { coachName: afterData.coachName.trim() }
            : {}),
          participants: [athleteId, coachId],
          status: "ACTIVE",
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
  }
});

// Hinweis: Coach-Dashboard-Sync bei neuen Aktivitäten läuft zentral am Ende von `onActivityWritten`
// (`functions/src/metrics/activityTrigger.ts`), sodass kein doppelter `activities`-Trigger entsteht.
