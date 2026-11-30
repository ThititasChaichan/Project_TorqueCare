import 'package:cloud_firestore/cloud_firestore.dart';
import 'motorcycle_catalog_model.dart';

/// ตัวช่วยจัดการข้อมูลแจ้งเตือนซ่อมบำรุงให้รองรับทั้งโครงสร้างเดิม
/// (`notifications/บริการ/{type}`) และโครงสร้างใหม่แบบ Flat (`reminders/{partId}`)
/// โดยไม่ทำให้ข้อมูลเก่าหายและไม่เกิดรายการซ้ำซ้อน
class ReminderHelper {
  /// จับคู่ชื่อบริการแบบเดิมในแอปเข้ากับรหัสมาตรฐาน `part_id` ใน `Torque_Maintainence_Data.json`
  static const Map<String, String> legacyTypeToPartId = {
    'ถ่ายน้ำมันเครื่อง': 'OIL_ENGINE',
    'น้ำมันเครื่อง': 'OIL_ENGINE',
    'เปลี่ยนยาง': 'TIRES',
    'เปลี่ยนผ้าเบรก': 'BRAKE_PAD_FRONT',
    'ผ้าเบรก': 'BRAKE_PAD_FRONT',
    'น้ำมันเบรก': 'BRAKE_FLUID',
    'หัวเทียน': 'SPARK_PLUG',
    'เกียร์': 'OIL_GEAR',
    'น้ำมันเฟืองท้าย': 'OIL_GEAR',
    'แบต': 'BATTERY',
    'แบตเตอรี่': 'BATTERY',
    'โช้คอัพ': 'FORK_OIL_SEALS',
    'ล้อ': 'WHEEL_STEERING_BEARINGS',
  };

  /// รองรับรหัสเก่าที่อาจเคยบันทึกไว้ก่อนหน้า (`ENGINE_OIL` <-> `OIL_ENGINE`, `GEAR_OIL` <-> `OIL_GEAR`)
  static String normalizePartId(String rawId) {
    switch (rawId.trim()) {
      case 'ENGINE_OIL':
        return 'OIL_ENGINE';
      case 'GEAR_OIL':
        return 'OIL_GEAR';
      default:
        return rawId.trim();
    }
  }

  /// ค้นหาชิ้นส่วนในโปรไฟล์รถที่ตรงกับ `partId` หรือ `typeName` (รวมถึงชื่อเดิม)
  static MaintenancePart? findMatchingPart(
    MotoMaintenanceProfile? profile, {
    String? partId,
    String? typeName,
    String? variant,
  }) {
    if (profile == null || profile.parts.isEmpty) return null;
    final available = profile.partsForVariant(variant);

    if (partId != null && partId.isNotEmpty) {
      final normId = normalizePartId(partId);
      for (final p in available) {
        if (p.partId == normId) return p;
      }
      for (final p in profile.parts) {
        if (p.partId == normId) return p;
      }
    }

    final cleanName = typeName?.trim();
    if (cleanName != null && cleanName.isNotEmpty) {
      for (final p in available) {
        if (p.name == cleanName) return p;
      }
      final mappedId = legacyTypeToPartId[cleanName];
      if (mappedId != null) {
        for (final p in available) {
          if (p.partId == mappedId) return p;
        }
        // สำหรับรถเกียร์โซ่ ถ้าเลือกคำว่า 'เกียร์' เดิม อาจจับคู่กับชุดโซ่สเตอร์หรือแผ่นคลัตช์
        if (mappedId == 'OIL_GEAR') {
          for (final p in available) {
            if (p.partId == 'CHAIN_SPROCKET') return p;
          }
        }
      }
    }
    return null;
  }

  /// สร้างรหัส Document ID มาตรฐานสำหรับเก็บใน `users/{uid}/motos/{motoId}/reminders/{docId}`
  static String reminderDocIdFor({String? partId, required String typeName}) {
    if (partId != null && partId.trim().isNotEmpty) {
      return normalizePartId(partId);
    }
    final clean = typeName.trim();
    final mapped = legacyTypeToPartId[clean];
    if (mapped != null) return mapped;
    final safe = clean.replaceAll('/', '_').replaceAll('.', '_');
    return 'CUSTOM_$safe';
  }

