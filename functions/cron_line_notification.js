/**
 * สคริปต์ส่งแจ้งเตือนกำหนดดูแลรถ และสรุปรายงานค่าใช้จ่ายสิ้นเดือนผ่าน LINE
 * รองรับโหมด:
 *   - แจ้งเตือนรายวัน (09:00 น.): node cron_line_notification.js --mode=alerts
 *   - สรุปสิ้นเดือน (19:00 น. วันสิ้นเดือน): node cron_line_notification.js --mode=monthly
 *   - บังคับทดสอบสรุปสิ้นเดือนทันที: node cron_line_notification.js --monthly-report
 *   - โหมดจำลองไม่ยิง LINE จริง: เพิ่ม --dry-run
 */

const admin = require("firebase-admin");
const axios = require("axios");
const path = require("path");
const fs = require("fs");

try {
  require("dotenv").config({ path: path.join(__dirname, ".env") });
  require("dotenv").config({ path: path.join(__dirname, "..", ".env") });
} catch (_) { }

const LINE_CHANNEL_ACCESS_TOKEN = process.env.LINE_CHANNEL_ACCESS_TOKEN;

const THAI_MONTHS_SHORT = [
  "",
  "ม.ค.",
  "ก.พ.",
  "มี.ค.",
  "เม.ย.",
  "พ.ค.",
  "มิ.ย.",
  "ก.ค.",
  "ส.ค.",
  "ก.ย.",
  "ต.ค.",
  "พ.ย.",
  "ธ.ค.",
];

const THAI_MONTHS_FULL = [
  "",
  "มกราคม",
  "กุมภาพันธ์",
  "มีนาคม",
  "เมษายน",
  "พฤษภาคม",
  "มิถุนายน",
  "กรกฎาคม",
  "สิงหาคม",
  "กันยายน",
  "ตุลาคม",
  "พฤศจิกายน",
  "ธันวาคม",
];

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

const LEGACY_NOTIFICATION_STRUCTURE = {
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

function formatThaiShortDate(dateObj) {
  if (!dateObj) return "-";
  const d = dateObj.getDate();
  const m = THAI_MONTHS_SHORT[dateObj.getMonth() + 1] || "";
  const y = (dateObj.getFullYear() + 543) % 100;
  return `${d} ${m} ${y}`;
}

function formatNumber(n) {
  return Math.round(Number(n || 0)).toLocaleString("en-US");
}

function getBangkokNow() {
  const now = new Date();
  const utcMs = now.getTime() + now.getTimezoneOffset() * 60000;
  return new Date(utcMs + 7 * 3600000);
}

function getBangkokToday() {
  const bkk = getBangkokNow();
  return new Date(bkk.getFullYear(), bkk.getMonth(), bkk.getDate());
}

function isLastDayOfMonth(dateObj) {
  const nextDay = new Date(
    dateObj.getFullYear(),
    dateObj.getMonth(),
    dateObj.getDate() + 1
  );
  return nextDay.getDate() === 1;
}

function initFirebase() {
  if (admin.apps.length > 0) return;

  if (process.env.FIREBASE_SERVICE_ACCOUNT) {
    try {
      const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
      admin.initializeApp({
        credential: admin.credential.cert(serviceAccount),
      });
      console.log("Firebase Admin initialized with FIREBASE_SERVICE_ACCOUNT");
      return;
    } catch (e) {
      console.error("Failed to parse FIREBASE_SERVICE_ACCOUNT:", e.message);
    }
  }

  const localKeyPath = path.join(__dirname, "serviceAccountKey.json");
  if (fs.existsSync(localKeyPath)) {
    const serviceAccount = require(localKeyPath);
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
    });
    console.log("Firebase Admin initialized with local serviceAccountKey.json");
    return;
  }

  try {
    const adminKeyFile = fs
      .readdirSync(__dirname)
      .find((f) => f.includes("-firebase-adminsdk-") && f.endsWith(".json"));
    if (adminKeyFile) {
      const serviceAccount = require(path.join(__dirname, adminKeyFile));
      admin.initializeApp({
        credential: admin.credential.cert(serviceAccount),
      });
      console.log(`Firebase Admin initialized with local key: ${adminKeyFile}`);
      return;
    }
  } catch (_) { }

  admin.initializeApp({
    projectId: "flutter-project-torque-85cc2",
  });
  console.log("Firebase Admin initialized with default project credentials");
}

/**
 * ส่งข้อความเข้า LINE โดยใช้ Flex Bubble เป็นหลัก และมี fallback เป็นข้อความธรรมดาหากจำเป็น
 */
