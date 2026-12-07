import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// ตัวกรอง Input มาตรฐานเพื่อบังคับชนิดข้อมูลให้ถูกต้องตั้งแต่จังหวะพิมพ์
class AppInputFormatters {
  AppInputFormatters._();

  /// รับเฉพาะตัวเลขจำนวนเต็ม 0-9 เท่านั้น (เช่น เลขไมล์)
  static List<TextInputFormatter> digitsOnly({int maxDigits = 6}) {
    return [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(maxDigits),
    ];
  }

  /// รับเฉพาะตัวเลขทศนิยมบวก (เช่น ราคา บาท, จำนวนลิตร) ไม่ยอมให้พิมพ์ตัวอักษรหรือจุดซ้ำ
  static List<TextInputFormatter> decimal({
    int maxWholeDigits = 6,
    int maxDecimalDigits = 2,
  }) {
    final pattern = RegExp(
      '^\\d{0,$maxWholeDigits}(\\.\\d{0,$maxDecimalDigits})?\$',
    );
    return [
      TextInputFormatter.withFunction((oldValue, newValue) {
        final text = newValue.text;
        if (text.isEmpty) return newValue;
        if (pattern.hasMatch(text)) return newValue;
        return oldValue;
      }),
    ];
  }

  /// ป้องกันการขึ้นบรรทัดใหม่ในช่องข้อความบรรทัดเดียว (เช่น ป้ายทะเบียน)
  static List<TextInputFormatter> singleLine({int maxLength = 50}) {
    return [
      FilteringTextInputFormatter.deny(RegExp(r'[\n\r\t]')),
      LengthLimitingTextInputFormatter(maxLength),
    ];
  }
}

/// ตัวช่วยสร้างข้อความตัวอย่าง (Placeholder / Hint) ให้ตรงกับรายการที่กำลังดำเนินการจริง
class InputHintHelper {
  InputHintHelper._();

  static String specHintForType(String? rawType) {
    final t = (rawType ?? '').trim().toLowerCase();
    if (t.isEmpty) {
      return 'เช่น อะไหล่แท้ศูนย์ หรือระบุยี่ห้อ/รุ่นที่ใช้จริง';
    }
    if (t.contains('เฟืองท้าย') || t.contains('เกียร์')) {
      return 'เช่น น้ำมันเฟืองท้ายแท้ศูนย์ 85W-140 (120 มล.)';
    }
    if (t.contains('น้ำมันเครื่อง')) {
      return 'เช่น สังเคราะห์แท้ 10W-40 (0.8 ลิตร), Shell Advance Ultra';
    }
    if (t.contains('หล่อเย็น') || t.contains('หม้อน้ำ')) {
      return 'เช่น น้ำยาหล่อเย็นแท้ศูนย์ Premix ไม่ต้องผสมน้ำ';
    }
    if (t.contains('น้ำมันเบรก')) {
      return 'เช่น น้ำมันเบรกสังเคราะห์ DOT 3 / DOT 4';
    }
    if (t.contains('ผ้าเบรก') ||
        t.contains('ก้ามเบรก') ||
        t.contains('จานเบรก')) {
      return 'เช่น ผ้าเบรกหน้าแท้ศูนย์ หรือ Bendix General CT';
    }
    if (t.contains('ยาง') || t.contains('ล้อ')) {
      return 'เช่น Michelin City Extra หน้า 90/90-14 หลัง 100/90-14';
    }
    if (t.contains('หัวเทียน')) {
      return 'เช่น NGK CPR8EA-9 หรือ NGK Iridium';
    }
    if (t.contains('กรองอากาศ')) {
      return 'เช่น ไส้กรองอากาศแท้ศูนย์ตรงรุ่น';
    }
    if (t.contains('กรองน้ำมัน')) {
      return 'เช่น ไส้กรองน้ำมันเครื่องแท้ศูนย์ + โอริงฝาครอบ';
    }
    if (t.contains('สายพาน') || t.contains('ชุดข้าง') || t.contains('cvt')) {
      return 'เช่น สายพานแท้ศูนย์ + เม็ดตุ้มถ่วงน้ำหนักตรงสเปค';
    }
    if (t.contains('โซ่') || t.contains('สเตอร์')) {
      return 'เช่น ชุดโซ่-สเตอร์ DID 428 ข้อหนา 14-42 ฟัน';
    }
    if (t.contains('แบต') || t.contains('รีโมท')) {
      return 'เช่น Yuasa YTZ6V (12V 5Ah) หรือถ่านรีโมท CR2032';
    }
    if (t.contains('โช้ค') || t.contains('ซีล')) {
      return 'เช่น น้ำมันโช้คหน้า Fork Oil + ซีลกันฝุ่นแท้ศูนย์';
    }
    if (t.contains('วาล์ว') || t.contains('ลิ้นเร่ง') || t.contains('หัวฉีด')) {
      return 'เช่น ตั้งระยะห่างวาล์วตามสเปค + ล้างเรือนลิ้นเร่ง';
    }
    if (t.contains('เช็คระยะ')) {
      return 'เช่น เช็คระยะตามตารางคู่มือศูนย์บริการ';
    }
    return 'เช่น ระบุยี่ห้อ รุ่น หรือเกรดอะไหล่ที่เลือกใช้จริง';
  }

