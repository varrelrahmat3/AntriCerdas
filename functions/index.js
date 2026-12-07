const { setGlobalOptions } = require("firebase-functions");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");

initializeApp();

const db = getFirestore();

setGlobalOptions({ maxInstances: 10 });

exports.takeQueue = onCall(async (request) => {
  // Pastikan pelanggan sudah login.
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Silakan login terlebih dahulu."
    );
  }

  const uid = request.auth.uid;
  const placeId = request.data.placeId;

  if (!placeId || typeof placeId !== "string") {
    throw new HttpsError(
      "invalid-argument",
      "ID tempat tidak valid."
    );
  }

  const placeRef = db.collection("places").doc(placeId);
  const queueRef = db.collection("queues").doc();

  return db.runTransaction(async (transaction) => {
    const placeSnapshot = await transaction.get(placeRef);

    if (!placeSnapshot.exists) {
      throw new HttpsError(
        "not-found",
        "Tempat tidak ditemukan."
      );
    }

    const place = placeSnapshot.data();

    if (place.status !== "active") {
      throw new HttpsError(
        "failed-precondition",
        "Tempat sedang tidak aktif."
      );
    }

    // Periksa apakah pelanggan masih memiliki antrean aktif.
    const existingQuery = db.collection("queues")
      .where("placeId", "==", placeId)
      .where("userId", "==", uid)
      .where("status", "==", "waiting")
      .limit(1);

    const existingSnapshot = await transaction.get(existingQuery);

    if (!existingSnapshot.empty) {
      const existing = existingSnapshot.docs[0];

      return {
        success: true,
        alreadyExists: true,
        queueId: existing.id,
        ticketNumber: existing.data().ticketNumber,
      };
    }

    // Ambil nomor terakhir.
    let lastNumber = Number(place.lastQueueNumber);

    if (!Number.isFinite(lastNumber) || lastNumber < 0) {
      const currentNumber = String(place.currentNumber || "A-000");
      const match = currentNumber.match(/(\d+)$/);
      lastNumber = match ? Number(match[1]) : 0;
    }

    const nextNumber = lastNumber + 1;

    const currentNumber = String(place.currentNumber || "A-000");
    const prefixMatch = currentNumber.match(/^([A-Za-z-]*)\d+$/);
    const prefix = prefixMatch ? prefixMatch[1] : "A-";

    const ticketNumber =
      `${prefix}${String(nextNumber).padStart(3, "0")}`;

    const queueCount = Number(place.queueCount || 0);

    // Simpan tiket pelanggan.
    transaction.set(queueRef, {
      placeId: placeId,
      userId: uid,
      customerEmail: request.auth.token.email || "",
      ticketNumber: ticketNumber,
      status: "waiting",
      createdAt: FieldValue.serverTimestamp(),
    });

    // Perbarui nomor terakhir dan jumlah antrean.
    transaction.update(placeRef, {
      lastQueueNumber: nextNumber,
      queueCount: queueCount + 1,
    });

    return {
      success: true,
      alreadyExists: false,
      queueId: queueRef.id,
      ticketNumber: ticketNumber,
    };
  });
});