async function sendLineMessage(lineUserId, { altText, flexContents, fallbackText }) {
  if (!LINE_CHANNEL_ACCESS_TOKEN) {
    console.error("LINE_CHANNEL_ACCESS_TOKEN is missing");
    return false;
  }

  const url = "https://api.line.me/v2/bot/message/push";
  const headers = {
    "Content-Type": "application/json",
    Authorization: `Bearer ${LINE_CHANNEL_ACCESS_TOKEN}`,
  };

  if (flexContents) {
    try {
      const res = await axios.post(
        url,
        {
          to: lineUserId,
          messages: [
            {
              type: "flex",
              altText: String(altText || "การแจ้งเตือนการดูแลรถ").slice(0, 390),
              contents: flexContents,
            },
          ],
        },
        { headers }
      );
      if (res.status === 200) return true;
    } catch (err) {
      console.warn(
        "Flex push rejected, falling back to clean text:",
        err.response ? JSON.stringify(err.response.data) : err.message
      );
    }
  }

  if (!fallbackText) return false;
  try {
    const res = await axios.post(
      url,
      {
        to: lineUserId,
        messages: [{ type: "text", text: fallbackText }],
      },
      { headers }
    );
    return res.status === 200;
  } catch (err) {
    console.error(
      "Error sending LINE message:",
      err.response ? err.response.data : err.message
    );
    return false;
  }
}

// ============================================================================
// สร้างการ์ด LINE Flex & ข้อความสำรองแบบเรียบสะอาด (ไม่ใช้อีโมจิรกตา)
// ============================================================================

function buildReminderFlexAndText(groupedAlerts, today) {
  const dateLabel = formatThaiShortDate(today);
  let totalCount = 0;
  for (const g of groupedAlerts) totalCount += g.items.length;

  const bodyContents = [];
  const textLines = [
    `แจ้งเตือนกำหนดดูแลรถ (${dateLabel})`,
    `พบ ${totalCount} รายการที่ถึงหรือใกล้ครบกำหนด`,
  ];

  groupedAlerts.forEach((group, gIdx) => {
    if (gIdx > 0) {
      bodyContents.push({
        type: "separator",
        margin: "lg",
        color: "#E2E8F0",
      });
    }

    // หัวข้อกลุ่มรถ
    const headerRow = {
      type: "box",
      layout: "baseline",
      margin: gIdx === 0 ? "none" : "lg",
      contents: [
        {
          type: "text",
          text: group.groupTitle,
          weight: "bold",
          size: "sm",
          color: "#0F172A",
          flex: 6,
          wrap: true,
        },
      ],
    };
    if (group.subMeta) {
      headerRow.contents.push({
        type: "text",
        text: group.subMeta,
        size: "xs",
        color: "#64748B",
        align: "end",
        flex: 4,
      });
    }
    bodyContents.push(headerRow);

    textLines.push("");
    textLines.push(
      group.subMeta ? `[${group.groupTitle} | ${group.subMeta}]` : `[${group.groupTitle}]`
    );

    group.items.forEach((item) => {
      const statusColor = item.isOverdue ? "#DC2626" : "#D97706";
      bodyContents.push({
        type: "box",
        layout: "horizontal",
        margin: "md",
        contents: [
          {
            type: "box",
            layout: "vertical",
            flex: 6,
            contents: [
              {
                type: "text",
                text: item.type,
                size: "sm",
                weight: "bold",
                color: "#1E293B",
                wrap: true,
              },
              {
                type: "text",
                text: item.detailText,
                size: "xs",
                color: "#64748B",
                margin: "xs",
                wrap: true,
              },
            ],
          },
          {
            type: "text",
            text: item.statusLabel,
            size: "xs",
            weight: "bold",
            color: statusColor,
            align: "end",
            flex: 4,
            wrap: true,
          },
        ],
      });

      textLines.push(`- ${item.type}: ${item.statusLabel} (${item.detailText})`);
    });
  });

  const flexContents = {
    type: "bubble",
    size: "mega",
    header: {
      type: "box",
      layout: "vertical",
      backgroundColor: "#1E293B",
      paddingAll: "16px",
      contents: [
        {
          type: "box",
          layout: "baseline",
          contents: [
            {
              type: "text",
              text: "แจ้งเตือนกำหนดดูแลรถ",
              color: "#94A3B8",
              size: "xs",
              weight: "bold",
              flex: 6,
            },
            {
              type: "text",
              text: dateLabel,
              color: "#CBD5E1",
              size: "xs",
              align: "end",
              flex: 4,
            },
          ],
        },
        {
          type: "text",
          text: `${totalCount} รายการที่ต้องตรวจสอบ`,
          color: "#FFFFFF",
          size: "md",
          weight: "bold",
          margin: "xs",
        },
      ],
    },
    body: {
      type: "box",
      layout: "vertical",
      paddingAll: "16px",
      contents: bodyContents,
    },
  };

  return {
    altText: `แจ้งเตือนกำหนดดูแลรถ (${totalCount} รายการ)`,
    flexContents,
    fallbackText: textLines.join("\n"),
  };
}

