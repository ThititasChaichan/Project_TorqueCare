/**
 * สคริปต์ Backup ข้อมูล Collection "motodata" ทั้งหมด (รวมทุก Sub-collection แบบ Recursive)
 * เซฟลงโฟลเดอร์ backups/ เพื่อใช้กู้คืน 100% หากเกิดข้อผิดพลาด
 *
 * วิธีรัน (จากโฟลเดอร์โปรเจกต์):
 *   node functions/scripts/backup_motodata.js
 */
const fs = require("fs");
const path = require("path");
const { initFirebaseAdmin } = require("./firebase_helper");

function serializeValue(val) {
  if (val === null || val === undefined) return val;
  if (typeof val.toDate === "function" && typeof val.seconds === "number") {
    return { __firestoreType: "Timestamp", seconds: val.seconds, nanoseconds: val.nanoseconds };
  }
  if (Array.isArray(val)) return val.map(serializeValue);
  if (typeof val === "object") {
    const out = {};
    for (const [k, v] of Object.entries(val)) {
      out[k] = serializeValue(v);
    }
    return out;
  }
  return val;
}

async function dumpCollectionRecursive(colRef) {
  const snap = await colRef.get();
  const docs = {};
  for (const docSnap of snap.docs) {
    const subCols = await docSnap.ref.listCollections();
    const subCollections = {};
    for (const subCol of subCols) {
      subCollections[subCol.id] = await dumpCollectionRecursive(subCol);
    }
    docs[docSnap.id] = {
      data: serializeValue(docSnap.data()),
      subCollections,
    };
  }
  return docs;
}

async function main() {
  const db = initFirebaseAdmin();
  console.log("📦 กำลังสำรองข้อมูล collection 'motodata' ทั้งหมด...");

  const snapshot = await dumpCollectionRecursive(db.collection("motodata"));
  const brandIds = Object.keys(snapshot);

  let modelCount = 0;
  let yearCount = 0;
  for (const b of brandIds) {
    const models = snapshot[b].subCollections.models || {};
    modelCount += Object.keys(models).length;
    for (const m of Object.keys(models)) {
      const years = models[m].subCollections.years || {};
      yearCount += Object.keys(years).length;
    }
  }

  const backupDir = path.join(__dirname, "..", "..", "backups");
  if (!fs.existsSync(backupDir)) fs.mkdirSync(backupDir, { recursive: true });

  const now = new Date();
  const stamp = now.toISOString().replace(/[:.]/g, "-").slice(0, 19);
  const outPath = path.join(backupDir, `motodata_backup_${stamp}.json`);

  const payload = {
    backedUpAt: now.toISOString(),
    collection: "motodata",
    summary: { brands: brandIds.length, models: modelCount, years: yearCount },
    documents: snapshot,
  };

  fs.writeFileSync(outPath, JSON.stringify(payload, null, 2), "utf8");
  console.log(`✅ สำรองข้อมูลสำเร็จ!`);
  console.log(`   - แบรนด์: ${brandIds.length} | รุ่น: ${modelCount} | ปี: ${yearCount}`);
  console.log(`   - ไฟล์ Backup: ${outPath}`);
}

main().catch((err) => {
  console.error("❌ Backup ล้มเหลว:", err);
  process.exit(1);
});
