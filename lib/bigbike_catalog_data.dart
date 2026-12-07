import 'motorcycle_catalog_model.dart';

/// ข้อมูลสเปคและตารางบำรุงรักษารถบิ๊กไบค์มาตรฐานในประเทศไทย (ใช้เสริมร่วมกับ Firestore `motodata` ทันที)
class BuiltInBigBikeCatalog {
  static final List<Map<String, dynamic>> entries = [
    {
      'brand': 'Honda',
      'model': 'CBR650R',
      'years': ['2021', '2022', '2023', '2024'],
      'specs': {
        'transmission': 'Manual (6-Speed)',
        'cooling_system': 'Liquid-cooled',
        'engine_cc': 649,
        'supported_fuels': ['Gasohol 95', 'Gasohol 91', 'E20'],
        'oil_capacity_liters': 2.3,
        'oil_capacity_with_filter_liters': 2.6,
        'gear_oil_capacity_liters': null,
        'has_oil_filter': true,
        'has_coolant': true,
        'has_smart_key': false,
        'variants': ['Standard (ABS)', 'E-Clutch (ABS)'],
        'front_brake': 'Dual Disc (ABS)',
        'rear_brake': 'Single Disc (ABS)',
        'tire_pressure_psi': {'front': 36, 'rear_solo': 42, 'rear_pillion': 42},
        'first_service_km': 1000,
        'year_note':
            'เครื่องยนต์ 4 สูบเรียง 649 ซีซี ใช้น้ำมันเครื่องมาตรฐาน JASO MA/MA2 (10W-30 หรือ 10W-40)',
      },
      'maintenance_parts': _sportManualBigBikeParts(
        oilPrice: 1250,
        oilIntervalKm: 12000,
        sparkCountNote: 'หัวเทียน Iridium 4 หัว',
        sparkPrice: 2200,
        tirePrice: 9500,
        chainPrice: 4800,
        valveKm: 24000,
      ),
    },
    {
      'brand': 'Honda',
      'model': 'CB500X',
      'years': ['2021', '2022', '2023'],
      'specs': {
        'transmission': 'Manual (6-Speed)',
        'cooling_system': 'Liquid-cooled',
        'engine_cc': 471,
        'supported_fuels': ['Gasohol 95', 'Gasohol 91', 'E20'],
        'oil_capacity_liters': 2.5,
        'oil_capacity_with_filter_liters': 2.7,
        'gear_oil_capacity_liters': null,
        'has_oil_filter': true,
        'has_coolant': true,
        'has_smart_key': false,
        'variants': ['ABS'],
        'front_brake': 'Dual Disc (ABS)',
        'rear_brake': 'Single Disc (ABS)',
        'tire_pressure_psi': {'front': 33, 'rear_solo': 41, 'rear_pillion': 41},
        'first_service_km': 1000,
        'year_note':
            'รถบิ๊กไบค์ทัวริ่งแอดเวนเจอร์ 2 สูบเรียง 471 ซีซี ประหยัดและดูแลรักษาง่าย',
      },
      'maintenance_parts': _sportManualBigBikeParts(
        oilPrice: 980,
        oilIntervalKm: 12000,
        sparkCountNote: 'หัวเทียน 2 หัว',
        sparkPrice: 900,
        tirePrice: 7800,
        chainPrice: 3900,
        valveKm: 24000,
      ),
    },
    {
      'brand': 'Yamaha',
      'model': 'MT-07',
      'years': ['2021', '2022', '2023', '2024'],
      'specs': {
        'transmission': 'Manual (6-Speed)',
        'cooling_system': 'Liquid-cooled',
        'engine_cc': 689,
        'supported_fuels': ['Gasohol 95', 'Gasohol 91', 'E20'],
        'oil_capacity_liters': 2.3,
        'oil_capacity_with_filter_liters': 2.6,
        'gear_oil_capacity_liters': null,
        'has_oil_filter': true,
        'has_coolant': true,
        'has_smart_key': false,
        'variants': ['ABS'],
        'front_brake': 'Dual Disc (ABS)',
        'rear_brake': 'Single Disc (ABS)',
        'tire_pressure_psi': {'front': 33, 'rear_solo': 36, 'rear_pillion': 36},
        'first_service_km': 1000,
        'year_note':
            'เครื่องยนต์ CP2 Crossplane 689 ซีซี แรงบิดสูง ใช้น้ำมันเครื่องสังเคราะห์แท้ JASO MA2',
      },
      'maintenance_parts': _sportManualBigBikeParts(
        oilPrice: 1200,
        oilIntervalKm: 10000,
        sparkCountNote: 'หัวเทียน 2 หัว',
        sparkPrice: 950,
        tirePrice: 9200,
        chainPrice: 4500,
        valveKm: 40000,
      ),
    },
    {
      'brand': 'Yamaha',
      'model': 'XMAX 300',
      'years': ['2022', '2023', '2024'],
      'specs': {
        'transmission': 'Automatic (CVT)',
        'cooling_system': 'Liquid-cooled',
        'engine_cc': 292,
        'supported_fuels': ['Gasohol 95', 'Gasohol 91', 'E20'],
        'oil_capacity_liters': 1.5,
        'oil_capacity_with_filter_liters': 1.6,
        'gear_oil_capacity_liters': 0.2,
        'has_oil_filter': true,
        'has_coolant': true,
        'has_smart_key': true,
        'variants': ['Connected (ABS)', 'Tech MAX (ABS)'],
        'front_brake': 'Single Disc (ABS)',
        'rear_brake': 'Single Disc (ABS)',
        'tire_pressure_psi': {'front': 29, 'rear_solo': 33, 'rear_pillion': 36},
        'first_service_km': 1000,
        'year_note':
            'บิ๊กสกู๊ตเตอร์พิกัด 300 ซีซี มีไส้กรองน้ำมันเครื่องและระบบควบคุมการลื่นไถล TCS',
      },
      'maintenance_parts': [
        {
          'part_id': 'OIL_ENGINE',
          'name': 'น้ำมันเครื่อง',
          'category': 'fluids',
          'priority': 'high',
          'action_required': 'replace',
          'include_in_first_service': true,
          'applicable_variants': [],
          'estimated_price': 550,
          'interval_km': 5000,
          'interval_months': 6,
          'note': 'ความจุ 1.5–1.6 ลิตร มาตรฐาน JASO MB 10W-40',
          'supported_options': [
            {
              'grade': 'สังเคราะห์แท้ 100% Yamalube RS4GP / Scooter (10W-40)',
              'estimated_price': 550,
              'interval_km': 5000,
              'interval_months': 6,
            },
          ],
        },
        {
          'part_id': 'OIL_FILTER',
          'name': 'ไส้กรองน้ำมันเครื่อง',
          'category': 'engine',
          'priority': 'high',
          'action_required': 'replace',
          'include_in_first_service': true,
          'applicable_variants': [],
          'estimated_price': 220,
          'interval_km': 10000,
          'interval_months': 12,
          'note': 'เปลี่ยนพร้อมถ่ายน้ำมันเครื่องทุกรอบที่ 2',
          'supported_options': [],
        },
        {
          'part_id': 'OIL_GEAR',
          'name': 'น้ำมันเฟืองท้าย',
          'category': 'fluids',
          'priority': 'medium',
          'action_required': 'replace',
          'include_in_first_service': true,
          'applicable_variants': [],
          'estimated_price': 150,
          'interval_km': 10000,
          'interval_months': 12,
          'note': 'ความจุ 200 มล.',
          'supported_options': [],
        },
        {
          'part_id': 'AIR_FILTER',
          'name': 'ไส้กรองอากาศ',
          'category': 'engine',
          'priority': 'medium',
          'action_required': 'replace',
          'include_in_first_service': false,
          'applicable_variants': [],
          'estimated_price': 380,
          'interval_km': 15000,
          'interval_months': 18,
          'note': 'กรองอากาศเครื่องยนต์และกรองห้องสายพาน CVT',
          'supported_options': [],
        },
        {
          'part_id': 'V_BELT',
          'name': 'สายพาน (V-Belt) และเม็ดตุ้มแรงเหวี่ยง',
          'category': 'driveTrain',
          'priority': 'high',
          'action_required': 'replace',
          'include_in_first_service': false,
          'applicable_variants': [],
          'estimated_price': 1850,
          'interval_km': 20000,
          'interval_months': 24,
          'note': 'เปลี่ยนสายพาน V-Belt แท้ศูนย์ทุก 20,000 กม.',
          'supported_options': [],
        },
        {
          'part_id': 'BRAKE_PAD_FRONT',
          'name': 'ผ้าเบรกหน้า-หลัง (ดิสก์ ABS)',
          'category': 'braking',
          'priority': 'high',
          'action_required': 'inspect_or_replace',
          'include_in_first_service': false,
          'applicable_variants': [],
          'estimated_price': 950,
          'interval_km': 15000,
          'interval_months': 18,
          'note': 'ตรวจความหนาผ้าเบรกและระดับน้ำมันเบรก DOT 4',
          'supported_options': [],
        },
        {
          'part_id': 'VALVE_CLEARANCE',
          'name': 'ตรวจเช็ค/ตั้งระยะห่างวาล์ว',
          'category': 'engine',
          'priority': 'medium',
          'action_required': 'inspect_or_adjust',
          'include_in_first_service': false,
          'applicable_variants': [],
          'estimated_price': 800,
          'interval_km': 20000,
          'interval_months': 24,
          'note': 'ตั้งระยะห่างวาล์วไอดี-ไอเสียตามคู่มือ',
          'supported_options': [],
        },
        {
          'part_id': 'TIRES',
          'name': 'ยางนอก (หน้า-หลัง)',
          'category': 'wheelsTires',
          'priority': 'high',
          'action_required': 'inspect_or_replace',
          'include_in_first_service': false,
          'applicable_variants': [],
          'estimated_price': 4800,
          'interval_km': 20000,
          'interval_months': 24,
          'note': 'เช็คลมยาง หน้า 29 / หลัง 33–36 PSI',
          'supported_options': [],
        },
        {
          'part_id': 'BATTERY',
          'name': 'แบตเตอรี่ 12V และระบบไฟ',
          'category': 'electrical',
          'priority': 'medium',
          'action_required': 'inspect_or_replace',
          'include_in_first_service': false,
          'applicable_variants': [],
          'estimated_price': 1350,
          'interval_km': 20000,
          'interval_months': 24,
          'note': 'ตรวจแรงดันไฟชาร์จและถ่านรีโมท Smart Key (CR2032)',
          'supported_options': [],
        },
      ],
    },
    {
      'brand': 'Kawasaki',
      'model': 'Ninja 400',
      'years': ['2021', '2022', '2023'],
      'specs': {
        'transmission': 'Manual (6-Speed)',
        'cooling_system': 'Liquid-cooled',
        'engine_cc': 399,
        'supported_fuels': ['Gasohol 95', 'Gasohol 91', 'E20'],
        'oil_capacity_liters': 1.7,
        'oil_capacity_with_filter_liters': 2.0,
        'gear_oil_capacity_liters': null,
        'has_oil_filter': true,
        'has_coolant': true,
        'has_smart_key': false,
        'variants': ['ABS', 'SE (ABS)'],
        'front_brake': 'Single Disc (ABS)',
        'rear_brake': 'Single Disc (ABS)',
        'tire_pressure_psi': {'front': 28, 'rear_solo': 32, 'rear_pillion': 32},
        'first_service_km': 1000,
        'year_note':
            'สปอร์ตบิ๊กไบค์ 2 สูบเรียง 399 ซีซี คลัตช์ Assist & Slipper น้ำหนักเบาคล่องตัว',
      },
      'maintenance_parts': _sportManualBigBikeParts(
        oilPrice: 950,
        oilIntervalKm: 12000,
        sparkCountNote: 'หัวเทียน 2 หัว',
        sparkPrice: 880,
        tirePrice: 7200,
        chainPrice: 3600,
        valveKm: 24000,
      ),
    },
  ];