function buildMonthlyReportFlexAndText({
  monthLabel,
  totalCost,
  totalCount,
  fuelCost,
  fuelCount,
  fuelLiters,
  serviceCost,
  serviceCount,
  docCost,
  docCount,
  motoSummaries,
  upcomingItems,
}) {
  const textLines = [
    `สรุปรายงานประจำเดือน${monthLabel}`,
    `ยอดใช้จ่ายรวม: ฿${formatNumber(totalCost)} (${totalCount} รายการ)`,
    `- น้ำมันเชื้อเพลิง: ฿${formatNumber(fuelCost)} (${fuelCount} ครั้ง${fuelLiters > 0 ? `, ${fuelLiters.toFixed(2)} ลิตร` : ""
    })`,
    `- ซ่อมบำรุง: ฿${formatNumber(serviceCost)} (${serviceCount} ครั้ง)`,
    `- เอกสาร/ทะเบียน: ฿${formatNumber(docCost)} (${docCount} ครั้ง)`,
  ];

  const bodyContents = [
    {
      type: "box",
      layout: "vertical",
      backgroundColor: "#F8FAFC",
      cornerRadius: "10px",
      paddingAll: "12px",
      contents: [
        {
          type: "text",
          text: "ยอดใช้จ่ายรวมทั้งเดือน",
          size: "xs",
          color: "#64748B",
        },
        {
          type: "box",
          layout: "baseline",
          margin: "xs",
          contents: [
            {
              type: "text",
              text: `฿${formatNumber(totalCost)}`,
              size: "xl",
              weight: "bold",
              color: "#0F172A",
              flex: 6,
            },
            {
              type: "text",
              text: `${totalCount} รายการ`,
              size: "xs",
              color: "#64748B",
              align: "end",
              flex: 4,
            },
          ],
        },
      ],
    },
    {
      type: "box",
      layout: "vertical",
      margin: "lg",
      spacing: "sm",
      contents: [
        buildCategorySummaryRow(
          "น้ำมันเชื้อเพลิง",
          `${fuelCount} ครั้ง${fuelLiters > 0 ? ` · ${fuelLiters.toFixed(1)} ลิตร` : ""}`,
          `฿${formatNumber(fuelCost)}`
        ),
        buildCategorySummaryRow(
          "งานซ่อมบำรุง",
          `${serviceCount} ครั้ง`,
          `฿${formatNumber(serviceCost)}`
        ),
        buildCategorySummaryRow(
          "งานเอกสาร/ทะเบียน",
          `${docCount} ครั้ง`,
          `฿${formatNumber(docCost)}`
        ),
      ],
    },
  ];

  if (motoSummaries.length > 0) {
    bodyContents.push({
      type: "separator",
      margin: "lg",
      color: "#E2E8F0",
    });
    bodyContents.push({
      type: "text",
      text: "แยกตามรถจักรยานยนต์",
      size: "xs",
      weight: "bold",
      color: "#64748B",
      margin: "lg",
    });
    textLines.push("", "แยกตามรถจักรยานยนต์:");

    motoSummaries.forEach((m) => {
      const subParts = [];
      if (m.currentKm > 0) subParts.push(`ไมล์ ${formatNumber(m.currentKm)} กม.`);
      if (m.deltaKm > 0) subParts.push(`ขี่เพิ่ม +${formatNumber(m.deltaKm)} กม.`);
      const subStr = subParts.join(" · ");

      bodyContents.push({
        type: "box",
        layout: "horizontal",
        margin: "sm",
        contents: [
          {
            type: "box",
            layout: "vertical",
            flex: 7,
            contents: [
              {
                type: "text",
                text: m.label,
                size: "sm",
                weight: "bold",
                color: "#1E293B",
                wrap: true,
              },
              ...(subStr
                ? [
                  {
                    type: "text",
                    text: subStr,
                    size: "xs",
                    color: "#64748B",
                    wrap: true,
                  },
                ]
                : []),
            ],
          },
          {
            type: "text",
            text: `฿${formatNumber(m.cost)}`,
            size: "sm",
            weight: "bold",
            color: "#0F172A",
            align: "end",
            flex: 3,
          },
        ],
      });
      textLines.push(
        `- ${m.label}: ฿${formatNumber(m.cost)}${subStr ? ` (${subStr})` : ""}`
      );
    });
  }

  bodyContents.push({
    type: "separator",
    margin: "lg",
    color: "#E2E8F0",
  });

  if (upcomingItems.length === 0) {
    bodyContents.push({
      type: "text",
      text: "แผน 30 วันข้างหน้า: ยังไม่มีรายการครบกำหนด",
      size: "xs",
      color: "#16A34A",
      weight: "bold",
      margin: "lg",
      wrap: true,
    });
    textLines.push("", "แผน 30 วันข้างหน้า: ยังไม่มีรายการครบกำหนด");
  } else {
    bodyContents.push({
      type: "text",
      text: `รายการใกล้ถึงกำหนดใน 30 วัน / 1,000 กม. (${upcomingItems.length})`,
      size: "xs",
      weight: "bold",
      color: "#64748B",
      margin: "lg",
      wrap: true,
    });
    textLines.push("", "รายการใกล้ถึงกำหนดเดือนถัดไป:");

    upcomingItems.slice(0, 4).forEach((up) => {
      bodyContents.push({
        type: "box",
        layout: "baseline",
        margin: "sm",
        contents: [
          {
            type: "text",
            text: up.title,
            size: "xs",
            color: "#1E293B",
            flex: 6,
            wrap: true,
          },
          {
            type: "text",
            text: up.dueText,
            size: "xs",
            weight: "bold",
            color: up.isOverdue ? "#DC2626" : "#D97706",
            align: "end",
            flex: 4,
            wrap: true,
          },
        ],
      });
      textLines.push(`- ${up.title}: ${up.dueText}`);
    });
  }

  const flexContents = {
    type: "bubble",
    size: "mega",
    header: {
      type: "box",
      layout: "vertical",
      backgroundColor: "#1F3D33",
      paddingAll: "16px",
      contents: [
        {
          type: "text",
          text: "รายงานสรุปประจำเดือน",
          color: "#A7F3D0",
          size: "xs",
          weight: "bold",
        },
        {
          type: "text",
          text: monthLabel,
          color: "#FFFFFF",
          size: "lg",
          weight: "bold",
          margin: "xs",
        },
      ],
    },
    body: {
      type: "box",
      layout: "vertical",
      paddingAll: "16px",
      contents: bodyContents,
    },
  };

  return {
    altText: `รายงานสรุปประจำเดือน${monthLabel} (รวม ฿${formatNumber(totalCost)})`,
    flexContents,
    fallbackText: textLines.join("\n"),
  };
}