  static String noteHintForType({required bool isDoc, String? rawType}) {
    final t = (rawType ?? '').trim().toLowerCase();
    if (isDoc) {
      if (t.contains('พ.ร.บ')) {
        return 'เช่น ต่อ พ.ร.บ. ออนไลน์ คุ้มครอง 1 ปี เก็บไฟล์กรมธรรม์ไว้แล้ว';
      }
      if (t.contains('ภาษี')) {
        return 'เช่น ต่อภาษีประจำปีผ่านเว็บกรมการขนส่ง รอรับป้ายวงกลม';
      }
      if (t.contains('ใบขับขี่')) {
        return 'เช่น ต่ออายุใบขับขี่จักรยานยนต์ส่วนบุคคล 5 ปี ที่ขนส่ง';
      }
      if (t.contains('ตรวจสภาพ')) {
        return 'เช่น ตรวจสภาพรถ ตรอ. ผ่านเรียบร้อย สำหรับยื่นต่อภาษี';
      }
      if (t.contains('ประกัน')) {
        return 'เช่น ประกันรถหาย / ชั้น 3+ ทุนประกัน 10,000 บาท';
      }
      return 'เช่น ช่องทางที่ต่ออายุ เลขที่เอกสาร หรือสถานที่ดำเนินการ';
    }

    if (t.contains('น้ำมันเครื่อง') || t.contains('เฟืองท้าย')) {
      return 'เช่น ถ่ายพร้อมเปลี่ยนแหวนรองน็อตถ่ายที่ศูนย์บริการ';
    }
    if (t.contains('ยาง') || t.contains('ล้อ')) {
      return 'เช่น เปลี่ยนยางคู่หน้า-หลัง พร้อมจุ๊บลมใหม่ เติมลม 29/33 PSI';
    }
    if (t.contains('เบรก')) {
      return 'เช่น เปลี่ยนผ้าเบรกหน้า พร้อมทำความสะอาดลูกสูบปั๊มเบรก';
    }
    if (t.contains('สายพาน') || t.contains('ชุดข้าง') || t.contains('cvt')) {
      return 'เช่น ล้างฝุ่นชุดข้าง อัดจาระบีใหม่ อาการออกตัวสั่นหายแล้ว';
    }
    if (t.contains('โซ่') || t.contains('สเตอร์')) {
      return 'เช่น ล้างโซ่ เคลือบจาระบีขาว ตั้งระยะหย่อนโซ่ 25 มม.';
    }
    if (t.contains('แบต')) {
      return 'เช่น เปลี่ยนแบตลูกใหม่ วัดไฟชาร์จปกติ 14.2V รับประกัน 6 เดือน';
    }
    if (t.contains('หัวเทียน') || t.contains('กรอง')) {
      return 'เช่น เปลี่ยนอะไหล่ใหม่ เครื่องเดินเรียบ สตาร์ทติดง่ายขึ้น';
    }
    if (t.contains('โช้ค')) {
      return 'เช่น เซ็ตน้ำมันโช้คหน้าใหม่ แก้อาการรั่วซึม';
    }
    if (t.contains('เช็คระยะ')) {
      return 'เช่น เช็คระยะที่ศูนย์บริการ ตรวจน็อตจุดสำคัญและระบบไฟครบ';
    }
    return 'เช่น ชื่อร้าน/ศูนย์บริการ อาการก่อนซ่อม หรือระยะรับประกันงาน';
  }