  static List<Map<String, dynamic>> _sportManualBigBikeParts({
    required double oilPrice,
    required int oilIntervalKm,
    required String sparkCountNote,
    required double sparkPrice,
    required double tirePrice,
    required double chainPrice,
    required int valveKm,
  }) {
    return [
      {
        'part_id': 'OIL_ENGINE',
        'name': 'น้ำมันเครื่องสังเคราะห์แท้',
        'category': 'fluids',
        'priority': 'high',
        'action_required': 'replace',
        'include_in_first_service': true,
        'applicable_variants': [],
        'estimated_price': oilPrice,
        'interval_km': oilIntervalKm ~/ 2,
        'interval_months': 6,
        'note':
            'แนะนำเปลี่ยนทุก ${(oilIntervalKm ~/ 2)}–$oilIntervalKm กม. หรือ 6 เดือน (มาตรฐาน JASO MA2)',
        'supported_options': [
          {
            'grade': 'สังเคราะห์แท้ 100% มาตรฐานศูนย์ (JASO MA2 10W-40)',
            'estimated_price': oilPrice,
            'interval_km': oilIntervalKm ~/ 2,
            'interval_months': 6,
          },
          {
            'grade':
                'สังเคราะห์แท้เกรดพรีเมียม Ester (เช่น Motul 7100 / Shell Advance Ultra)',
            'estimated_price': oilPrice + 450,
            'interval_km': oilIntervalKm,
            'interval_months': 12,
          },
        ],
      },
      {
        'part_id': 'OIL_FILTER',
        'name': 'ไส้กรองน้ำมันเครื่อง',
        'category': 'engine',
        'priority': 'high',
        'action_required': 'replace',
        'include_in_first_service': true,
        'applicable_variants': [],
        'estimated_price': 380,
        'interval_km': oilIntervalKm,
        'interval_months': 12,
        'note': 'เปลี่ยนไส้กรองแท้พร้อมโอริงป้องกันน้ำมันซึม',
        'supported_options': [],
      },
      {
        'part_id': 'AIR_FILTER',
        'name': 'ไส้กรองอากาศ',
        'category': 'engine',
        'priority': 'medium',
        'action_required': 'replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': 680,
        'interval_km': 18000,
        'interval_months': 18,
        'note': 'เปลี่ยนเร็วขึ้นหากขับขี่ในพื้นที่ฝุ่นเยอะ',
        'supported_options': [],
      },
      {
        'part_id': 'BRAKE_PAD_FRONT',
        'name': 'ผ้าเบรกหน้า-หลัง และน้ำมันเบรก DOT 4',
        'category': 'braking',
        'priority': 'high',
        'action_required': 'inspect_or_replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': 1800,
        'interval_km': 15000,
        'interval_months': 18,
        'note': 'ตรวจเช็คผ้าเบรกคู่หน้า-หลัง และไล่น้ำมันเบรก DOT 4 ทุก 2 ปี',
        'supported_options': [],
      },
      {
        'part_id': 'CHAIN_SPROCKET',
        'name': 'ชุดโซ่ O-Ring/X-Ring และสเตอร์หน้า-หลัง',
        'category': 'driveTrain',
        'priority': 'high',
        'action_required': 'inspect_or_replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': chainPrice,
        'interval_km': 24000,
        'interval_months': 24,
        'note': 'ล้างเคลือบโซ่และตั้งระยะหย่อนทุก 500–1,000 กม.',
        'supported_options': [],
      },
      {
        'part_id': 'SPARK_PLUG',
        'name': 'หัวเทียน ($sparkCountNote)',
        'category': 'electrical',
        'priority': 'medium',
        'action_required': 'replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': sparkPrice,
        'interval_km': 24000,
        'interval_months': 24,
        'note': sparkCountNote,
        'supported_options': [],
      },
      {
        'part_id': 'VALVE_CLEARANCE',
        'name': 'ตั้งวาล์วเครื่องยนต์และเช็คระบบส่งกำลัง',
        'category': 'engine',
        'priority': 'medium',
        'action_required': 'inspect_or_adjust',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': 2500,
        'interval_km': valveKm,
        'interval_months': 36,
        'note': 'ตรวจเช็คระยะชิมวาล์วและซิงโครไนซ์เรือนลิ้นเร่งตามคู่มือ',
        'supported_options': [],
      },
      {
        'part_id': 'COOLANT',
        'name': 'น้ำยาหล่อเย็นหม้อน้ำ',
        'category': 'fluids',
        'priority': 'medium',
        'action_required': 'replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': 450,
        'interval_km': 24000,
        'interval_months': 24,
        'note': 'ถ่ายน้ำยาหล่อเย็นและเช็คท่อยางหม้อน้ำทุก 2 ปี',
        'supported_options': [],
      },
      {
        'part_id': 'TIRES',
        'name': 'ยางนอกเรเดียล (หน้า-หลัง)',
        'category': 'wheelsTires',
        'priority': 'high',
        'action_required': 'inspect_or_replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': tirePrice,
        'interval_km': 18000,
        'interval_months': 24,
        'note': 'เช็คแรงดันลมยางตอนยางเย็นทุกสัปดาห์และดูสะพานยาง TWI',
        'supported_options': [],
      },
      {
        'part_id': 'BATTERY',
        'name': 'ตรวจเช็คระบบไฟชาร์จและแบตเตอรี่ 12V',
        'category': 'electrical',
        'priority': 'medium',
        'action_required': 'inspect_or_replace',
        'include_in_first_service': false,
        'applicable_variants': [],
        'estimated_price': 1950,
        'interval_km': 20000,
        'interval_months': 24,
        'note': 'ตรวจวัดแรงดันไฟแบตเตอรี่และระบบไฟส่องสว่างรอบคัน',
        'supported_options': [],
      },
    ];
  }