function buildCategorySummaryRow(title, meta, amount) {
  return {
    type: "box",
    layout: "baseline",
    contents: [
      {
        type: "text",
        text: title,
        size: "sm",
        color: "#334155",
        flex: 5,
      },
      {
        type: "text",
        text: meta,
        size: "xs",
        color: "#94A3B8",
        flex: 4,
        align: "end",
      },
      {
        type: "text",
        text: amount,
        size: "sm",
        weight: "bold",
        color: "#0F172A",
        flex: 3,
        align: "end",
      },
    ],
  };
}

// ============================================================================
// ดึงข้อมูลแจ้งเตือนของรถและผู้ใช้ (ใช้ร่วมกันทั้งโหมดแจ้งเตือนรายวัน และสรุปสิ้นเดือน)
// ============================================================================

async function collectUserReminders(db, uid, motoMap) {
  const results = [];

  // 1) เอกสารระดับผู้ขับขี่ (เฉพาะใบขับขี่)
  const licenseSnap = await db
    .collection("users")
    .doc(uid)
    .collection("notifications")
    .doc("เอกสาร")
    .collection("ใบขับขี่")
    .get();

  if (!licenseSnap.empty) {
    const sorted = licenseSnap.docs
      .map((d) => ({ ref: d.ref, data: d.data() }))
      .filter((x) => x.data.is_enabled !== false)
      .sort((a, b) => getDocTimestampMs(b.data) - getDocTimestampMs(a.data));
    if (sorted.length > 0) {
      results.push({
        ref: sorted[0].ref,
        data: sorted[0].data,
        type: "ใบขับขี่",
        category: "เอกสาร",
        motoId: "",
        groupTitle: "เอกสารผู้ขับขี่",
        subMeta: "",
        currentKm: null,
      });
    }
  }

  // 2) รายการแจ้งเตือนแยกตามคันรถ
  for (const [motoId, motoInfo] of Object.entries(motoMap)) {
    const dedupPerMoto = new Map();

    if (!motoInfo.legacyNotificationsMigrated) {
      for (const [category, types] of Object.entries(LEGACY_NOTIFICATION_STRUCTURE)) {
        for (const type of types) {
          if (type === "ใบขับขี่") continue;
          const snap = await db
            .collection("users")
            .doc(uid)
            .collection("motos")
            .doc(motoId)
            .collection("notifications")
            .doc(category)
            .collection(type)
            .get();

          for (const d of snap.docs) {
            const data = d.data();
            const key = canonicalItemKey(category, type, data.part_id);
            const prev = dedupPerMoto.get(key);
            if (!prev || getDocTimestampMs(data) >= getDocTimestampMs(prev.data)) {
              dedupPerMoto.set(key, { ref: d.ref, data, type, category });
            }
          }
        }
      }
    }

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
      const prev = dedupPerMoto.get(key);
      if (!prev || getDocTimestampMs(data) >= getDocTimestampMs(prev.data)) {
        dedupPerMoto.set(key, { ref: rDoc.ref, data, type, category });
      }
    }

    for (const item of dedupPerMoto.values()) {
      if (item.data && item.data.is_enabled === false) continue;
      results.push({
        ref: item.ref,
        data: item.data,
        type: item.type,
        category: item.category,
        motoId,
        groupTitle: motoInfo.label,
        subMeta:
          motoInfo.distance > 0 ? `ไมล์ ${formatNumber(motoInfo.distance)} กม.` : "",
        currentKm: motoInfo.distance,
      });
    }
  }

  return results;
}