  /// คืนคีย์มาตรฐานสำหรับตัดรายการซ้ำซ้อนระหว่างโครงสร้างเก่าและโครงสร้างใหม่
  static String canonicalDedupKey(Map<String, dynamic> item) {
    final motoId = (item['motoId'] ?? '').toString();
    final category = (item['category'] ?? '').toString();
    if (category == 'เอกสาร') {
      return '${motoId}_DOC_${item['type'] ?? ''}';
    }
    final partId = item['part_id']?.toString();
    final typeName = (item['type'] ?? '').toString().trim();
    final canonicalPart = (partId != null && partId.isNotEmpty)
        ? normalizePartId(partId)
        : (legacyTypeToPartId[typeName] ?? typeName);
    return '${motoId}_SRV_$canonicalPart';
  }

  /// รวมรายการแจ้งเตือนและตัดรายการซ้ำ (เลือกตัวที่อัปเดตล่าสุดเสมอ)
  static List<Map<String, dynamic>> deduplicateReminders(
    List<Map<String, dynamic>> items,
  ) {
    final Map<String, Map<String, dynamic>> dedup = {};
    for (final data in items) {
      final key = canonicalDedupKey(data);
      if (!dedup.containsKey(key)) {
        dedup[key] = data;
      } else {
        final existing = dedup[key]!;
        final Timestamp? existingTs =
            (existing['updatedAt'] ?? existing['createdAt']) as Timestamp?;
        final Timestamp? currentTs =
            (data['updatedAt'] ?? data['createdAt']) as Timestamp?;
        if (currentTs != null &&
            (existingTs == null || currentTs.compareTo(existingTs) > 0)) {
          dedup[key] = data;
        }
      }
    }
    return dedup.values.toList();
  }

  /// ดึงรายการแจ้งเตือนจากคอลเลกชันใหม่ `users/{uid}/motos/{motoId}/reminders` (1 Query ต่อคัน)
  static Future<List<Map<String, dynamic>>> fetchMotoReminders({
    required String uid,
    required String motoId,
    String motoLabel = '',
  }) async {
    if (uid.isEmpty || motoId.isEmpty) return const [];
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('motos')
        .doc(motoId)
        .collection('reminders')
        .get();

    return snap.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['docId'] = doc.id;
      data['type'] = (data['type'] ?? doc.id).toString();
      data['category'] = (data['category'] ?? 'บริการ').toString();
      data['motoId'] = motoId;
      if (motoLabel.isNotEmpty) {
        data['motoLabel'] = motoLabel;
      }
      data['docPath'] = 'users/$uid/motos/$motoId/reminders/${doc.id}';
      data['historyPath'] = 'users/$uid/motos/$motoId/history';
      return data;
    }).toList();
  }

  /// ค้นหาว่ามีรายการแจ้งเตือนบริการนี้อยู่แล้วหรือไม่ (เช็คทั้ง `reminders` ใหม่ และ `notifications/บริการ` เดิม)
  static Future<DocumentSnapshot<Map<String, dynamic>>?>
  findExistingServiceReminder({
    required String uid,
    required String motoId,
    required String typeName,
    String? partId,
  }) async {
    if (uid.isEmpty || motoId.isEmpty) return null;
    final motoRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('motos')
        .doc(motoId);

    // 1. เช็คในคอลเลกชันใหม่ `reminders/{docId}` ก่อน (รวมรหัส alias เก่าด้วย)
    final reminderId = reminderDocIdFor(partId: partId, typeName: typeName);
    final candidateDocIds = <String>{reminderId};
    if (reminderId == 'OIL_ENGINE') candidateDocIds.add('ENGINE_OIL');
    if (reminderId == 'OIL_GEAR') candidateDocIds.add('GEAR_OIL');

    for (final id in candidateDocIds) {
      final reminderDoc = await motoRef.collection('reminders').doc(id).get();
      if (reminderDoc.exists) return reminderDoc;
    }

    // 2. เช็คในโครงสร้างเดิม `notifications/บริการ/{typeName}`
    final candidateNames = <String>{typeName.trim()};
    final effectivePartId = partId != null
        ? normalizePartId(partId)
        : legacyTypeToPartId[typeName.trim()];
    if (effectivePartId != null) {
      for (final entry in legacyTypeToPartId.entries) {
        if (entry.value == effectivePartId) {
          candidateNames.add(entry.key);
        }
      }
    }

    for (final candidate in candidateNames) {
      if (candidate.isEmpty) continue;
      final legacySnap = await motoRef
          .collection('notifications')
          .doc('บริการ')
          .collection(candidate)
          .limit(1)
          .get();
      if (legacySnap.docs.isNotEmpty) {
        return legacySnap.docs.first;
      }
    }
    return null;
  }
}