  static const Map<String, double> _fallbackPriceByPartId = {
    'OIL_ENGINE': 220,
    'OIL_GEAR': 90,
    'BRAKE_FLUID': 150,
    'SPARK_PLUG': 150,
    'BATTERY': 650,
    'TIRES': 1600,
    'BRAKE_PAD_FRONT': 280,
    'BRAKE_PAD_REAR': 280,
    'BRAKE_SHOE_FRONT': 220,
    'BRAKE_SHOE_REAR': 220,
    'AIR_FILTER': 220,
    'OIL_FILTER': 120,
    'COOLANT': 180,
    'CHAIN_SPROCKET': 950,
    'V_BELT': 650,
    'V_BELT_STD': 650,
    'V_BELT_YECVT': 750,
    'FORK_OIL_SEALS': 450,
  };

  /// คำนวณราคาพยากรณ์สำหรับใช้แสดงเป็น Placeholder และใช้เป็นค่าอัตโนมัติเมื่อผู้ใช้เว้นว่าง
  static double? resolvePredictedPrice({
    required bool isDoc,
    String? rawType,
    String? partId,
    double? optionPrice,
    double? partPrice,
    double? savedReminderPrice,
  }) {
    if (optionPrice != null && optionPrice > 0) return optionPrice;
    if (savedReminderPrice != null && savedReminderPrice >= 0) {
      return savedReminderPrice;
    }
    if (partPrice != null && partPrice > 0) return partPrice;
    if (partId != null && _fallbackPriceByPartId.containsKey(partId)) {
      return _fallbackPriceByPartId[partId];
    }

    final t = (rawType ?? '').trim().toLowerCase();
    if (t.isEmpty) return null;

    if (isDoc) {
      if (t.contains('พ.ร.บ')) return 323.14;
      if (t.contains('ภาษี')) return 100;
      if (t.contains('ตรวจสภาพ')) return 60;
      if (t.contains('ใบขับขี่')) return 205;
      if (t.contains('ประกัน')) return 1500;
      return null;
    }

    if (t.contains('เฟืองท้าย') || t.contains('เกียร์')) return 90;
    if (t.contains('น้ำมันเครื่อง')) return 220;
    if (t.contains('ยาง')) return 1600;
    if (t.contains('เบรก')) return 280;
    if (t.contains('หัวเทียน')) return 150;
    if (t.contains('กรอง')) return 180;
    if (t.contains('สายพาน')) return 650;
    if (t.contains('โซ่') || t.contains('สเตอร์')) return 950;
    if (t.contains('แบต')) return 650;
    if (t.contains('หล่อเย็น')) return 180;
    if (t.contains('โช้ค')) return 450;
    if (t.contains('เช็คระยะ')) return 300;
    return null;
  }

  /// ข้อความ Placeholder ตัวอย่างราคาสำหรับช่องกรอกค่าใช้จ่าย
  static String predictedPricePlaceholder(double? predictedPrice) {
    if (predictedPrice != null && predictedPrice > 0) {
      final fmt = NumberFormat('#,##0.##');
      return 'เช่น ${fmt.format(predictedPrice)}';
    }
    if (predictedPrice == 0) {
      return 'เช่น 0';
    }
    return 'เว้นว่างหรือกรอก 0 หากไม่มีค่าใช้จ่าย';
  }

  static String costHintForType({
    required bool isDoc,
    String? rawType,
    double? catalogEstimate,
  }) {
    final predicted = resolvePredictedPrice(
      isDoc: isDoc,
      rawType: rawType,
      partPrice: catalogEstimate,
    );
    return predictedPricePlaceholder(predicted);
  }

  static String nextKmHint({required int baseKm, int? intervalKm}) {
    final fmt = NumberFormat('#,###');
    final step = (intervalKm != null && intervalKm > 0) ? intervalKm : 4000;
    final sample = baseKm > 0 ? baseKm + step : step;
    return 'เช่น ${fmt.format(sample)}';
  }
}
