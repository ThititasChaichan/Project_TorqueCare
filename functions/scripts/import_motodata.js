/**
 * สคริปต์นำเข้าข้อมูลซ่อมบำรุงจาก Torque_Maintainence_Data.json เข้าสู่ motodata อย่างปลอดภัย
 *
 * ความปลอดภัยที่ใส่ไว้:
 *   1. ค่าเริ่มต้นเป็น DRY-RUN (จำลองการทำงานอย่างเดียว ไม่เขียนลง Firebase)
 *   2. ต้องส่ง --apply จึงจะเขียนลง Firestore จริง
 *   3. ตรวจสอบก่อนว่า Document motodata/{brand}/models/{model}/years/{year} มีอยู่จริงหรือไม่
 *      (ป้องกันพิมพ์ชื่อผิดแล้วสร้างเอกสารขยะเพิ่ม — หากต้องการสร้างใหม่ต้องส่ง --allow-create)
 *   4. ใช้ { merge: true } เสมอ ห้ามลบ/ทับฟิลด์เดิมที่มีอยู่ในเอกสารปีนั้นๆ
 *
 * วิธีรัน:
 *   1) จำลองตรวจ Path ก่อน (ไม่แก้ฐานข้อมูล):
 *      node functions/scripts/import_motodata.js
 *   2) เขียนจริงแบบปลอดภัย (หลัง Backup แล้ว):
 *      node functions/scripts/import_motodata.js --apply
 */
const fs = require("fs");
const path = require("path");
const { admin, initFirebaseAdmin } = require("./firebase_helper");

const ALLOWED_CATEGORIES = new Set([
  "fluids",
  "engine",
  "driveTrain",
  "braking",
  "suspension",
  "wheelsTires",
  "electrical",
  "body",
  "labor",
  "others",
]);
const ALLOWED_PRIORITIES = new Set(["high", "medium", "low"]);

function validateDataset(dataset) {
  const errors = [];
  const seenTargets = new Set();

  if (!Array.isArray(dataset) || dataset.length === 0) {
    errors.push("ไฟล์ JSON ต้องเป็น Array และไม่ว่างเปล่า");
    return errors;
  }

  for (const entry of dataset) {
    const label = `${entry.brand}/${entry.model}`;
    if (!entry.brand || !entry.model || !Array.isArray(entry.years) || entry.years.length === 0) {
      errors.push(`${label}: ขาด brand, model หรือ years`);
      continue;
    }
    for (const y of entry.years) {
      const targetKey = `${entry.brand}/${entry.model}/${y}`;
      if (seenTargets.has(targetKey)) {
        errors.push(`พบข้อมูลซ้ำซ้อนสำหรับปีเดียวกัน: ${targetKey}`);
      }
      seenTargets.add(targetKey);
    }

    const seenPartIds = new Set();
    for (const part of entry.maintenance_parts || []) {
      if (!part.part_id || !part.name) {
        errors.push(`${label}: พบชิ้นส่วนที่ไม่มี part_id หรือ name`);
      }
      if (seenPartIds.has(part.part_id)) {
        errors.push(`${label}: พบ part_id ซ้ำ: ${part.part_id}`);
      }
      seenPartIds.add(part.part_id);

      if (!ALLOWED_CATEGORIES.has(part.category)) {
        errors.push(`${label} -> ${part.part_id}: category ไม่ถูกต้อง (${part.category})`);
      }
      if (!ALLOWED_PRIORITIES.has(part.priority)) {
        errors.push(`${label} -> ${part.part_id}: priority ไม่ถูกต้อง (${part.priority})`);
      }
      if (typeof part.estimated_price !== "number" || part.estimated_price < 0) {
        errors.push(`${label} -> ${part.part_id}: estimated_price ไม่ถูกต้อง`);
      }
      if (typeof part.interval_months !== "number" || part.interval_months <= 0) {
        errors.push(`${label} -> ${part.part_id}: interval_months ไม่ถูกต้อง`);
      }
    }
  }
  return errors;
}