/**
 * ตรวจสอบเงื่อนไขแจ้งเตือนแบบไม่ส่งซ้ำพร่ำเพรื่อ (Anti-Spam):
 * - ระยะกิโลเมตร: เตือนครั้งเดียวตอนเข้าช่วง <= 300 กม. และเตือนครั้งเดียวตอนข้ามเกินกำหนด (< 0 กม.)
 * - วันครบกำหนด: เตือนล่วงหน้า 7 วัน, 3 วัน, วันครบกำหนด (0), เลยกำหนดวันแรก (-1), และทวนสัปดาห์ละ 1 ครั้งหากยังค้างอยู่
 */
function evaluateDailyAlert(rem, today, leadDays = 7, leadKm = 300) {
  const { ref, data, type, currentKm } = rem;
  if (!data || data.is_enabled === false) return null;

  const nextKm =
    typeof data.next_km === "number"
      ? data.next_km
      : data.next_km != null
        ? parseInt(data.next_km, 10)
        : null;

  if (nextKm && !Number.isNaN(nextKm) && typeof currentKm === "number" && currentKm > 0) {
    const kmLeft = nextKm - currentKm;
    if (kmLeft < 0) {
      const stageKey = `overdue_${nextKm}`;
      if (data.last_cron_km_stage !== stageKey) {
        return {
          type,
          statusLabel: `เกินระยะ ${formatNumber(Math.abs(kmLeft))} กม.`,
          detailText: `รอบกำหนด ${formatNumber(nextKm)} กม.`,
          isOverdue: true,
          sortScore: -1000 - Math.abs(kmLeft),
          stampUpdate: ref ? { ref, field: { last_cron_km_stage: stageKey } } : null,
        };
      }
      return null;
    }

    if (kmLeft <= leadKm) {
      const stageKey = `near_${nextKm}`;
      if (
        data.last_cron_km_stage !== stageKey &&
        data.last_cron_km_notified_target !== nextKm
      ) {
        return {
          type,
          statusLabel:
            kmLeft === 0 ? "ครบระยะพอดี" : `อีก ${formatNumber(kmLeft)} กม.`,
          detailText: `รอบกำหนด ${formatNumber(nextKm)} กม.`,
          isOverdue: false,
          sortScore: kmLeft,
          stampUpdate: ref
            ? {
              ref,
              field: {
                last_cron_km_stage: stageKey,
                last_cron_km_notified_target: nextKm,
              },
            }
            : null,
        };
      }
      return null;
    }
  }

  if (!data.expiry_date || typeof data.expiry_date.toDate !== "function") {
    return null;
  }

  const expiryDate = data.expiry_date.toDate();
  const expiryDay = new Date(
    expiryDate.getFullYear(),
    expiryDate.getMonth(),
    expiryDate.getDate()
  );
  const diffDays = Math.round((expiryDay - today) / 86400000);
  const dateText = `ครบกำหนด ${formatThaiShortDate(expiryDate)}`;

  if (diffDays === leadDays || diffDays === 7 || diffDays === 3 || diffDays === 0) {
    return {
      type,
      statusLabel: diffDays === 0 ? "ครบกำหนดวันนี้" : `อีก ${diffDays} วัน`,
      detailText: dateText,
      isOverdue: false,
      sortScore: diffDays * 10,
      stampUpdate: null,
    };
  }

  if (diffDays === -1 || (diffDays < -1 && Math.abs(diffDays) % 7 === 0)) {
    return {
      type,
      statusLabel: `เลยกำหนด ${Math.abs(diffDays)} วัน`,
      detailText: dateText,
      isOverdue: true,
      sortScore: diffDays * 10,
      stampUpdate: null,
    };
  }

  return null;
}

