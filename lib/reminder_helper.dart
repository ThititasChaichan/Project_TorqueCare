import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'motorcycle_catalog_model.dart';

/// ตัวช่วยจัดการข้อมูลแจ้งเตือนซ่อมบำรุงและเอกสารประจำรถบนโครงสร้าง Flat (`reminders/{docId}`)
/// พร้อมระบบย้ายข้อมูลเก่า (`notifications/{หมวด}/{ประเภท}`) อัตโนมัติ และระบบลบข้อมูลย่อยครบวงจร
class ReminderHelper {
  static final Set<String> _sessionMigratedMotos = <String>{};

  static const Map<String, List<String>> legacyNotificationStructure = {
    'เอกสาร': ['พ.ร.บ.', 'ภาษีประจำปี', 'ใบขับขี่', 'ตรวจสภาพรถ', 'ประกันภัย'],
    'บริการ': [
      'ถ่ายน้ำมันเครื่อง',
      'เปลี่ยนยาง',
      'เปลี่ยนผ้าเบรก',
      'เช็คระยะ',
      'น้ำมันเบรก',
      'หัวเทียน',
      'เปลี่ยนอะไหล่เครื่อง',
      'ล้อ',
      'โช้คอัพ',
      'เกียร์',
      'แบต',
      'น้ำมันเครื่อง',
      'ผ้าเบรก',
      'แบตเตอรี่',
    ],
  };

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
        if (mappedId == 'OIL_GEAR') {
          for (final p in available) {
            if (p.partId == 'CHAIN_SPROCKET') return p;
          }
        }
      }
    }
    return null;
  }

  /// สร้างรหัส Document ID มาตรฐานสำหรับงานบริการใน `users/{uid}/motos/{motoId}/reminders/{docId}`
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

  /// สร้างรหัส Document ID มาตรฐานสำหรับเอกสารประจำรถใน `users/{uid}/motos/{motoId}/reminders/{docId}`
  static String paperReminderDocIdFor(String paperType) {
    switch (paperType.trim()) {
      case 'พ.ร.บ.':
        return 'DOC_ACT';
      case 'ภาษีประจำปี':
        return 'DOC_TAX';
      case 'ตรวจสภาพรถ':
        return 'DOC_INSPECTION';
      case 'ประกันภัย':
        return 'DOC_INSURANCE';
      default:
        final safe = paperType
            .trim()
            .replaceAll('/', '_')
            .replaceAll('.', '_')
            .replaceAll(' ', '_');
        return 'DOC_$safe';
    }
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

  /// ย้ายข้อมูลแจ้งเตือนแบบเก่า (`notifications/{หมวด}/{ประเภท}`) เข้าสู่ `reminders` อัตโนมัติเพียงครั้งเดียวต่อคัน
  static Future<void> migrateLegacyMotoNotificationsIfNeeded({
    required String uid,
    required String motoId,
    Map<String, dynamic>? motoData,
  }) async {
    if (uid.isEmpty || motoId.isEmpty) return;
    final sessionKey = '$uid|$motoId';
    if (_sessionMigratedMotos.contains(sessionKey)) return;
    if (motoData?['legacyNotificationsMigrated'] == true) {
      _sessionMigratedMotos.add(sessionKey);
      return;
    }

    final motoRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('motos')
        .doc(motoId);

    try {
      // ตรวจจาก Document ล่าสุดเผื่อเพิ่งถูกย้ายไปแล้ว
      if (motoData == null) {
        final motoSnap = await motoRef.get();
        if (!motoSnap.exists) return;
        if (motoSnap.data()?['legacyNotificationsMigrated'] == true) {
          _sessionMigratedMotos.add(sessionKey);
          return;
        }
      }

      final existingSnap = await motoRef.collection('reminders').get();
      final Map<String, Map<String, dynamic>> existingById = {
        for (final doc in existingSnap.docs) doc.id: doc.data(),
      };

      final List<Future<QuerySnapshot<Map<String, dynamic>>>> tasks = [];
      final List<Map<String, String>> metas = [];
      for (final entry in legacyNotificationStructure.entries) {
        for (final type in entry.value) {
          if (type == 'ใบขับขี่') continue;
          tasks.add(
            motoRef
                .collection('notifications')
                .doc(entry.key)
                .collection(type)
                .get(),
          );
          metas.add({'category': entry.key, 'type': type});
        }
      }

      final snaps = await Future.wait(tasks);
      final List<void Function(WriteBatch)> ops = [];

      for (int i = 0; i < snaps.length; i++) {
        final snap = snaps[i];
        if (snap.docs.isEmpty) continue;
        final category = metas[i]['category']!;
        final type = metas[i]['type']!;

        for (final legacyDoc in snap.docs) {
          final raw = Map<String, dynamic>.from(legacyDoc.data());
          final targetId = category == 'เอกสาร'
              ? paperReminderDocIdFor(type)
              : reminderDocIdFor(
                  partId: raw['part_id']?.toString(),
                  typeName: type,
                );

          final prev = existingById[targetId];
          final Timestamp? prevTs =
              (prev?['updatedAt'] ?? prev?['createdAt']) as Timestamp?;
          final Timestamp? rawTs =
              (raw['updatedAt'] ?? raw['createdAt']) as Timestamp?;
          final bool shouldWrite =
              prev == null ||
              (rawTs != null &&
                  (prevTs == null || rawTs.compareTo(prevTs) > 0));

          if (shouldWrite) {
            final merged = <String, dynamic>{
              ...raw,
              'type': type,
              'category': category,
              if (category == 'บริการ' &&
                  (raw['part_id'] == null ||
                      raw['part_id'].toString().isEmpty) &&
                  legacyTypeToPartId.containsKey(type))
                'part_id': legacyTypeToPartId[type],
              'updatedAt': raw['updatedAt'] ?? Timestamp.now(),
            };
            existingById[targetId] = merged;
            final targetRef = motoRef.collection('reminders').doc(targetId);
            ops.add((b) => b.set(targetRef, merged, SetOptions(merge: true)));
          }
          ops.add((b) => b.delete(legacyDoc.reference));
        }
      }

      ops.add(
        (b) => b.set(motoRef, {
          'legacyNotificationsMigrated': true,
        }, SetOptions(merge: true)),
      );

      await _commitChunkedBatchOps(ops);
      if (motoData != null) {
        motoData['legacyNotificationsMigrated'] = true;
      }
      _sessionMigratedMotos.add(sessionKey);
    } catch (_) {
      // หากออฟไลน์หรือเกิดข้อผิดพลาดชั่วคราว ให้ข้ามไปก่อนโดยไม่ทำให้แอปสะดุด
    }
  }

  /// ดึงรายการแจ้งเตือนจากคอลเลกชันใหม่ `users/{uid}/motos/{motoId}/reminders` (1 Query ต่อคัน)
  static Future<List<Map<String, dynamic>>> fetchMotoReminders({
    required String uid,
    required String motoId,
    Map<String, dynamic>? motoData,
    String motoLabel = '',
  }) async {
    if (uid.isEmpty || motoId.isEmpty) return const [];
    await migrateLegacyMotoNotificationsIfNeeded(
      uid: uid,
      motoId: motoId,
      motoData: motoData,
    );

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

  /// ดึงใบขับขี่ส่วนบุคคลของผู้ขับขี่ (`users/{uid}/notifications/เอกสาร/ใบขับขี่`)
  static Future<List<Map<String, dynamic>>> fetchDriverLicenseReminders({
    required String uid,
  }) async {
    if (uid.isEmpty) return const [];
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .doc('เอกสาร')
        .collection('ใบขับขี่')
        .get();

    return snap.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['docId'] = doc.id;
      data['type'] = 'ใบขับขี่';
      data['category'] = 'เอกสาร';
      data['motoId'] = '';
      data['motoLabel'] = '';
      data['docPath'] = 'users/$uid/notifications/เอกสาร/ใบขับขี่/${doc.id}';
      data['historyPath'] = 'users/$uid/history';
      return data;
    }).toList();
  }

  /// ค้นหาว่ามีรายการแจ้งเตือนบริการนี้อยู่แล้วหรือไม่ (ย้ายข้อมูลเก่าก่อนแล้วเช็คจาก `reminders` เดียว)
  static Future<DocumentSnapshot<Map<String, dynamic>>?>
  findExistingServiceReminder({
    required String uid,
    required String motoId,
    required String typeName,
    String? partId,
  }) async {
    if (uid.isEmpty || motoId.isEmpty) return null;
    await migrateLegacyMotoNotificationsIfNeeded(uid: uid, motoId: motoId);

    final motoRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('motos')
        .doc(motoId);

    final reminderId = reminderDocIdFor(partId: partId, typeName: typeName);
    final candidateDocIds = <String>{reminderId};
    if (reminderId == 'OIL_ENGINE') candidateDocIds.add('ENGINE_OIL');
    if (reminderId == 'OIL_GEAR') candidateDocIds.add('GEAR_OIL');

    for (final id in candidateDocIds) {
      final reminderDoc = await motoRef.collection('reminders').doc(id).get();
      if (reminderDoc.exists) return reminderDoc;
    }
    return null;
  }

  /// ลบข้อมูลรถพร้อม Subcollections ทั้งหมด (`reminders`, `history`, `events`, `notifications` เดิม) แบบไม่เหลือข้อมูลค้าง
  static Future<void> deleteMotoAndSubcollections({
    required String uid,
    required String motoId,
    Future<void> Function(String docId)? onClearDocNotification,
    Future<void> Function(String eventId)? onClearEventNotification,
  }) async {
    if (uid.isEmpty || motoId.isEmpty) return;
    final motoRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('motos')
        .doc(motoId);

    final List<DocumentReference> refsToDelete = [];

    // 1. คอลเลกชันหลักใต้รถ
    final remindersSnap = await motoRef.collection('reminders').get();
    for (final d in remindersSnap.docs) {
      if (onClearDocNotification != null) {
        await onClearDocNotification(d.id);
      }
      refsToDelete.add(d.reference);
    }

    final historySnap = await motoRef.collection('history').get();
    for (final d in historySnap.docs) {
      refsToDelete.add(d.reference);
    }

    final eventsSnap = await motoRef.collection('events').get();
    for (final d in eventsSnap.docs) {
      if (onClearEventNotification != null) {
        await onClearEventNotification(d.id);
      }
      final imgUrl = (d.data()['imageUrl'] ?? '').toString().trim();
      if (imgUrl.isNotEmpty) {
        try {
          await FirebaseStorage.instance
              .ref()
              .child('event_images/$uid/$motoId/${d.id}.jpg')
              .delete();
        } catch (_) {}
      }
      refsToDelete.add(d.reference);
    }

    // 2. คอลเลกชันแจ้งเตือนโครงสร้างเดิม (ถ้ามีหลงเหลือ)
    final List<Future<QuerySnapshot<Map<String, dynamic>>>> legacyTasks = [];
    for (final entry in legacyNotificationStructure.entries) {
      for (final type in entry.value) {
        if (type == 'ใบขับขี่') continue;
        legacyTasks.add(
          motoRef
              .collection('notifications')
              .doc(entry.key)
              .collection(type)
              .get(),
        );
      }
    }
    final legacySnaps = await Future.wait(legacyTasks);
    for (final snap in legacySnaps) {
      for (final d in snap.docs) {
        if (onClearDocNotification != null) {
          await onClearDocNotification(d.id);
        }
        refsToDelete.add(d.reference);
      }
    }

    // 3. ประวัติระดับผู้ใช้ที่ผูกกับรถคันนี้
    final userHistorySnap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('history')
        .where('motoId', isEqualTo: motoId)
        .get();
    for (final d in userHistorySnap.docs) {
      refsToDelete.add(d.reference);
    }

    refsToDelete.add(motoRef);

    await _commitChunkedBatchOps(
      refsToDelete
          .map(
            (ref) =>
                (WriteBatch b) => b.delete(ref),
          )
          .toList(),
    );
    _sessionMigratedMotos.remove('$uid|$motoId');
  }

  /// ลบข้อมูลผู้ใช้งานทั้งบัญชีออกจาก Firestore (รถทุกคัน ประวัติทั้งหมด เอกสารผู้ขับขี่ และโปรไฟล์)
  static Future<void> deleteEntireUserData({
    required String uid,
    Future<void> Function(String docId)? onClearDocNotification,
    Future<void> Function(String eventId)? onClearEventNotification,
  }) async {
    if (uid.isEmpty) return;
    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);

    final motosSnap = await userRef.collection('motos').get();
    for (final motoDoc in motosSnap.docs) {
      await deleteMotoAndSubcollections(
        uid: uid,
        motoId: motoDoc.id,
        onClearDocNotification: onClearDocNotification,
        onClearEventNotification: onClearEventNotification,
      );
    }

    final List<DocumentReference> userRefs = [];
    final userHistorySnap = await userRef.collection('history').get();
    for (final d in userHistorySnap.docs) {
      userRefs.add(d.reference);
    }

    final licenseSnap = await userRef
        .collection('notifications')
        .doc('เอกสาร')
        .collection('ใบขับขี่')
        .get();
    for (final d in licenseSnap.docs) {
      if (onClearDocNotification != null) {
        await onClearDocNotification(d.id);
      }
      userRefs.add(d.reference);
    }

    userRefs.add(userRef);

    await _commitChunkedBatchOps(
      userRefs
          .map(
            (ref) =>
                (WriteBatch b) => b.delete(ref),
          )
          .toList(),
    );
  }

  /// อ่านข้อมูลทั้งหมดของบัญชีต้นทางเก็บไว้ในหน่วยความจำชั่วคราวก่อนทำการรวมบัญชี (Merge Accounts)
  static Future<UserAccountSnapshot> exportUserDataSnapshot({
    required String uid,
  }) async {
    if (uid.isEmpty) {
      return const UserAccountSnapshot(
        profile: {},
        motos: [],
        userHistory: [],
        driverLicenseDocs: [],
      );
    }

    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
    final profileSnap = await userRef.get();
    final motosSnap = await userRef.collection('motos').get();

    final List<MotoSnapshotItem> motoItems = [];
    for (final mDoc in motosSnap.docs) {
      await migrateLegacyMotoNotificationsIfNeeded(
        uid: uid,
        motoId: mDoc.id,
        motoData: mDoc.data(),
      );
      final remSnap = await mDoc.reference.collection('reminders').get();
      final histSnap = await mDoc.reference.collection('history').get();
      final evSnap = await mDoc.reference.collection('events').get();

      motoItems.add(
        MotoSnapshotItem(
          originalId: mDoc.id,
          data: Map<String, dynamic>.from(mDoc.data()),
          reminders: {
            for (final r in remSnap.docs)
              r.id: Map<String, dynamic>.from(r.data()),
          },
          history: histSnap.docs
              .map((h) => Map<String, dynamic>.from(h.data()))
              .toList(),
          events: evSnap.docs
              .map((e) => Map<String, dynamic>.from(e.data()))
              .toList(),
        ),
      );
    }

    final userHistSnap = await userRef.collection('history').get();
    final licenseSnap = await userRef
        .collection('notifications')
        .doc('เอกสาร')
        .collection('ใบขับขี่')
        .get();

    return UserAccountSnapshot(
      profile: Map<String, dynamic>.from(profileSnap.data() ?? const {}),
      motos: motoItems,
      userHistory: userHistSnap.docs
          .map((d) => Map<String, dynamic>.from(d.data()))
          .toList(),
      driverLicenseDocs: licenseSnap.docs
          .map((d) => Map<String, dynamic>.from(d.data()))
          .toList(),
    );
  }

  /// นำข้อมูลจากบัญชีเดิมมารวมเข้ากับบัญชีหลักอย่างปลอดภัย (จับคู่ป้ายทะเบียนซ้ำให้อัตโนมัติ ไม่ทำให้ข้อมูลหาย)
  static Future<void> importUserDataSnapshot({
    required String targetUid,
    required UserAccountSnapshot snapshot,
  }) async {
    if (targetUid.isEmpty || snapshot.isEmpty) return;

    final targetUserRef = FirebaseFirestore.instance
        .collection('users')
        .doc(targetUid);
    final existingUserSnap = await targetUserRef.get();
    final existingUser = existingUserSnap.data() ?? const <String, dynamic>{};

    final profileMerge = <String, dynamic>{};
    for (final key in [
      'username',
      'photoUrl',
      'alertLeadDays',
      'alertLeadKm',
    ]) {
      final curVal = existingUser[key];
      final srcVal = snapshot.profile[key];
      final bool curEmpty =
          curVal == null || (curVal is String && curVal.trim().isEmpty);
      final bool srcPresent =
          srcVal != null && (srcVal is! String || srcVal.trim().isNotEmpty);
      if (curEmpty && srcPresent) {
        profileMerge[key] = srcVal;
      }
    }
    if (profileMerge.isNotEmpty) {
      await targetUserRef.set(profileMerge, SetOptions(merge: true));
    }

    final existingMotosSnap = await targetUserRef.collection('motos').get();
    final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>>
    existingByPlateKey = {};
    for (final doc in existingMotosSnap.docs) {
      final d = doc.data();
      final plate = (d['plate'] ?? '').toString().trim().toLowerCase();
      final brand = (d['brand'] ?? '').toString().trim().toLowerCase();
      final model = (d['model'] ?? '').toString().trim().toLowerCase();
      if (plate.isNotEmpty) {
        existingByPlateKey['$brand|$model|$plate'] = doc;
      }
    }

    final Map<String, String> oldToNewMotoId = {};
    final List<void Function(WriteBatch)> ops = [];

    for (final mItem in snapshot.motos) {
      final plate = (mItem.data['plate'] ?? '').toString().trim().toLowerCase();
      final brand = (mItem.data['brand'] ?? '').toString().trim().toLowerCase();
      final model = (mItem.data['model'] ?? '').toString().trim().toLowerCase();
      final matchDoc = plate.isNotEmpty
          ? existingByPlateKey['$brand|$model|$plate']
          : null;

      DocumentReference<Map<String, dynamic>> targetMotoRef;
      if (matchDoc != null) {
        targetMotoRef = matchDoc.reference;
        final curDist = (matchDoc.data()['distance'] as num?)?.toInt() ?? 0;
        final impDist = (mItem.data['distance'] as num?)?.toInt() ?? 0;
        if (impDist > curDist) {
          ops.add(
            (b) => b.set(targetMotoRef, {
              'distance': impDist,
            }, SetOptions(merge: true)),
          );
        }
      } else {
        targetMotoRef = targetUserRef.collection('motos').doc();
        final motoPayload = Map<String, dynamic>.from(mItem.data)
          ..['legacyNotificationsMigrated'] = true;
        ops.add((b) => b.set(targetMotoRef, motoPayload));
      }

      oldToNewMotoId[mItem.originalId] = targetMotoRef.id;

      mItem.reminders.forEach((remId, remData) {
        final rRef = targetMotoRef.collection('reminders').doc(remId);
        ops.add((b) => b.set(rRef, remData, SetOptions(merge: true)));
      });

      for (final h in mItem.history) {
        final hRef = targetMotoRef.collection('history').doc();
        final hData = Map<String, dynamic>.from(h)
          ..['motoId'] = targetMotoRef.id;
        ops.add((b) => b.set(hRef, hData));
      }

      for (final ev in mItem.events) {
        final evRef = targetMotoRef.collection('events').doc();
        final evData = Map<String, dynamic>.from(ev)..remove('imageUrl');
        ops.add((b) => b.set(evRef, evData));
      }
    }

    for (final uh in snapshot.userHistory) {
      final uhCopy = Map<String, dynamic>.from(uh);
      final oldMotoId = (uhCopy['motoId'] ?? '').toString();
      if (oldMotoId.isNotEmpty && oldToNewMotoId.containsKey(oldMotoId)) {
        uhCopy['motoId'] = oldToNewMotoId[oldMotoId];
      }
      final ref = targetUserRef.collection('history').doc();
      ops.add((b) => b.set(ref, uhCopy));
    }

    if (snapshot.driverLicenseDocs.isNotEmpty) {
      final existingLicense = await targetUserRef
          .collection('notifications')
          .doc('เอกสาร')
          .collection('ใบขับขี่')
          .limit(1)
          .get();
      if (existingLicense.docs.isEmpty) {
        final ref = targetUserRef
            .collection('notifications')
            .doc('เอกสาร')
            .collection('ใบขับขี่')
            .doc();
        ops.add((b) => b.set(ref, snapshot.driverLicenseDocs.first));
      }
    }

    await _commitChunkedBatchOps(ops);
  }

  static Future<void> _commitChunkedBatchOps(
    List<void Function(WriteBatch)> ops,
  ) async {
    if (ops.isEmpty) return;
    const int chunkSize = 400;
    for (int start = 0; start < ops.length; start += chunkSize) {
      final batch = FirebaseFirestore.instance.batch();
      final end = (start + chunkSize < ops.length)
          ? start + chunkSize
          : ops.length;
      for (int i = start; i < end; i++) {
        ops[i](batch);
      }
      await batch.commit();
    }
  }
}

class MotoSnapshotItem {
  final String originalId;
  final Map<String, dynamic> data;
  final Map<String, Map<String, dynamic>> reminders;
  final List<Map<String, dynamic>> history;
  final List<Map<String, dynamic>> events;

  const MotoSnapshotItem({
    required this.originalId,
    required this.data,
    required this.reminders,
    required this.history,
    required this.events,
  });
}

class UserAccountSnapshot {
  final Map<String, dynamic> profile;
  final List<MotoSnapshotItem> motos;
  final List<Map<String, dynamic>> userHistory;
  final List<Map<String, dynamic>> driverLicenseDocs;

  const UserAccountSnapshot({
    required this.profile,
    required this.motos,
    required this.userHistory,
    required this.driverLicenseDocs,
  });

  bool get isEmpty =>
      motos.isEmpty && userHistory.isEmpty && driverLicenseDocs.isEmpty;

  int get totalHistoryCount =>
      userHistory.length +
      motos.fold<int>(0, (int acc, m) => acc + m.history.length);
}