  static List<String> get brands =>
      entries.map((e) => e['brand'] as String).toSet().toList()..sort();

  static List<String> modelsForBrand(String brand) {
    final b = brand.trim().toLowerCase();
    return entries
        .where((e) => (e['brand'] as String).toLowerCase() == b)
        .map((e) => e['model'] as String)
        .toSet()
        .toList()
      ..sort();
  }

  static List<String> yearsForModel(String brand, String model) {
    final b = brand.trim().toLowerCase();
    final m = model.trim().toLowerCase();
    for (final e in entries) {
      if ((e['brand'] as String).toLowerCase() == b &&
          (e['model'] as String).toLowerCase() == m) {
        return List<String>.from(e['years'] as List)..sort();
      }
    }
    return const [];
  }

  static MotoMaintenanceProfile? findProfile({
    required String brand,
    required String model,
    required String year,
  }) {
    final b = brand.trim().toLowerCase();
    final m = model.trim().toLowerCase();
    final y = year.trim();
    for (final e in entries) {
      if ((e['brand'] as String).toLowerCase() == b &&
          (e['model'] as String).toLowerCase() == m) {
        final years = List<String>.from(e['years'] as List);
        if (years.contains(y)) {
          return MotoMaintenanceProfile.fromYearDoc({
            'specs': Map<String, dynamic>.from(e['specs'] as Map),
            'maintenance_parts': (e['maintenance_parts'] as List)
                .map((p) => Map<String, dynamic>.from(p as Map))
                .toList(),
          });
        }
      }
    }
    return null;
  }
}
