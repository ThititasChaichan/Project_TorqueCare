/**
 * ตัวช่วยเชื่อมต่อ Firebase Admin SDK สำหรับสคริปต์จัดการ motodata
 * รองรับ:
 *   1) พารามิเตอร์ --key <path>
 *   2) Environment Variable: FIREBASE_SERVICE_ACCOUNT หรือ GOOGLE_APPLICATION_CREDENTIALS
 *   3) ไฟล์ serviceAccountKey.json หรือ *-firebase-adminsdk-*.json ในโฟลเดอร์ functions/ หรือ root โปรเจกต์
 */
const admin = require("firebase-admin");
const path = require("path");
const fs = require("fs");

try {
  require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
  require("dotenv").config({ path: path.join(__dirname, "..", "..", ".env") });
} catch (_) {
  // ไม่บังคับให้มี .env
}

function findServiceAccountFile() {
  // 1) เช็คจาก --key <path>
  const args = process.argv.slice(2);
  const keyIdx = args.indexOf("--key");
  if (keyIdx !== -1 && args[keyIdx + 1]) {
    const customPath = path.isAbsolute(args[keyIdx + 1])
      ? args[keyIdx + 1]
      : path.join(process.cwd(), args[keyIdx + 1]);
    if (fs.existsSync(customPath)) return customPath;
    throw new Error(`ไม่พบไฟล์คีย์ตามที่ระบุใน --key: ${customPath}`);
  }

  // 2) เช็คจาก GOOGLE_APPLICATION_CREDENTIALS
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS && fs.existsSync(process.env.GOOGLE_APPLICATION_CREDENTIALS)) {
    return process.env.GOOGLE_APPLICATION_CREDENTIALS;
  }

  // 3) เช็คไฟล์มาตรฐานและไฟล์ที่ดาวน์โหลดจาก Firebase Console (*-firebase-adminsdk-*.json)
  const searchDirs = [
    path.join(__dirname, ".."),       // functions/
    path.join(__dirname, "..", ".."), // project root
  ];

  for (const dir of searchDirs) {
    const exactKey = path.join(dir, "serviceAccountKey.json");
    if (fs.existsSync(exactKey)) return exactKey;

    if (fs.existsSync(dir)) {
      const match = fs
        .readdirSync(dir)
        .find((f) => f.includes("-firebase-adminsdk-") && f.endsWith(".json"));
      if (match) return path.join(dir, match);
    }
  }

  return null;
}

function initFirebaseAdmin() {
  if (admin.apps.length > 0) return admin.firestore();

  if (process.env.FIREBASE_SERVICE_ACCOUNT) {
    const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
    });
    console.log("✅ เชื่อมต่อ Firebase ด้วย FIREBASE_SERVICE_ACCOUNT");
    return admin.firestore();
  }

  const keyFile = findServiceAccountFile();
  if (keyFile) {
    const serviceAccount = JSON.parse(fs.readFileSync(keyFile, "utf8"));
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
    });
    console.log(`✅ เชื่อมต่อ Firebase ด้วยไฟล์คีย์: ${path.basename(keyFile)}`);
    return admin.firestore();
  }

  console.error("\n❌ ไม่พบไฟล์กุญแจเชื่อมต่อ Firebase Admin (Service Account Key) ในเครื่อง!");
  console.error("👉 วิธีแก้ไข (ทำครั้งเดียว ใช้เวลา 30 วินาที):");
  console.error("   1. เปิดเว็บ Firebase Console -> เข้าโปรเจกต์ของคุณ (flutter-project-torque-85cc2)");
  console.error("   2. กดรูปเฟือง ⚙️ มุมซ้ายบน -> เลือก 'Project settings' -> แท็บ 'Service accounts'");
  console.error("   3. กดปุ่มสีน้ำเงิน 'Generate new private key' -> กด 'Generate key' จะได้ไฟล์ .json มา");
  console.error("   4. นำไฟล์ .json ที่ดาวน์โหลดมานั้น วางไว้ในโฟลเดอร์ functions/ ได้เลย (ไม่ต้องเปลี่ยนชื่อไฟล์ก็ได้ ระบบตรวจจับให้อัตโนมัติ และตั้ง .gitignore กันหลุดขึ้น Git ให้แล้ว)");
  console.error("   5. รันคำสั่งเดิมซ้ำอีกครั้งครับ!\n");
  process.exit(1);
}

module.exports = { admin, initFirebaseAdmin };