// ============================================================================
// รันสแกนแจ้งเตือนรายวัน & รายงานสรุปวันสิ้นเดือน
// ============================================================================

async function runDailyAlertsForUsers(db, usersDocs, today, isDryRun) {
  console.log(`\n[Daily Alerts] ตรวจสอบรายการถึงกำหนดประจำวันที่ ${formatThaiShortDate(today)}`);

  for (const userDoc of usersDocs) {
    const userData = userDoc.data();
    const uid = userDoc.id;
    const lineUserId = userData.lineUserId;
    if (!lineUserId) continue;

    const motosSnap = await db.collection("users").doc(uid).collection("motos").get();
    const motoMap = {};
    motosSnap.forEach((mDoc) => {
      const m = mDoc.data();
      const plate = m.plate ? ` (${m.plate})` : "";
      motoMap[mDoc.id] = {
        label: `${m.brand || ""} ${m.model || ""}${plate}`.trim() || "รถจักรยานยนต์",
        distance:
          typeof m.distance === "number"
            ? m.distance
            : parseInt(m.distance || "0", 10) || 0,
        legacyNotificationsMigrated: m.legacyNotificationsMigrated === true,
      };
    });

    const reminders = await collectUserReminders(db, uid, motoMap);
    const groupMap = new Map();
    const pendingStamps = [];

    const userLeadDays =
      typeof userData.alertLeadDays === "number" && userData.alertLeadDays > 0
        ? userData.alertLeadDays
        : 7;
    const userLeadKm =
      typeof userData.alertLeadKm === "number" && userData.alertLeadKm > 0
        ? userData.alertLeadKm
        : 300;

    for (const rem of reminders) {
      const alert = evaluateDailyAlert(rem, today, userLeadDays, userLeadKm);
      if (!alert) continue;

      const gKey = rem.motoId || "_DRIVER_DOC_";
      if (!groupMap.has(gKey)) {
        groupMap.set(gKey, {
          groupTitle: rem.groupTitle,
          subMeta: rem.subMeta,
          items: [],
        });
      }
      groupMap.get(gKey).items.push(alert);
      if (alert.stampUpdate) pendingStamps.push(alert.stampUpdate);
    }

    const groupedAlerts = Array.from(groupMap.values());
    groupedAlerts.forEach((g) =>
      g.items.sort((a, b) => a.sortScore - b.sortScore)
    );

    if (groupedAlerts.length === 0) continue;

    const payload = buildReminderFlexAndText(groupedAlerts, today);
    if (isDryRun) {
      console.log(`\n[DRY-RUN Alerts -> ${userData.username || uid}]\n${payload.fallbackText}`);
    } else {
      const ok = await sendLineMessage(lineUserId, payload);
      if (ok) {
        console.log(`Sent consolidated alert card to ${lineUserId}`);
        for (const st of pendingStamps) {
          try {
            await st.ref.set(st.field, { merge: true });
          } catch (_) { }
        }
      }
    }
  }
}

