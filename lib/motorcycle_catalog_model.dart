import 'package:flutter/material.dart';

/// หมวดหมู่อะไหล่และงานซ่อมบำรุงมาตรฐานตามระบบรถจักรยานยนต์จริง
enum PartCategory {
  fluids,
  engine,
  driveTrain,
  braking,
  suspension,
  wheelsTires,
  electrical,
  body,
  labor,
  others,
}

extension PartCategoryX on PartCategory {
  String get labelTh {
    switch (this) {
      case PartCategory.fluids:
        return 'ของเหลว';
      case PartCategory.engine:
        return 'เครื่องยนต์และเชื้อเพลิง';
      case PartCategory.driveTrain:
        return 'ชุดขับเคลื่อน';
      case PartCategory.braking:
        return 'ระบบเบรก';
      case PartCategory.suspension:
        return 'ช่วงล่าง';
      case PartCategory.wheelsTires:
        return 'ล้อและยาง';
      case PartCategory.electrical:
        return 'ระบบไฟฟ้า';
      case PartCategory.body:
        return 'ตัวถังและภายนอก';
      case PartCategory.labor:
        return 'ค่าแรงช่าง';
      case PartCategory.others:
        return 'อื่นๆ';
    }
  }

  IconData get icon {
    switch (this) {
      case PartCategory.fluids:
        return Icons.water_drop_rounded;
      case PartCategory.engine:
        return Icons.engineering_rounded;
      case PartCategory.driveTrain:
        return Icons.settings_rounded;
      case PartCategory.braking:
        return Icons.disc_full_rounded;
      case PartCategory.suspension:
        return Icons.compress_rounded;
      case PartCategory.wheelsTires:
        return Icons.tire_repair_rounded;
      case PartCategory.electrical:
        return Icons.bolt_rounded;
      case PartCategory.body:
        return Icons.two_wheeler_rounded;
      case PartCategory.labor:
        return Icons.handyman_rounded;
      case PartCategory.others:
        return Icons.miscellaneous_services_rounded;
    }
  }

  static PartCategory fromString(String? raw) {
    if (raw == null || raw.isEmpty) return PartCategory.others;
    return PartCategory.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => PartCategory.others,
    );
  }
}

/// ระดับความสำคัญของการซ่อมบำรุง
enum MaintenancePriority { high, medium, low }

extension MaintenancePriorityX on MaintenancePriority {
  String get labelTh {
    switch (this) {
      case MaintenancePriority.high:
        return 'สำคัญมาก';
      case MaintenancePriority.medium:
        return 'เช็คตามระยะ';
      case MaintenancePriority.low:
        return 'ตรวจเช็คเสริม';
    }
  }

  static MaintenancePriority fromString(String? raw) {
    switch (raw) {
      case 'high':
        return MaintenancePriority.high;
      case 'medium':
        return MaintenancePriority.medium;
      case 'low':
        return MaintenancePriority.low;
      default:
        return MaintenancePriority.medium;
    }
  }
}

/// คลาสเดิม (คงไว้เพื่อ Backward Compatibility 100%)
class SparePartItem {
  final String name;
  final PartCategory category;
  final double estimatedPrice;

  SparePartItem({
    required this.name,
    required this.category,
    required this.estimatedPrice,
  });

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'category': category.name,
      'estimatedPrice': estimatedPrice,
    };
  }

  factory SparePartItem.fromMap(Map<String, dynamic> map) {
    return SparePartItem(
      name: map['name'] ?? '',
      category: PartCategoryX.fromString(map['category']?.toString()),
      estimatedPrice:
          ((map['estimatedPrice'] ?? map['estimated_price'] ?? 0) as num)
              .toDouble(),
    );
  }
}

class TirePressureSpec {
  final int front;
  final int rearSolo;
  final int rearPillion;

  const TirePressureSpec({
    required this.front,
    required this.rearSolo,
    required this.rearPillion,
  });

  factory TirePressureSpec.fromMap(Map<String, dynamic> map) {
    return TirePressureSpec(
      front: (map['front'] as num?)?.toInt() ?? 29,
      rearSolo: (map['rear_solo'] as num?)?.toInt() ?? 33,
      rearPillion: (map['rear_pillion'] as num?)?.toInt() ?? 36,
    );
  }

  Map<String, dynamic> toMap() => {
    'front': front,
    'rear_solo': rearSolo,
    'rear_pillion': rearPillion,
  };
}