async function main() {
  const args = process.argv.slice(2);
  const isApply = args.includes("--apply");
  const allowCreate = args.includes("--allow-create");

  const dataPath = path.join(__dirname, "..", "..", "Torque_Maintainence_Data.json");
  if (!fs.existsSync(dataPath)) {
    throw new Error(`ไม่พบไฟล์ข้อมูล: ${dataPath}`);
  }

  const dataset = JSON.parse(fs.readFileSync(dataPath, "utf8"));
  const validationErrors = validateDataset(dataset);
  if (validationErrors.length > 0) {
    console.error("❌ ตรวจพบข้อผิดพลาดในไฟล์ JSON หยุดการทำงานทันที:");
    validationErrors.forEach((e) => console.error(`   - ${e}`));
    process.exit(1);
  }
  console.log("✅ ตรวจสอบโครงสร้าง JSON ผ่าน 100% (0 Errors)");

  // แจ้งเตือนหากยังไม่มีไฟล์ Backup ในเครื่อง
  const backupDir = path.join(__dirname, "..", "..", "backups");
  const hasBackup =
    fs.existsSync(backupDir) &&
    fs.readdirSync(backupDir).some((f) => f.startsWith("motodata_backup_") && f.endsWith(".json"));
  if (isApply && !hasBackup) {
    console.error("❌ ไม่พบไฟล์ Backup ในโฟลเดอร์ backups/ กรุณารัน backup_motodata.js ก่อนนำเข้าจริง!");
    process.exit(1);
  }

  const db = initFirebaseAdmin();
  console.log(isApply ? "\n🚀 โหมด APPLY: กำลังเขียนข้อมูลลง Firestore (merge: true)..." : "\n🧪 โหมด DRY-RUN: จำลองตรวจ Path เท่านั้น (ยังไม่เขียนข้อมูลจริง)...");

  let matchedCount = 0;
  let missingCount = 0;
  const missingPaths = [];
  const operations = [];

  for (const entry of dataset) {
    for (const year of entry.years) {
      const docPath = `motodata/${entry.brand}/models/${entry.model}/years/${year}`;
      const docRef = db.doc(docPath);
      const snap = await docRef.get();

      if (snap.exists) {
        matchedCount++;
        console.log(`  ✅ [พบเอกสารเดิม] ${docPath} (${entry.maintenance_parts.length} อะไหล่)`);
        operations.push({ docRef, docPath, entry });
      } else {
        missingCount++;
        missingPaths.push(docPath);
        if (allowCreate) {
          console.log(`  🆕 [ไม่พบเดิม - จะสร้างใหม่] ${docPath} (${entry.maintenance_parts.length} อะไหล่)`);
          operations.push({ docRef, docPath, entry });
        } else {
          console.log(`  ⚠️  [ไม่พบเอกสารเดิม - ข้าม] ${docPath}`);
        }
      }
    }
  }

  console.log(`\n📊 สรุปการตรวจสอบ: พบเอกสารเดิม ${matchedCount} รายการ | ไม่พบ ${missingCount} รายการ`);

  if (!isApply) {
    console.log("\nℹ️ นี่คือผลลัพธ์ DRY-RUN ยังไม่มีการแก้ไขฐานข้อมูล");
    if (missingPaths.length > 0) {
      console.log("⚠️ กรุณาตรวจสอบชื่อ brand/model/year ใน Firestore ให้ตรงกับ Path ที่ไม่พบด้านบนก่อนรัน --apply");
    } else {
      console.log("👉 ทุก Path ตรงกับฐานข้อมูล 100%! หากพร้อมเขียนจริงให้รัน:");
      console.log("   1) node functions/scripts/backup_motodata.js");
      console.log("   2) node functions/scripts/import_motodata.js --apply");
    }
    return;
  }

  if (missingPaths.length > 0 && !allowCreate) {
    console.error("❌ หยุดการเขียนจริงเนื่องจากมี Path ที่ไม่พบในฐานข้อมูลเดิม (หากต้องการสร้างใหม่ด้วยให้ส่ง --allow-create)");
    process.exit(1);
  }

  const batch = db.batch();
  for (const op of operations) {
    batch.set(
      op.docRef,
      {
        specs: op.entry.specs,
        maintenance_parts: op.entry.maintenance_parts,
        maintenance_schema_version: 2,
        maintenance_updated_at: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  }
  await batch.commit();
  console.log(`\n🎉 นำเข้าข้อมูลสำเร็จทั้งหมด ${operations.length} เอกสาร (ด้วย merge: true ข้อมูลเดิมปลอดภัย 100%)`);
}

main().catch((err) => {
  console.error("❌ Import ล้มเหลว:", err);
  process.exit(1);
});
