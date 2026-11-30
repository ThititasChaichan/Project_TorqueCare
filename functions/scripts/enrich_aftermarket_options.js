/**
 * สคริปต์อัปเกรด Torque_Maintainence_Data.json:
 * 1. แยก Honda PCX160 ปี ["2022", "2023"] (มีรุ่นย่อย ABS ดิสก์หลัง vs Standard CBS ดรัมหลัง)
 *    ออกจากปี ["2025"] (โฉมใหม่ 2025 ได้ดิสก์เบรกหน้า ABS + ดิสก์เบรกหลังทุกรุ่นย่อย Standard/RoadSync)
 * 2. เพิ่มรายการตรวจเช็คสายคันเร่ง/สายเบรกหลัง (CABLES_ADJUST) ให้รถออโต้ทุกรุ่นที่ยังขาด
 * 3. เพิ่มรายการตรวจเช็ค/เปลี่ยนชุดผ้าคลัตช์ (CLUTCH_PLATES) สำหรับรถเกียร์คลัตช์เปียก (Wave110i, GSX, Raider, Exciter)
 * 4. เพิ่มตัวเลือก "อะไหล่ทดแทนมาตรฐาน / เกรดอัปเกรด" (supported_options) ให้ครบทุกชิ้นส่วนที่เปลี่ยนอะไหล่ได้จริง
 */
const fs = require("fs");
const path = require("path");

const jsonPath = path.join(__dirname, "..", "..", "Torque_Maintainence_Data.json");
const dataset = JSON.parse(fs.readFileSync(jsonPath, "utf8"));

// 1. แยก PCX160 ปี 2022,2023 กับ 2025 หากยังรวมกันอยู่
const expandedDataset = [];
for (const entry of dataset) {
  if (entry.brand === "Honda" && entry.model === "PCX160" && entry.years.includes("2022") && entry.years.includes("2025")) {
    // 2022, 2023: มีรุ่น ABS (ดิสก์หลัง) และ Standard CBS (ดรัมหลัง)
    const entry22_23 = JSON.parse(JSON.stringify(entry));
    entry22_23.years = ["2022", "2023"];
    entry22_23.specs.variants = ["ABS", "Standard (CBS)"];
    entry22_23.specs.front_brake = "Disc (ABS / CBS)";
    entry22_23.specs.rear_brake = "Disc (ABS) / Drum (Standard CBS)";
    entry22_23.specs.year_note =
      "โฉมปี 2022-2023 รุ่น ABS ได้ดิสก์เบรกหน้า-หลัง ส่วนรุ่น Standard (CBS) ใช้ดิสก์เบรกหน้า-ดรัมเบรกหลัง";

    // ปรับรายการเบรกหลังของปี 2022-2023 ให้แยกตามรุ่นย่อยเหมือนของจริง
    const newParts22_23 = [];
    for (const p of entry22_23.maintenance_parts) {
      if (p.part_id === "BRAKE_PAD_REAR") {
        p.applicable_variants = ["ABS"];
        p.note = "เฉพาะรุ่น ABS ที่ใช้ดิสก์เบรกหลัง ควรเช็คความหนาผ้าเบรกทุก 4,000 กม.";
        newParts22_23.push(p);
        newParts22_23.push({
          part_id: "BRAKE_SHOE_REAR",
          name: "ผ้าเบรกหลัง (ดรัม)",
          category: "braking",
          priority: "high",
          action_required: "check_or_replace",
          include_in_first_service: false,
          applicable_variants: ["Standard (CBS)"],
          estimated_price: 220,
          interval_km: 12000,
          interval_months: 12,
          note: "เฉพาะรุ่น Standard (CBS) ที่ใช้ดรัมเบรกหลัง เช็คระยะฟรีมือเบรกและเป่าฝุ่นดรัมหลังตามระยะ",
          supported_options: [],
        });
      } else if (p.part_id === "BRAKE_FLUID") {
        p.name = "น้ำมันเบรก";
        p.note = "เปลี่ยนถ่ายน้ำมันเบรกทุก 2 ปี (รุ่น ABS มีกระปุกหน้า-หลัง รุ่น CBS มีเฉพาะดิสก์หน้า)";
        newParts22_23.push(p);
      } else {
        newParts22_23.push(p);
      }
    }
    entry22_23.maintenance_parts = newParts22_23;

    // 2025: โฉมใหม่ ได้ดิสก์เบรกหน้า ABS + ดิสก์เบรกหลังทุกรุ่นย่อย (Standard / RoadSync)
    const entry2025 = JSON.parse(JSON.stringify(entry));
    entry2025.years = ["2025"];
    entry2025.specs.variants = ["Standard", "RoadSync"];
    entry2025.specs.front_brake = "Disc (ABS)";
    entry2025.specs.rear_brake = "Disc";
    entry2025.specs.year_note =
      "โฉมปี 2025 ได้ระบบเบรกหน้า ABS และดิสก์เบรกหน้า-หลังเป็นมาตรฐานทั้งรุ่น Standard และ RoadSync (รุ่น RoadSync เพิ่มจอ TFT 5 นิ้ว และโช้คหลังซับแทงค์)";

    expandedDataset.push(entry22_23, entry2025);
  } else {
    expandedDataset.push(entry);
  }
}