class MotoSpecs {
  final String transmission;
  final String coolingSystem;
  final double engineCc;
  final List<String> supportedFuels;
  final double oilCapacityLiters;
  final double? oilCapacityWithFilterLiters;
  final double? gearOilCapacityLiters;
  final bool hasOilFilter;
  final bool hasCoolant;
  final bool hasSmartKey;
  final List<String> variants;
  final String frontBrake;
  final String rearBrake;
  final TirePressureSpec? tirePressurePsi;
  final int firstServiceKm;
  final String yearNote;

  const MotoSpecs({
    required this.transmission,
    required this.coolingSystem,
    required this.engineCc,
    required this.supportedFuels,
    required this.oilCapacityLiters,
    this.oilCapacityWithFilterLiters,
    this.gearOilCapacityLiters,
    required this.hasOilFilter,
    required this.hasCoolant,
    required this.hasSmartKey,
    required this.variants,
    required this.frontBrake,
    required this.rearBrake,
    this.tirePressurePsi,
    required this.firstServiceKm,
    required this.yearNote,
  });

  factory MotoSpecs.fromMap(Map<String, dynamic> map) {
    return MotoSpecs(
      transmission: (map['transmission'] ?? '').toString(),
      coolingSystem: (map['cooling_system'] ?? '').toString(),
      engineCc: (map['engine_cc'] as num?)?.toDouble() ?? 0.0,
      supportedFuels:
          (map['supported_fuels'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      oilCapacityLiters:
          (map['oil_capacity_liters'] as num?)?.toDouble() ?? 0.8,
      oilCapacityWithFilterLiters:
          (map['oil_capacity_with_filter_liters'] as num?)?.toDouble(),
      gearOilCapacityLiters: (map['gear_oil_capacity_liters'] as num?)
          ?.toDouble(),
      hasOilFilter: map['has_oil_filter'] == true,
      hasCoolant: map['has_coolant'] == true,
      hasSmartKey: map['has_smart_key'] == true,
      variants:
          (map['variants'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      frontBrake: (map['front_brake'] ?? '').toString(),
      rearBrake: (map['rear_brake'] ?? '').toString(),
      tirePressurePsi: map['tire_pressure_psi'] is Map<String, dynamic>
          ? TirePressureSpec.fromMap(
              map['tire_pressure_psi'] as Map<String, dynamic>,
            )
          : null,
      firstServiceKm: (map['first_service_km'] as num?)?.toInt() ?? 1000,
      yearNote: (map['year_note'] ?? '').toString(),
    );
  }

  /// จำแนกประเภทรถจักรยานยนต์ภาษาไทย (รถออโตเมติก / รถเกียร์กึ่งอัตโนมัติ / รถเกียร์ธรรมดา / รถบิ๊กไบค์)
  String get motoTypeLabelTh {
    final trans = transmission.toLowerCase();
    final isAuto = trans.contains('auto') && !trans.contains('semi');
    final isSemi = trans.contains('semi');

    if (engineCc >= 250) {
      return isAuto ? 'รถบิ๊กไบค์ (ออโตเมติก)' : 'รถบิ๊กไบค์ (เกียร์ธรรมดา)';
    }
    if (isSemi) return 'รถเกียร์กึ่งอัตโนมัติ';
    if (isAuto || trans.contains('cvt')) return 'รถออโตเมติก';
    if (trans.contains('manual')) return 'รถเกียร์ธรรมดา';
    return 'รถจักรยานยนต์ทั่วไป';
  }

  /// ดึงป้ายประเภทรถจากข้อมูลรถที่บันทึกไว้หรือจากสเปค
  static String inferMotoTypeFromMap(
    Map<String, dynamic>? moto, {
    MotoSpecs? specs,
  }) {
    if (specs != null) return specs.motoTypeLabelTh;
    final saved = (moto?['motoType'] ?? '').toString().trim();
    if (saved.isNotEmpty) return saved;
    final cc = (moto?['engineCc'] as num?)?.toDouble() ?? 0.0;
    if (cc >= 250) return 'รถบิ๊กไบค์';
    return '';
  }

  /// แปลงชื่อเชื้อเพลิงจากฐานข้อมูลสเปครถ (เช่น Gasohol 95, Gasohol 91, E20) เป็นชื่อภาษาไทยมาตรฐาน
  static String mapFuelNameToThai(String raw) {
    final trimmed = raw.trim();
    switch (trimmed.toLowerCase()) {
      case 'gasohol 95':
      case 'แก๊สโซฮอล์ 95':
        return 'แก๊สโซฮอล์ 95';
      case 'gasohol 91':
      case 'แก๊สโซฮอล์ 91':
        return 'แก๊สโซฮอล์ 91';
      case 'e20':
        return 'E20';
      case 'e85':
        return 'E85';
      case 'benzine 95':
      case 'gasoline 95':
      case 'unleaded 95':
      case 'เบนซิน 95':
        return 'เบนซิน 95';
      case 'premium 95':
      case 'พรีเมียม 95':
        return 'พรีเมียม 95';
      case 'electric':
      case 'ev':
      case 'ไฟฟ้า':
        return 'ไฟฟ้า';
      default:
        return trimmed;
    }
  }

  /// รายการเชื้อเพลิงที่รถรุ่นนี้รองรับจริง (แปลงเป็นภาษาไทยและตัดรายการซ้ำ)
  List<String> get thaiSupportedFuels {
    final result = <String>[];
    for (final raw in supportedFuels) {
      final mapped = mapFuelNameToThai(raw);
      if (mapped.isNotEmpty && !result.contains(mapped)) {
        result.add(mapped);
      }
    }
    return result;
  }

  /// จับคู่ค่าเชื้อเพลิงเดิมหรือเลือกค่าเริ่มต้นที่เหมาะสมจากรายการที่รถรองรับจริงเท่านั้น
  static String? normalizeLegacyFuelSelection(
    String? current,
    List<String> supported,
  ) {
    if (supported.isEmpty) return current;

    if (current != null && current.trim().isNotEmpty) {
      final trimmed = current.trim();
      if (supported.contains(trimmed)) return trimmed;

      final mapped = mapFuelNameToThai(trimmed);
      if (supported.contains(mapped)) return mapped;

      // รองรับข้อมูลรถเก่าที่เคยบันทึกเป็นคำกว้างๆ เช่น 'แก๊สโซฮอล์' หรือ 'เบนซิน'
      if (trimmed == 'แก๊สโซฮอล์') {
        if (supported.contains('แก๊สโซฮอล์ 95')) return 'แก๊สโซฮอล์ 95';
        if (supported.contains('แก๊สโซฮอล์ 91')) return 'แก๊สโซฮอล์ 91';
        if (supported.contains('E20')) return 'E20';
      } else if (trimmed == 'เบนซิน') {
        if (supported.contains('เบนซิน 95')) return 'เบนซิน 95';
        if (supported.contains('แก๊สโซฮอล์ 95')) return 'แก๊สโซฮอล์ 95';
      }
    }

    if (supported.contains('แก๊สโซฮอล์ 95')) return 'แก๊สโซฮอล์ 95';
    return supported.first;
  }

  Map<String, dynamic> toMap() => {
    'transmission': transmission,
    'cooling_system': coolingSystem,
    'engine_cc': engineCc,
    'supported_fuels': supportedFuels,
    'oil_capacity_liters': oilCapacityLiters,
    'oil_capacity_with_filter_liters': oilCapacityWithFilterLiters,
    'gear_oil_capacity_liters': gearOilCapacityLiters,
    'has_oil_filter': hasOilFilter,
    'has_coolant': hasCoolant,
    'has_smart_key': hasSmartKey,
    'variants': variants,
    'front_brake': frontBrake,
    'rear_brake': rearBrake,
    'tire_pressure_psi': tirePressurePsi?.toMap(),
    'first_service_km': firstServiceKm,
    'year_note': yearNote,
  };
}

class PartOption {
  final String grade;
  final String? example;
  final double estimatedPrice;
  final int? intervalKm;
  final int? intervalMonths;

  const PartOption({
    required this.grade,
    this.example,
    required this.estimatedPrice,
    this.intervalKm,
    this.intervalMonths,
  });

  factory PartOption.fromMap(Map<String, dynamic> map) {
    return PartOption(
      grade: (map['grade'] ?? '').toString(),
      example: map['example']?.toString(),
      estimatedPrice: (map['estimated_price'] as num?)?.toDouble() ?? 0.0,
      intervalKm: (map['interval_km'] as num?)?.toInt(),
      intervalMonths: (map['interval_months'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() => {
    'grade': grade,
    if (example != null) 'example': example,
    'estimated_price': estimatedPrice,
    if (intervalKm != null) 'interval_km': intervalKm,
    if (intervalMonths != null) 'interval_months': intervalMonths,
  };
}

class MaintenancePart {
  final String partId;
  final String name;
  final PartCategory category;
  final MaintenancePriority priority;
  final String actionRequired;
  final bool includeInFirstService;
  final List<String> applicableVariants;
  final double estimatedPrice;
  final int? intervalKm;
  final int intervalMonths;
  final String note;
  final List<PartOption> supportedOptions;

  const MaintenancePart({
    required this.partId,
    required this.name,
    required this.category,
    required this.priority,
    required this.actionRequired,
    required this.includeInFirstService,
    required this.applicableVariants,
    required this.estimatedPrice,
    this.intervalKm,
    required this.intervalMonths,
    required this.note,
    required this.supportedOptions,
  });

  /// ตรวจสอบว่าชิ้นส่วนนี้ใช้ได้กับรุ่นย่อย (variant) ที่เลือกหรือไม่
  bool appliesToVariant(String? variant) {
    if (applicableVariants.isEmpty) return true;
    if (variant == null || variant.isEmpty) return true;
    return applicableVariants.contains(variant);
  }

  /// คำนวณระยะกิโลเมตรรอบถัดไปตามเกรดที่เลือก (รองรับรอบรันอิน 1,000 กม. ด้วย)
  int? calculateNextKm(
    int currentMileage, {
    PartOption? selectedOption,
    int firstServiceKm = 1000,
  }) {
    if (includeInFirstService && currentMileage < firstServiceKm) {
      return firstServiceKm;
    }
    final stepKm = selectedOption?.intervalKm ?? intervalKm;
    if (stepKm == null || stepKm <= 0) return null;
    return currentMileage + stepKm;
  }

  /// คำนวณวันครบกำหนดรอบถัดไปตามเกรดที่เลือก
  DateTime calculateNextDate(DateTime doneDate, {PartOption? selectedOption}) {
    final months = selectedOption?.intervalMonths ?? intervalMonths;
    return DateTime(doneDate.year, doneDate.month + months, doneDate.day);
  }

  factory MaintenancePart.fromMap(Map<String, dynamic> map) {
    final optionsRaw = map['supported_options'] as List<dynamic>? ?? const [];
    return MaintenancePart(
      partId: (map['part_id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      category: PartCategoryX.fromString(map['category']?.toString()),
      priority: MaintenancePriorityX.fromString(map['priority']?.toString()),
      actionRequired: (map['action_required'] ?? 'check').toString(),
      includeInFirstService: map['include_in_first_service'] == true,
      applicableVariants:
          (map['applicable_variants'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      estimatedPrice: (map['estimated_price'] as num?)?.toDouble() ?? 0.0,
      intervalKm: (map['interval_km'] as num?)?.toInt(),
      intervalMonths: (map['interval_months'] as num?)?.toInt() ?? 12,
      note: (map['note'] ?? '').toString(),
      supportedOptions: optionsRaw
          .whereType<Map<String, dynamic>>()
          .map(PartOption.fromMap)
          .toList(),
    );
  }

  Map<String, dynamic> toMap() => {
    'part_id': partId,
    'name': name,
    'category': category.name,
    'priority': priority.name,
    'action_required': actionRequired,
    'include_in_first_service': includeInFirstService,
    'applicable_variants': applicableVariants,
    'estimated_price': estimatedPrice,
    'interval_km': intervalKm,
    'interval_months': intervalMonths,
    'note': note,
    'supported_options': supportedOptions.map((o) => o.toMap()).toList(),
  };
}

class MotoMaintenanceProfile {
  final MotoSpecs? specs;
  final List<MaintenancePart> parts;

  const MotoMaintenanceProfile({this.specs, required this.parts});

  bool get isEmpty => specs == null && parts.isEmpty;

  /// คืนรายการอะไหล่ที่กรองตามรุ่นย่อยของรถแล้ว
  List<MaintenancePart> partsForVariant(String? variant) {
    return parts.where((p) => p.appliesToVariant(variant)).toList();
  }

  /// คืนรายการสำคัญระดับ High สำหรับสร้างตารางแจ้งเตือนอัตโนมัติ (ไม่รบกวนผู้ใช้เกินไป)
  List<MaintenancePart> defaultAutoSetupParts({String? variant}) {
    return partsForVariant(
      variant,
    ).where((p) => p.priority == MaintenancePriority.high).toList();
  }

  factory MotoMaintenanceProfile.fromYearDoc(Map<String, dynamic>? data) {
    if (data == null) {
      return const MotoMaintenanceProfile(specs: null, parts: []);
    }
    final specsMap = data['specs'];
    final partsRaw = data['maintenance_parts'] as List<dynamic>? ?? const [];
    return MotoMaintenanceProfile(
      specs: specsMap is Map<String, dynamic>
          ? MotoSpecs.fromMap(specsMap)
          : null,
      parts: partsRaw
          .whereType<Map<String, dynamic>>()
          .map(MaintenancePart.fromMap)
          .toList(),
    );
  }
}
