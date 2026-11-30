/**
 * สคริปต์ Rollback / กู้คืนฐานข้อมูล motodata ให้กลับสู่สภาพเดิม 100%
 *
 * รองรับ 2 โหมด (ค่าเริ่มต้นเป็น DRY-RUN เสมอ ต้องใส่ --apply จึงจะแก้ฐานข้อมูลจริง):
 *   1) ลบเฉพาะฟิลด์ซ่อมบำรุงที่เพิ่มใหม่ (specs, maintenance_parts, ...) เก็บฟิลด์เดิมไว้ครบ:
 *      node functions/scripts/rollback_motodata.js --clean-fields
 *      node functions/scripts/rollback_motodata.js --clean-fields --apply
 *
 *   2) กู้คืนทั้งก้อนจากไฟล์ Backup JSON ที่สำรองไว้ก่อนหน้า:
 *      node functions/scripts/rollback_motodata.js --restore backups/motodata_backup_xxxx.json
 *      node functions/scripts/rollback_motodata.js --restore backups/motodata_backup_xxxx.json --apply
 */
const fs = require("fs");
const path = require("path");
const { admin, initFirebaseAdmin } = require("./firebase_helper");

function deserializeValue(val) {
  if (val === null || val === undefined) return val;
  if (Array.isArray(val)) return val.map(deserializeValue);
  if (typeof val === "object") {
    if (val.__firestoreType === "Timestamp") {
      return new admin.firestore.Timestamp(val.seconds, val.nanoseconds);
    }
    const out = {};
    for (const [k, v] of Object.entries(val)) {
      out[k] = deserializeValue(v);
    }
    return out;
  }
  return val;
}

async function restoreCollectionRecursive(db, colRef, docsObj, isApply, stats) {
  for (const [docId, entry] of Object.entries(docsObj)) {
    const docRef = colRef.doc(docId);
    stats.count++;
    if (isApply) {
      await docRef.set(deserializeValue(entry.data || {}));
    }
    if (entry.subCollections) {
      for (const [subName, subDocs] of Object.entries(entry.subCollections)) {
        await restoreCollectionRecursive(db, docRef.collection(subName), subDocs, isApply, stats);
      }
    }
  }
}

async function main() {
  const args = process.argv.slice(2);
  const isApply = args.includes("--apply");
  const isCleanFields = args.includes("--clean-fields");
  const restoreIdx = args.indexOf("--restore");
  const restoreFile = restoreIdx !== -1 ? args[restoreIdx + 1] : null;

  if (!isCleanFields && !restoreFile) {
    console.log("วิธีใช้งาน:");
    console.log("  1) ลบเฉพาะฟิลด์ซ่อมบำรุงที่เพิ่มเข้าไปใหม่:");
    console.log("     node functions/scripts/rollback_motodata.js --clean-fields [--apply]");
    console.log("  2) กู้คืนฐานข้อมูลจากไฟล์ Backup JSON:");
    console.log("     node functions/scripts/rollback_motodata.js --restore <ไฟล์ backup> [--apply]");
    process.exit(0);
  }

  const db = initFirebaseAdmin();

  if (isCleanFields) {
    const dataPath = path.join(__dirname, "..", "..", "Torque_Maintainence_Data.json");
    const dataset = JSON.parse(fs.readFileSync(dataPath, "utf8"));
    console.log(
      isApply
        ? "🧹 โหมด APPLY: กำลังลบเฉพาะฟิลด์ซ่อมบำรุงที่เพิ่มใหม่ออกจาก motodata..."
        : "🧪 โหมด DRY-RUN: จำลองการลบฟิลด์ซ่อมบำรุง (ยังไม่แก้ฐานข้อมูล)..."
    );

    const batch = db.batch();
    let count = 0;
    for (const entry of dataset) {
      for (const year of entry.years) {
        const docPath = `motodata/${entry.brand}/models/${entry.model}/years/${year}`;
        const docRef = db.doc(docPath);
        const snap = await docRef.get();
        if (snap.exists) {
          count++;
          console.log(`  ↩️  ${docPath}`);
          if (isApply) {
            batch.update(docRef, {
              specs: admin.firestore.FieldValue.delete(),
              maintenance_parts: admin.firestore.FieldValue.delete(),
              maintenance_schema_version: admin.firestore.FieldValue.delete(),
              maintenance_updated_at: admin.firestore.FieldValue.delete(),
            });
          }
        }
      }
    }

    if (isApply && count > 0) {
      await batch.commit();
      console.log(`✅ ลบฟิลด์ซ่อมบำรุงคืนสภาพเดิมสำเร็จทั้งหมด ${count} เอกสาร`);
    } else {
      console.log(`ℹ️ DRY-RUN พบเอกสารที่จะ Rollback ทั้งหมด ${count} รายการ (ใส่ --apply เพื่อทำจริง)`);
    }
    return;
  }

  if (restoreFile) {
    const resolvedPath = path.isAbsolute(restoreFile)
      ? restoreFile
      : path.join(process.cwd(), restoreFile);
    if (!fs.existsSync(resolvedPath)) {
      throw new Error(`ไม่พบไฟล์ Backup: ${resolvedPath}`);
    }
    const backup = JSON.parse(fs.readFileSync(resolvedPath, "utf8"));
    console.log(
      isApply
        ? `🔄 โหมด APPLY: กำลังกู้คืน motodata จากไฟล์ ${resolvedPath} (สำรองเมื่อ ${backup.backedUpAt})...`
        : `🧪 โหมด DRY-RUN: จำลองกู้คืนจาก ${resolvedPath} (ยังไม่แก้ฐานข้อมูล)...`
    );

    const stats = { count: 0 };
    await restoreCollectionRecursive(db, db.collection("motodata"), backup.documents || {}, isApply, stats);
    if (isApply) {
      console.log(`✅ กู้คืนข้อมูล motodata สำเร็จทั้งหมด ${stats.count} เอกสาร!`);
    } else {
      console.log(`ℹ️ DRY-RUN จะกู้คืนทั้งหมด ${stats.count} เอกสาร (ใส่ --apply เพื่อกู้คืนจริง)`);
    }
  }
}

main().catch((err) => {
  console.error("❌ Rollback ล้มเหลว:", err);
  process.exit(1);
});