// 2. เพิ่มรายการที่ขาดเล็กน้อย + เพิ่มตัวเลือกอะไหล่ทดแทน (supported_options) ทุกชิ้นส่วนที่เปลี่ยนอะไหล่ได้จริง
for (const entry of expandedDataset) {
  const isScooter = entry.specs.transmission.toLowerCase().includes("automatic");
  const isWetClutch = !isScooter;
  const brand = entry.brand;
  const model = entry.model;

  // เช็คว่ารถออโต้มี CABLES_ADJUST (สายคันเร่ง/สายเบรก) หรือยัง
  const hasCables = entry.maintenance_parts.some(
    (p) => p.part_id === "CABLES_ADJUST" || p.part_id === "CLUTCH_CABLE"
  );
  if (isScooter && !hasCables) {
    const hasDrumRear = entry.specs.rear_brake.toLowerCase().includes("drum");
    const brakeIdx = entry.maintenance_parts.findIndex((p) => p.part_id === "BRAKE_PAD_FRONT");
    const cableItem = {
      part_id: "CABLES_ADJUST",
      name: hasDrumRear
        ? "ตรวจเช็คและหล่อลื่นสายคันเร่ง / สายเบรกหลัง"
        : "ตรวจเช็คและหล่อลื่นสายคันเร่ง",
      category: "body",
      priority: "low",
      action_required: "check_and_lubricate",
      include_in_first_service: true,
      applicable_variants: [],
      estimated_price: 80,
      interval_km: 4000,
      interval_months: 6,
      note: "เช็คระยะฟรีคันเร่ง (2-6 มม.) ไม่ให้ฝืดหรือค้าง และหล่อลื่นสายสลิง",
      supported_options: [
        { grade: "หล่อลื่นและตั้งระยะฟรีสายเดิม", estimated_price: 80, interval_km: 4000, interval_months: 6 },
        { grade: "เปลี่ยนสายคันเร่งแท้ศูนย์", estimated_price: 280, interval_km: 24000, interval_months: 24 },
        { grade: "เปลี่ยนสายคันเร่งอะไหล่เทียบมาตรฐาน", estimated_price: 160, interval_km: 20000, interval_months: 24 },
      ],
    };
    if (brakeIdx !== -1) {
      entry.maintenance_parts.splice(brakeIdx, 0, cableItem);
    } else {
      entry.maintenance_parts.push(cableItem);
    }
  }

  // เช็คว่ารถคลัตช์เปียก (กึ่งออโต้ / คลัตช์มือ) มี CLUTCH_PLATES (ชุดแผ่นคลัตช์) หรือยัง
  if (isWetClutch && !entry.maintenance_parts.some((p) => p.part_id === "CLUTCH_PLATES")) {
    const isSemiAuto = entry.specs.transmission.toLowerCase().includes("semi-auto");
    const insertIdx = entry.maintenance_parts.findIndex(
      (p) => p.part_id === "CLUTCH_CABLE" || p.part_id === "CABLES_ADJUST"
    );
    const clutchPart = {
      part_id: "CLUTCH_PLATES",
      name: isSemiAuto
        ? "ตรวจเช็ค/เปลี่ยนชุดผ้าคลัตช์และก้อนคลัตช์แรงเหวี่ยง"
        : "ตรวจเช็ค/เปลี่ยนชุดแผ่นคลัตช์และสปริงคลัตช์",
      category: "driveTrain",
      priority: "low",
      action_required: "check_or_replace",
      include_in_first_service: false,
      applicable_variants: [],
      estimated_price: isSemiAuto ? 850 : 950,
      interval_km: 24000,
      interval_months: 24,
      note: "ตรวจเช็คอาการคลัตช์ลื่น ออกตัวอืด หรือรอบพุ่งแต่รถไม่เดิน (อายุขึ้นอยู่กับลักษณะการขับขี่)",
      supported_options: [
        {
          grade: "ชุดแผ่นคลัตช์แท้ศูนย์ (OEM)",
          estimated_price: isSemiAuto ? 850 : 950,
          interval_km: 24000,
          interval_months: 24,
        },
        {
          grade: "ชุดแผ่นคลัตช์ทดแทนมาตรฐาน (เช่น FCC / แบรนด์เทียบ OEM)",
          estimated_price: isSemiAuto ? 550 : 650,
          interval_km: 20000,
          interval_months: 24,
        },
      ],
    };
    if (insertIdx !== -1) {
      entry.maintenance_parts.splice(insertIdx + 1, 0, clutchPart);
    } else {
      entry.maintenance_parts.push(clutchPart);
    }
  }

  // เติมตัวเลือกแท้ศูนย์ vs อะไหล่ทดแทน/อัปเกรด ให้ยืดหยุ่นครบทุกหมวด
  for (const part of entry.maintenance_parts) {
    const basePrice = part.estimated_price || 200;
    const baseKm = part.interval_km;
    const baseMonths = part.interval_months;

    switch (part.part_id) {
      case "OIL_ENGINE": {
        const jaso = isScooter ? "JASO MB" : "JASO MA2";
        const viscStd = brand === "Honda" ? "10W-30" : "10W-40";
        if (!part.supported_options.some((o) => o.grade.includes("แบรนด์ทดแทน"))) {
          part.supported_options = [
            {
              grade: `กึ่งสังเคราะห์ แท้ศูนย์ (${jaso} ${viscStd})`,
              estimated_price: part.supported_options[0]?.estimated_price ?? basePrice,
              interval_km: part.supported_options[0]?.interval_km ?? 4000,
              interval_months: 6,
            },
            {
              grade: `สังเคราะห์แท้ 100% แบรนด์ชั้นนำ/ศูนย์ (${jaso} 10W-40 เช่น Motul/Shell/PTT)`,
              estimated_price: part.supported_options[1]?.estimated_price ?? basePrice + 140,
              interval_km: part.supported_options[1]?.interval_km ?? 5000,
              interval_months: 6,
            },
            {
              grade: `น้ำมันเครื่องแบรนด์ทดแทนมาตรฐาน (${jaso} เปลี่ยนถ่ายไว)`,
              estimated_price: Math.max(120, basePrice - 30),
              interval_km: 3000,
              interval_months: 4,
            },
          ];
        }
        break;
      }

      case "OIL_GEAR": {
        const oemName = brand === "Honda" ? "แท้ศูนย์ Pro Honda (SAE 10W-30)" : "แท้ศูนย์ Yamalube Gear Oil";
        part.supported_options = [
          {
            grade: oemName,
            estimated_price: basePrice,
            interval_km: baseKm || 8000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "น้ำมันเฟืองท้ายแบรนด์ทดแทน (เช่น Motul / Liqui Moly / PTT)",
            estimated_price: basePrice + 30,
            interval_km: baseKm || 8000,
            interval_months: baseMonths || 12,
          },
        ];
        break;
      }

      case "OIL_FILTER": {
        part.supported_options = [
          {
            grade: `ไส้กรองแท้ศูนย์ ${brand} (OEM)`,
            estimated_price: basePrice,
            interval_km: baseKm || 8000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "ไส้กรองเทียบมาตรฐาน (เช่น Full / Sakura)",
            estimated_price: Math.max(60, Math.round(basePrice * 0.6)),
            interval_km: baseKm || 8000,
            interval_months: baseMonths || 12,
          },
        ];
        break;
      }

      case "COOLANT": {
        part.supported_options = [
          {
            grade: `น้ำยาหล่อเย็นแท้ศูนย์ ${brand} (Pre-mixed)`,
            estimated_price: basePrice,
            interval_km: baseKm || 24000,
            interval_months: baseMonths || 24,
          },
          {
            grade: "น้ำยาหล่อเย็นทดแทนเกรดพรีเมียม (เช่น Motul Motocool / Prestone)",
            estimated_price: basePrice + 120,
            interval_km: baseKm || 24000,
            interval_months: baseMonths || 24,
          },
        ];
        break;
      }

      case "AIR_FILTER": {
        part.supported_options = [
          {
            grade: `ไส้กรองอากาศแท้ศูนย์ ${brand} (OEM)`,
            estimated_price: basePrice,
            interval_km: baseKm || 15000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "ไส้กรองอากาศเทียบมาตรฐาน มอก.",
            estimated_price: Math.max(100, Math.round(basePrice * 0.65)),
            interval_km: 12000,
            interval_months: 12,
          },
          {
            grade: "กรองแต่งสแตนเลส/ผ้า (ถอดล้างทำความสะอาดซ้ำได้)",
            estimated_price: basePrice + 350,
            interval_km: 6000,
            interval_months: 6,
          },
        ];
        break;
      }

      case "CVT_AIR_FILTER": {
        part.supported_options = [
          {
            grade: "เป่าฝุ่น/ซักล้างฟองน้ำเดิม (หากยังไม่เปื่อยขาด)",
            estimated_price: 50,
            interval_km: 5000,
            interval_months: 6,
          },
          {
            grade: "ฟองน้ำกรองชุดข้างแท้ศูนย์ Yamaha",
            estimated_price: basePrice,
            interval_km: 10000,
            interval_months: 12,
          },
          {
            grade: "ฟองน้ำกรองชุดข้างอะไหล่เทียบ",
            estimated_price: Math.max(60, Math.round(basePrice * 0.65)),
            interval_km: 8000,
            interval_months: 12,
          },
        ];
        break;
      }

      case "SPARK_PLUG": {
        const stdCode = part.supported_options[0]?.grade || "หัวเทียนมาตรฐานติดรถ (NGK / Denso)";
        part.supported_options = [
          {
            grade: `มาตรฐานติดรถ (${stdCode})`,
            estimated_price: basePrice,
            interval_km: baseKm || 8000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "หัวเทียนเทียบเบอร์ตรงรุ่น (Denso / NGK Standard)",
            estimated_price: Math.max(80, Math.round(basePrice * 0.85)),
            interval_km: baseKm || 8000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "หัวเทียนเข็ม อิริเดียม/แพลทินัม (NGK Iridium / G-Power อายุยาวขึ้น)",
            estimated_price: Math.max(380, basePrice + 280),
            interval_km: 20000,
            interval_months: 24,
          },
        ];
        break;
      }

      case "V_BELT":
      case "V_BELT_STD": {
        part.supported_options = [
          {
            grade: `สายพานแท้ศูนย์ ${brand} + เม็ดตุ้มแท้ (OEM)`,
            estimated_price: basePrice,
            interval_km: baseKm || 24000,
            interval_months: baseMonths || 24,
          },
          {
            grade: "สายพานทดแทนคุณภาพสูง (เช่น Bando / Gates / Michelin) + เม็ดเทียบ",
            estimated_price: Math.round(basePrice * 0.72),
            interval_km: 20000,
            interval_months: 24,
          },
        ];
        break;
      }

      case "V_BELT_YECVT": {
        part.supported_options = [
          {
            grade: "สายพานแท้ศูนย์ NMAX Tech MAX (YECVT OEM)",
            estimated_price: basePrice,
            interval_km: baseKm || 25000,
            interval_months: baseMonths || 24,
          },
          {
            grade: "สายพานทดแทนสเปค YECVT",
            estimated_price: Math.round(basePrice * 0.75),
            interval_km: 20000,
            interval_months: 24,
          },
        ];
        break;
      }

      case "CHAIN_SPROCKET": {
        const specLabel = part.supported_options[0]?.grade || "สเปคเดิมติดรถ";
        part.supported_options = [
          {
            grade: `ชุดแท้ศูนย์ / มาตรฐาน มอก. (${specLabel} เช่น DID / พระอาทิตย์)`,
            estimated_price: basePrice,
            interval_km: baseKm || 20000,
            interval_months: baseMonths || 24,
          },
          {
            grade: "ชุดอัปเกรด โซ่ข้อหนา / โซ่ O-Ring, X-Ring (เช่น DID / RK ทนทานสูง)",
            estimated_price: basePrice + 650,
            interval_km: 28000,
            interval_months: 30,
          },
        ];
        break;
      }

      case "BRAKE_PAD_FRONT":
      case "BRAKE_PAD_REAR": {
        part.supported_options = [
          {
            grade: `ผ้าดิสก์เบรกแท้ศูนย์ ${brand} (OEM)`,
            estimated_price: basePrice,
            interval_km: baseKm || 12000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "ผ้าดิสก์เบรกทดแทนมาตรฐาน มอก. (เช่น Bendix / Compact / Nikko)",
            estimated_price: Math.max(120, Math.round(basePrice * 0.65)),
            interval_km: 10000,
            interval_months: 12,
          },
          {
            grade: "ผ้าดิสก์เบรกเกรดเซรามิก/ซินเตอร์ (เช่น Bendix Metal King / EBC / Brembo)",
            estimated_price: basePrice + 250,
            interval_km: 15000,
            interval_months: 18,
          },
        ];
        break;
      }

      case "BRAKE_SHOE_FRONT":
      case "BRAKE_SHOE_REAR": {
        part.supported_options = [
          {
            grade: `ผ้าเบรกก้ามปู (ดรัม) แท้ศูนย์ ${brand}`,
            estimated_price: basePrice,
            interval_km: baseKm || 12000,
            interval_months: baseMonths || 12,
          },
          {
            grade: "ผ้าเบรกก้ามปูทดแทนมาตรฐาน มอก. (เช่น Bendix / Compact / Yasaki)",
            estimated_price: Math.max(100, Math.round(basePrice * 0.65)),
            interval_km: 10000,
            interval_months: 12,
          },
        ];
        break;
      }

      case "BRAKE_FLUID": {
        const isAbs = part.name.includes("ABS") || entry.specs.front_brake.includes("ABS");
        part.supported_options = [
          {
            grade: isAbs ? "น้ำมันเบรกมาตรฐาน DOT 4 (แท้ศูนย์ / Bendix)" : "น้ำมันเบรกมาตรฐาน DOT 3 / DOT 4 (แท้ศูนย์ / Bendix)",
            estimated_price: basePrice,
            interval_km: baseKm || 24000,
            interval_months: 24,
          },
          {
            grade: "น้ำมันเบรกเกรดทนความร้อนสูง DOT 4 / DOT 5.1 (เช่น Motul / ATE / Brembo)",
            estimated_price: basePrice + 150,
            interval_km: baseKm || 24000,
            interval_months: 24,
          },
        ];
        break;
      }

      case "FORK_OIL_SEALS": {
        part.supported_options = [
          {
            grade: `ซีลโช้คแท้ศูนย์ ${brand} + น้ำมันโช้คมาตรฐาน`,
            estimated_price: basePrice,
            interval_km: baseKm || 24000,
            interval_months: 24,
          },
          {
            grade: "ซีลเทียบเกรด OEM (NOK) + น้ำมันโช้คอัปเกรด (เช่น YSS / Motul Fork Oil)",
            estimated_price: basePrice + 100,
            interval_km: baseKm || 24000,
            interval_months: 24,
          },
        ];
        break;
      }

      case "REAR_SHOCK": {
        part.supported_options = [
          {
            grade: "ตรวจเช็คการรั่วซึมและบูชโช้คเดิมติดรถ",
            estimated_price: 0,
            interval_km: 12000,
            interval_months: 12,
          },
          {
            grade: `เปลี่ยนโช้คอัพหลังแท้ศูนย์ ${brand} (OEM)`,
            estimated_price: model.includes("NMAX") || model.includes("PCX") ? 2200 : 1400,
            interval_km: 30000,
            interval_months: 36,
          },
          {
            grade: "เปลี่ยนโช้คอัพหลังทดแทน/อัปเกรด (เช่น YSS / Profender / Gazi)",
            estimated_price: model.includes("NMAX") || model.includes("PCX") ? 3500 : 1900,
            interval_km: 30000,
            interval_months: 36,
          },
        ];
        break;
      }

      case "TIRES": {
        const isTube = model === "Wave110i";
        part.supported_options = [
          {
            grade: isTube
              ? "ยางนอก+ยางใน มาตรฐานติดรถ (เช่น IRC / Vee Rubber / Camel)"
              : "ยาง Tubeless มาตรฐานติดรถ (เช่น IRC / Dunlop / Vee Rubber)",
            estimated_price: basePrice,
            interval_km: baseKm || 16000,
            interval_months: 24,
          },
          {
            grade: isTube
              ? "ยางนอก+ยางใน เกรดพรีเมียมเกาะถนนสูง (เช่น Michelin City Extra / Pirelli)"
              : "ยาง Tubeless เกรดพรีเมียมเกาะถนน/รีดน้ำสูง (เช่น Michelin City Grip 2 / Pilot Street 2 / Pirelli)",
            estimated_price: Math.round(basePrice * 1.45),
            interval_km: 20000,
            interval_months: 30,
          },
        ];
        break;
      }

      case "BATTERY": {
        part.supported_options = [
          {
            grade: "แบตเตอรี่แห้งแท้ศูนย์ / Yuasa ตรงสเปคโรงงาน",
            estimated_price: basePrice,
            interval_km: null,
            interval_months: 24,
          },
          {
            grade: "แบตเตอรี่แห้งทดแทนมาตรฐาน มอก. (เช่น GS / FB / RR / OD)",
            estimated_price: Math.max(420, Math.round(basePrice * 0.78)),
            interval_km: null,
            interval_months: 18,
          },
        ];
        break;
      }

      case "SMART_KEY_BATTERY": {
        part.supported_options = [
          {
            grade: "ถ่านกระดุม CR2032 แบรนด์มาตรฐาน (Panasonic / Maxell / Energizer / Renata)",
            estimated_price: basePrice,
            interval_km: null,
            interval_months: 18,
          },
        ];
        break;
      }

      case "FUEL_FILTER": {
        part.supported_options = [
          {
            grade: `ไส้กรองปั๊มติ๊กแท้ศูนย์ ${brand}`,
            estimated_price: basePrice,
            interval_km: baseKm || 24000,
            interval_months: 24,
          },
          {
            grade: "ไส้กรองปั๊มติ๊กอะไหล่เทียบตรงรุ่น",
            estimated_price: Math.max(120, Math.round(basePrice * 0.6)),
            interval_km: 20000,
            interval_months: 24,
          },
        ];
        break;
      }

      case "WHEEL_STEERING_BEARINGS": {
        part.supported_options = [
          {
            grade: "ตรวจเช็คระยะคลอนและอัดจาระบี",
            estimated_price: 100,
            interval_km: 12000,
            interval_months: 12,
          },
          {
            grade: "เปลี่ยนลูกปืนแท้ศูนย์ / แบรนด์มาตรฐานสากล (SKF / NTN / NSK / Koyo)",
            estimated_price: basePrice,
            interval_km: 24000,
            interval_months: 24,
          },
        ];
        break;
      }

      default:
        break;
    }
  }
}

fs.writeFileSync(jsonPath, JSON.stringify(expandedDataset, null, 2) + "\n", "utf8");
console.log(`✅ อัปเกรดสำเร็จ: รวม ${expandedDataset.length} กลุ่มรุ่น-ปี`);
