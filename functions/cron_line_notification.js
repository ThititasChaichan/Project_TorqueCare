/**
 * Cron Script สำหรับรันสแกนวันหมดอายุ + ระยะกิโลเมตร ("อย่างใดอย่างหนึ่งถึงก่อน")
 * และส่งแจ้งเตือนเข้า LINE ผ่าน GitHub Actions (ฟรี 100%)
 *
 * รองรับทั้งโครงสร้างเดิม (`notifications/{category}/{type}`)
 * และโครงสร้างใหม่แบบ Flat (`users/{uid}/motos/{motoId}/reminders/{partId}`)
 *
 * วิธีรันจำลอง (ไม่ยิง LINE จริง):
 *   node functions/cron_line_notification.js --dry-run
 */

const admin = require("firebase-admin");
const axios = require("axios");
const path = require("path");
const fs = require("fs");

// โหลด Environment Variables จาก .env ถ้ามี (สำหรับการทดสอบในเครื่อง)
try {
  require("dotenv").config({ path: path.join(__dirname, ".env") });
  require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
} catch (e) {
  // บน GitHub Actions หรือ environment อื่น ค่าถูกส่งผ่าน process.env อยู่แล้ว
}

const LINE_CHANNEL_ACCESS_TOKEN = process.env.LINE_CHANNEL_ACCESS_TOKEN;

const LEGACY_TYPE_TO_PART_ID = {
  ถ่ายน้ำมันเครื่อง: "OIL_ENGINE",
  น้ำมันเครื่อง: "OIL_ENGINE",
  เปลี่ยนยาง: "TIRES",
  เปลี่ยนผ้าเบรก: "BRAKE_PAD_FRONT",
  ผ้าเบรก: "BRAKE_PAD_FRONT",
  น้ำมันเบรก: "BRAKE_FLUID",
  หัวเทียน: "SPARK_PLUG",
  เกียร์: "OIL_GEAR",
  น้ำมันเฟืองท้าย: "OIL_GEAR",
  แบต: "BATTERY",
  แบตเตอรี่: "BATTERY",
  โช้คอัพ: "FORK_OIL_SEALS",
  ล้อ: "WHEEL_STEERING_BEARINGS",
};

function normalizePartId(rawId) {
  if (!rawId) return "";
  const trimmed = String(rawId).trim();
  if (trimmed === "ENGINE_OIL") return "OIL_ENGINE";
  if (trimmed === "GEAR_OIL") return "OIL_GEAR";
  return trimmed;
}

function canonicalItemKey(category, type, partId) {
  if (category === "เอกสาร") return `DOC_${type}`;
  const norm = normalizePartId(partId);
  if (norm) return `SRV_${norm}`;
  const mapped = LEGACY_TYPE_TO_PART_ID[String(type || "").trim()];
  return `SRV_${mapped || String(type || "").trim()}`;
}

function getDocTimestampMs(d) {
  const ts = d.updatedAt || d.createdAt || d.expiry_date;
  return ts && typeof ts.toMillis === "function" ? ts.toMillis() : 0;
}

// 1. กำหนดค่า Firebase Admin
function initFirebase() {
  if (admin.apps.length > 0) return;

  if (process.env.FIREBASE_SERVICE_ACCOUNT) {
    try {
      const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
      admin.initializeApp({
        credential: admin.credential.cert(serviceAccount),
      });
      console.log("✅ Firebase Admin initialized with FIREBASE_SERVICE_ACCOUNT Secret");
      return;
    } catch (e) {
      console.error("❌ Failed to parse FIREBASE_SERVICE_ACCOUNT JSON:", e.message);
    }
  }

  const localKeyPath = path.join(__dirname, "serviceAccountKey.json");
  if (fs.existsSync(localKeyPath)) {
    const serviceAccount = require(localKeyPath);
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
    });
    console.log("✅ Firebase Admin initialized with local serviceAccountKey.json");
    return;
  }

  // Auto-detect *-firebase-adminsdk-*.json สำหรับการรันทดสอบบนเครื่อง
  try {
    const adminKeyFile = fs
      .readdirSync(__dirname)
      .find((f) => f.includes("-firebase-adminsdk-") && f.endsWith(".json"));
    if (adminKeyFile) {
      const serviceAccount = require(path.join(__dirname, adminKeyFile));
      admin.initializeApp({
        credential: admin.credential.cert(serviceAccount),
      });
      console.log(`✅ Firebase Admin initialized with local key: ${adminKeyFile}`);
      return;
    }
  } catch (_) {}

  admin.initializeApp({
    projectId: "flutter-project-torque-85cc2",
  });
  console.log("ℹ️ Firebase Admin initialized with default credentials");
}