function extractHistoryDate(item) {
  const raw = item.doneAt || item.date || item.createdAt;
  if (!raw) return null;
  if (typeof raw.toDate === "function") return raw.toDate();
  const parsed = new Date(raw);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function parseCost(raw) {
  if (typeof raw === "number") return raw;
  if (typeof raw === "string") {
    const v = parseFloat(raw.replace(/,/g, ""));
    return Number.isNaN(v) ? 0 : v;
  }
  return 0;
}

function parseMileage(raw) {
  if (typeof raw === "number") return raw > 0 ? Math.round(raw) : null;
  if (typeof raw === "string") {
    const v = parseInt(raw.replace(/,/g, ""), 10);
    return !Number.isNaN(v) && v > 0 ? v : null;
  }
  return null;
}

async function runMonthlyReportForUsers(db, usersDocs, today, isDryRun, forceMonthly) {
  const year = today.getFullYear();
  const monthIdx = today.getMonth(); // 0-11
  const ymKey = `${year}-${String(monthIdx + 1).padStart(2, "0")}`;
  const monthLabel = `${THAI_MONTHS_FULL[monthIdx + 1]} ${year + 543}`;

  console.log(`\n[Monthly Report] ประมวลผลสรุปประจำเดือน${monthLabel} (${ymKey})`);

  for (const userDoc of usersDocs) {
    const userData = userDoc.data();
    const uid = userDoc.id;
    const lineUserId = userData.lineUserId;
    if (!lineUserId) continue;

    if (!forceMonthly && !isDryRun && userData.last_monthly_report_ym === ymKey) {
      console.log(`Skipped ${uid}: already sent monthly report for ${ymKey}`);
      continue;
    }

    const motosSnap = await db.collection("users").doc(uid).collection("motos").get();
    if (motosSnap.empty) continue;

    const motoMap = {};
    motosSnap.forEach((mDoc) => {
      const m = mDoc.data();
      const plate = m.plate ? ` (${m.plate})` : "";
      motoMap[mDoc.id] = {
        label: `${m.brand || ""} ${m.model || ""}${plate}`.trim() || "รถจักรยานยนต์",
        distance:
          typeof m.distance === "number"
            ? m.distance
            : parseInt(m.distance || "0", 10) || 0,
        legacyNotificationsMigrated: m.legacyNotificationsMigrated === true,
      };
    });

    let totalCost = 0;
    let totalCount = 0;
    let fuelCost = 0;
    let fuelCount = 0;
    let fuelLiters = 0;
    let serviceCost = 0;
    let serviceCount = 0;
    let docCost = 0;
    let docCount = 0;
    const motoSummaries = [];

    // 1) ประวัติแยกตามรถแต่ละคันในเดือนนี้
    for (const [motoId, motoInfo] of Object.entries(motoMap)) {
      const hSnap = await db
        .collection("users")
        .doc(uid)
        .collection("motos")
        .doc(motoId)
        .collection("history")
        .get();

      let mCost = 0;
      const kms = [];

      hSnap.forEach((doc) => {
        const d = doc.data();
        const dt = extractHistoryDate(d);
        if (!dt || dt.getFullYear() !== year || dt.getMonth() !== monthIdx) return;

        const cost = parseCost(d.cost);
        const cat = String(d.category || "");
        totalCost += cost;
        totalCount += 1;
        mCost += cost;

        if (cat === "เชื้อเพลิง" || cat === "fuel") {
          fuelCost += cost;
          fuelCount += 1;
          const lit = parseCost(d.liters);
          if (lit > 0) fuelLiters += lit;
        } else if (cat === "เอกสาร" || cat === "document" || cat === "paper") {
          docCost += cost;
          docCount += 1;
        } else {
          serviceCost += cost;
          serviceCount += 1;
        }

        const km = parseMileage(d.mileage || d.distance);
        if (km) kms.push(km);
      });

      if (motoInfo.distance > 0 && kms.length > 0) kms.push(motoInfo.distance);
      let deltaKm = 0;
      if (kms.length >= 2) {
        kms.sort((a, b) => a - b);
        deltaKm = Math.max(0, kms[kms.length - 1] - kms[0]);
      }

      motoSummaries.push({
        label: motoInfo.label,
        cost: mCost,
        currentKm: motoInfo.distance,
        deltaKm,
      });
    }

    // 2) ประวัติระดับผู้ขับขี่ (เช่น ต่อใบขับขี่ในเดือนนี้)
    const userHistSnap = await db
      .collection("users")
      .doc(uid)
      .collection("history")
      .get();

    userHistSnap.forEach((doc) => {
      const d = doc.data();
      if (d.motoId && motoMap[d.motoId]) return;
      const dt = extractHistoryDate(d);
      if (!dt || dt.getFullYear() !== year || dt.getMonth() !== monthIdx) return;

      const cost = parseCost(d.cost);
      totalCost += cost;
      totalCount += 1;
      docCost += cost;
      docCount += 1;
    });

    // 3) รายการที่จะครบกำหนดใน 30 วัน หรือ 1,000 กม. ข้างหน้า
    const reminders = await collectUserReminders(db, uid, motoMap);
    const upcomingItems = [];

    for (const rem of reminders) {
      const { data, type, currentKm } = rem;
      if (!data) continue;

      let daysLeft = null;
      if (data.expiry_date && typeof data.expiry_date.toDate === "function") {
        const exp = data.expiry_date.toDate();
        const expDay = new Date(exp.getFullYear(), exp.getMonth(), exp.getDate());
        daysLeft = Math.round((expDay - today) / 86400000);
      }

      const nextKm =
        typeof data.next_km === "number"
          ? data.next_km
          : data.next_km != null
            ? parseInt(data.next_km, 10)
            : null;
      const kmLeft =
        nextKm && typeof currentKm === "number" && currentKm > 0
          ? nextKm - currentKm
          : null;

      const isOverdue =
        (daysLeft !== null && daysLeft < 0) || (kmLeft !== null && kmLeft < 0);
      const withinWindow =
        isOverdue ||
        (daysLeft !== null && daysLeft <= 30) ||
        (kmLeft !== null && kmLeft <= 1000);

      if (!withinWindow) continue;

      let dueText = "ใกล้ครบกำหนด";
      let sortScore = 9999;
      if (kmLeft !== null && kmLeft < 0) {
        dueText = `เกินระยะ ${formatNumber(Math.abs(kmLeft))} กม.`;
        sortScore = kmLeft;
      } else if (daysLeft !== null && daysLeft < 0) {
        dueText = `เลยกำหนด ${Math.abs(daysLeft)} วัน`;
        sortScore = daysLeft * 10;
      } else if (
        kmLeft !== null &&
        (daysLeft === null || kmLeft / 30 <= daysLeft)
      ) {
        dueText = kmLeft === 0 ? "ครบระยะพอดี" : `อีก ${formatNumber(kmLeft)} กม.`;
        sortScore = kmLeft;
      } else if (daysLeft !== null) {
        dueText = daysLeft === 0 ? "วันนี้" : `อีก ${daysLeft} วัน`;
        sortScore = daysLeft * 30;
      }

      upcomingItems.push({
        title: Object.keys(motoMap).length > 1 && rem.motoId
          ? `${type} (${rem.groupTitle.split(" (")[0]})`
          : type,
        dueText,
        isOverdue,
        sortScore,
      });
    }
    upcomingItems.sort((a, b) => a.sortScore - b.sortScore);

    // ส่งรายงานสิ้นเดือนเมื่อมีรายการบันทึกในเดือนนั้น หรือมีรายการกำลังจะครบกำหนดในเดือนถัดไป
    if (totalCount === 0 && upcomingItems.length === 0 && !forceMonthly) {
      continue;
    }

    const payload = buildMonthlyReportFlexAndText({
      monthLabel,
      totalCost,
      totalCount,
      fuelCost,
      fuelCount,
      fuelLiters,
      serviceCost,
      serviceCount,
      docCost,
      docCount,
      motoSummaries,
      upcomingItems,
    });

    if (isDryRun) {
      console.log(
        `\n[DRY-RUN Monthly Report -> ${userData.username || uid}]\n${payload.fallbackText}`
      );
    } else {
      const ok = await sendLineMessage(lineUserId, payload);
      if (ok) {
        console.log(`Sent monthly summary card (${ymKey}) to ${lineUserId}`);
        try {
          await userDoc.ref.set({ last_monthly_report_ym: ymKey }, { merge: true });
        } catch (_) { }
      }
    }
  }
}

async function runNotificationCron(options = {}) {
  const args = process.argv.slice(2);
  const isDryRun = Boolean(options.dryRun || args.includes("--dry-run"));
  const forceMonthly = Boolean(
    options.forceMonthly ||
    args.includes("--monthly-report") ||
    process.env.FORCE_MONTHLY_REPORT === "true"
  );

  const modeArg = args.find((a) => a.startsWith("--mode="));
  const mode = options.mode || (modeArg ? modeArg.split("=")[1] : process.env.CRON_MODE || "auto");

  initFirebase();
  const db = admin.firestore();
  const today = getBangkokToday();

  const usersSnap = await db
    .collection("users")
    .where("isLineLinked", "==", true)
    .get();
  console.log(`Connected LINE users: ${usersSnap.size}`);

  const shouldRunAlerts =
    mode === "alerts" || mode === "both" || (mode === "auto" && !forceMonthly);
  const shouldRunMonthly =
    forceMonthly ||
    mode === "both" ||
    (mode === "monthly" && isLastDayOfMonth(today)) ||
    (mode === "auto" && isLastDayOfMonth(today));

  if (shouldRunAlerts) {
    await runDailyAlertsForUsers(db, usersSnap.docs, today, isDryRun);
  }

  if (shouldRunMonthly) {
    await runMonthlyReportForUsers(
      db,
      usersSnap.docs,
      today,
      isDryRun,
      forceMonthly || mode === "both"
    );
  } else if (mode === "monthly") {
    console.log(
      `Today (${formatThaiShortDate(today)}) is not the last day of the month. Skipping monthly report.`
    );
  }

  console.log("Cron job finished.");
}

if (require.main === module) {
  runNotificationCron().catch((err) => {
    console.error("Fatal Error:", err);
    process.exit(1);
  });
}

module.exports = { runNotificationCron, isLastDayOfMonth };