// 2. คำนวณวันที่ตามเวลาประเทศไทย (UTC+7)
function getBangkokToday() {
  const now = new Date();
  const utc = now.getTime() + now.getTimezoneOffset() * 60000;
  const bangkokTime = new Date(utc + 3600000 * 7);
  return new Date(bangkokTime.getFullYear(), bangkokTime.getMonth(), bangkokTime.getDate());
}

// 3. ฟังก์ชันยิง LINE Push Message
async function sendLinePush(lineUserId, text) {
  if (!LINE_CHANNEL_ACCESS_TOKEN) {
    console.error("❌ LINE_CHANNEL_ACCESS_TOKEN is missing!");
    return false;
  }

  const url = "https://api.line.me/v2/bot/message/push";
  const payload = {
    to: lineUserId,
    messages: [
      {
        type: "text",
        text: text,
      },
    ],
  };

  try {
    const res = await axios.post(url, payload, {
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${LINE_CHANNEL_ACCESS_TOKEN}`,
      },
    });
    return res.status === 200;
  } catch (err) {
    console.error("❌ Error sending to LINE:", err.response ? err.response.data : err.message);
    return false;
  }
}

// 4. สแกนและส่งแจ้งเตือน
async function runNotificationCron(options = {}) {
  const isDryRun = Boolean(options.dryRun || process.argv.includes("--dry-run"));
  initFirebase();
  const db = admin.firestore();

  const today = getBangkokToday();
  console.log(
    `📅 เริ่มรันสแกนแจ้งเตือนประจำวันที่: ${today.toLocaleDateString("th-TH")}${isDryRun ? " [DRY-RUN]" : ""}`
  );

  const usersSnap = await db.collection("users").where("isLineLinked", "==", true).get();
  console.log(`👥 พบผู้ใช้ที่ผูก LINE ทั้งหมด: ${usersSnap.size} คน`);

  const structure = {
    เอกสาร: ["พ.ร.บ.", "ภาษีประจำปี", "ใบขับขี่", "ตรวจสภาพรถ", "ประกันภัย"],
    บริการ: [
      "ถ่ายน้ำมันเครื่อง",
      "เปลี่ยนยาง",
      "เปลี่ยนผ้าเบรก",
      "เช็คระยะ",
      "น้ำมันเบรก",
      "หัวเทียน",
      "เปลี่ยนอะไหล่เครื่อง",
      "ล้อ",
      "โช้คอัพ",
      "เกียร์",
      "แบต",
      "น้ำมันเครื่อง",
      "ผ้าเบรก",
      "แบตเตอรี่",
    ],
  };

  for (const userDoc of usersSnap.docs) {
    const userData = userDoc.data();
    const uid = userDoc.id;
    const lineUserId = userData.lineUserId;

    if (!lineUserId) continue;

    console.log(`\n🔍 กำลังตรวจสอบข้อมูลของผู้ใช้: ${userData.username || uid}`);

    const motosSnap = await db.collection("users").doc(uid).collection("motos").get();
    const motoMap = {};
    motosSnap.forEach((mDoc) => {
      const m = mDoc.data();
      const variantPart = m.variant ? ` • ${m.variant}` : "";
      motoMap[mDoc.id] = {
        label: `${m.brand || ""} ${m.model || ""}${variantPart} (${m.plate || ""})`.trim(),
        distance: typeof m.distance === "number" ? m.distance : parseInt(m.distance || "0", 10) || 0,
      };
    });

    const matchingAlerts = [];
    const pendingKmNotifiedStamps = [];

    // 1) User-level notifications (เช่น ใบขับขี่)
    for (const [category, types] of Object.entries(structure)) {
      for (const type of types) {
        const userNotiSnap = await db
          .collection("users")
          .doc(uid)
          .collection("notifications")
          .doc(category)
          .collection(type)
          .get();

        if (!userNotiSnap.empty) {
          const sorted = userNotiSnap.docs
            .map((d) => ({ ref: d.ref, data: d.data() }))
            .sort((a, b) => getDocTimestampMs(b.data) - getDocTimestampMs(a.data));

          checkAndCollectAlert({
            docRef: sorted[0].ref,
            data: sorted[0].data,
            type,
            category,
            label: "🪪 ข้อมูลเอกสารผู้ขับขี่",
            currentKm: null,
            today,
            list: matchingAlerts,
            pendingStamps: pendingKmNotifiedStamps,
          });
        }
      }
    }

    // 2) Moto-level notifications (รวมทั้งโครงสร้างเดิม และคอลเลกชันใหม่ `reminders`)
    for (const [motoId, motoInfo] of Object.entries(motoMap)) {
      const dedupPerMoto = new Map();

      // 2.1 โครงสร้างเดิม
      for (const [category, types] of Object.entries(structure)) {
        for (const type of types) {
          const motoNotiSnap = await db
            .collection("users")
            .doc(uid)
            .collection("motos")
            .doc(motoId)
            .collection("notifications")
            .doc(category)
            .collection(type)
            .get();

          for (const d of motoNotiSnap.docs) {
            const data = d.data();
            const key = canonicalItemKey(category, type, data.part_id);
            const candidate = { ref: d.ref, data, type, category };
            const prev = dedupPerMoto.get(key);
            if (!prev || getDocTimestampMs(data) >= getDocTimestampMs(prev.data)) {
              dedupPerMoto.set(key, candidate);
            }
          }
        }
      }

      // 2.2 โครงสร้างใหม่แบบ Flat (`reminders`) รองรับอะไหล่เฉพาะรุ่นทุกรายการใน 1 Query
      const remindersSnap = await db
        .collection("users")
        .doc(uid)
        .collection("motos")
        .doc(motoId)
        .collection("reminders")
        .get();

      for (const rDoc of remindersSnap.docs) {
        const data = rDoc.data();
        const type = data.type || rDoc.id;
        const category = data.category || "บริการ";
        const key = canonicalItemKey(category, type, data.part_id || rDoc.id);
        const candidate = { ref: rDoc.ref, data, type, category };
        const prev = dedupPerMoto.get(key);
        if (!prev || getDocTimestampMs(data) >= getDocTimestampMs(prev.data)) {
          dedupPerMoto.set(key, candidate);
        }
      }

      for (const item of dedupPerMoto.values()) {
        checkAndCollectAlert({
          docRef: item.ref,
          data: item.data,
          type: item.type,
          category: item.category,
          label: `🏍️ รถ: ${motoInfo.label}`,
          currentKm: motoInfo.distance,
          today,
          list: matchingAlerts,
          pendingStamps: pendingKmNotifiedStamps,
        });
      }
    }

    // กรองป้องกันการแจ้งเตือนซ้ำซ้อนในระดับผลลัพธ์
    const uniqueAlertMap = new Map();
    for (const alert of matchingAlerts) {
      const uKey = `${alert.category}_${alert.canonicalKey}_${alert.label}`;
      if (!uniqueAlertMap.has(uKey)) {
        uniqueAlertMap.set(uKey, alert);
      }
    }
    const finalAlerts = Array.from(uniqueAlertMap.values());

    if (finalAlerts.length > 0) {
      console.log(`📌 พบรายการที่เข้าเงื่อนไข ${finalAlerts.length} รายการสำหรับ ${lineUserId}`);

      const buffer = [];
      buffer.push("🔔 แจ้งเตือนจาก TorqueCare");
      buffer.push("--------------------------------");

      for (const alert of finalAlerts) {
        buffer.push(`\n${alert.title}`);
        buffer.push(` • ${alert.type} : ${alert.body}`);
        if (alert.label) buffer.push(`   (${alert.label})`);
      }

      buffer.push("\n--------------------------------");
      buffer.push("💡 อย่าลืมตรวจเช็คและดำเนินการเพื่อความปลอดภัยนะครับ 🏍️💨");

      const messageText = buffer.join("\n");
      if (isDryRun) {
        console.log("🧪 [DRY-RUN] ตัวอย่างข้อความที่จะส่งเข้า LINE:\n" + messageText);
      } else {
        const ok = await sendLinePush(lineUserId, messageText);
        if (ok) {
          console.log(`✅ ส่งเข้า LINE สำเร็จ: ${lineUserId}`);
          // บันทึก flag เฉพาะรายการเตือนใกล้ถึงกิโลเมตร เพื่อไม่ให้ส่งซ้ำทุกเช้าระหว่างจอดรถไว้
          for (const stamp of pendingKmNotifiedStamps) {
            try {
              await stamp.docRef.set(
                { last_cron_km_notified_target: stamp.nextKm },
                { merge: true }
              );
            } catch (_) {}
          }
        } else {
          console.log(`❌ ส่งเข้า LINE ไม่สำเร็จ: ${lineUserId}`);
        }
      }
    } else {
      console.log(`ℹ️ ไม่มีรายการที่ตรงกับเงื่อนไขในวันนี้สำหรับผู้ใช้รายนี้`);
    }
  }

  console.log("\n🎉 รันเสร็จสิ้นเรียบร้อยแล้ว");
}

function checkAndCollectAlert({
  docRef,
  data,
  type,
  category,
  label,
  currentKm,
  today,
  list,
  pendingStamps,
}) {
  if (!data) return;
  const cKey = canonicalItemKey(category, type, data.part_id);
  const optSuffix = data.selected_option ? ` [${data.selected_option}]` : "";

  // 1) เช็คตามระยะกิโลเมตรก่อน หากถึงหรือเกินระยะแล้ว ("อย่างใดอย่างหนึ่งถึงก่อน")
  const nextKm =
    typeof data.next_km === "number"
      ? data.next_km
      : data.next_km != null
      ? parseInt(data.next_km, 10)
      : null;

  if (nextKm && !Number.isNaN(nextKm) && typeof currentKm === "number") {
    const kmLeft = nextKm - currentKm;
    if (kmLeft < 0) {
      list.push({
        type: `${type}${optSuffix}`,
        category,
        canonicalKey: cKey,
        label,
        title: `⚠️ เกินระยะเช็คแล้ว: ${type}`,
        body: `ไมล์ปัจจุบัน ${currentKm.toLocaleString()} กม. (กำหนดที่ ${nextKm.toLocaleString()} กม. เกินมา ${Math.abs(kmLeft).toLocaleString()} กม.)`,
      });
      return;
    } else if (kmLeft <= 300 && data.last_cron_km_notified_target !== nextKm) {
      list.push({
        type: `${type}${optSuffix}`,
        category,
        canonicalKey: cKey,
        label,
        title:
          kmLeft === 0
            ? `🔧 ถึงระยะเซอร์วิสพอดี: ${type}`
            : `🔧 ใกล้ถึงระยะเซอร์วิส: ${type} (อีก ${kmLeft.toLocaleString()} กม.)`,
        body: `ไมล์ปัจจุบัน ${currentKm.toLocaleString()} / กำหนด ${nextKm.toLocaleString()} กม. โปรดเตรียมเช็คระยะ`,
      });
      if (docRef) {
        pendingStamps.push({ docRef, nextKm });
      }
      return;
    }
  }

  // 2) เช็คตามวันครบกำหนด (เลยกำหนด, วันนี้, อีก 3 วัน, อีก 7 วัน)
  if (!data.expiry_date || typeof data.expiry_date.toDate !== "function") return;

  const expiryDate = data.expiry_date.toDate();
  const expiryDay = new Date(
    expiryDate.getFullYear(),
    expiryDate.getMonth(),
    expiryDate.getDate()
  );

  const diffDays = Math.round((expiryDay - today) / (1000 * 60 * 60 * 24));
  const dateStr = expiryDate.toLocaleDateString("th-TH");

  if (diffDays < 0) {
    list.push({
      type: `${type}${optSuffix}`,
      category,
      canonicalKey: cKey,
      label,
      title: `⚠️ เลยกำหนดแล้ว: ${type}`,
      body: `หมดอายุตั้งแต่ ${dateStr} โปรดรีบดำเนินการ`,
    });
  } else if (diffDays === 0) {
    list.push({
      type: `${type}${optSuffix}`,
      category,
      canonicalKey: cKey,
      label,
      title: `ใกล้หมดอายุ: ${type} (วันนี้!)`,
      body: `จะหมดอายุในวันที่ ${dateStr} โปรดเตรียมตัวดำเนินการ`,
    });
  } else if (diffDays === 3) {
    list.push({
      type: `${type}${optSuffix}`,
      category,
      canonicalKey: cKey,
      label,
      title: `ใกล้หมดอายุ: ${type} (อีก 3 วัน)`,
      body: `จะหมดอายุในวันที่ ${dateStr} โปรดเตรียมตัวดำเนินการ`,
    });
  } else if (diffDays === 7) {
    list.push({
      type: `${type}${optSuffix}`,
      category,
      canonicalKey: cKey,
      label,
      title: `ใกล้หมดอายุ: ${type} (อีก 7 วัน)`,
      body: `จะหมดอายุในวันที่ ${dateStr} โปรดเตรียมตัวดำเนินการ`,
    });
  }
}

if (require.main === module) {
  runNotificationCron().catch((err) => {
    console.error("Fatal Error:", err);
    process.exit(1);
  });
}

module.exports = { runNotificationCron };
