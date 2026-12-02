import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'line_notification_service.dart';
import 'reminder_helper.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const String _scheduledKeysPrefix = 'noti_scheduled_';

  Future<void> init() async {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Bangkok'));

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('ic_notification');

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
    );

    await _plugin.initialize(settings: initSettings);

    await _requestAndroidPermissions();
  }

  Future<void> _requestAndroidPermissions() async {
    final impl = _plugin.resolvePlatformSpecificImplementation;
    final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
        impl<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;
    await androidPlugin.requestNotificationsPermission();
    await androidPlugin.requestExactAlarmsPermission();
  }

  String _scheduleKey(String docId, String suffix) =>
      '$_scheduledKeysPrefix${docId}_$suffix';

  Future<bool> _isAlreadyScheduled(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key) ?? false;
  }

  Future<void> _markAsScheduled(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }

  Future<void> clearScheduledKeys(String docId) async {
    final prefs = await SharedPreferences.getInstance();
    for (final suffix in [
      'overdue',
      '7',
      '3',
      '0',
      'km_overdue',
      'km_300',
      'line_overdue',
      'line_7',
      'line_3',
      'line_0',
      'line_km_overdue',
      'line_km_300',
    ]) {
      await prefs.remove(_scheduleKey(docId, suffix));
    }
  }

  Future<void> clearAllScheduledFlags() async {
    final prefs = await SharedPreferences.getInstance();
    final allKeys = prefs
        .getKeys()
        .where((k) => k.startsWith(_scheduledKeysPrefix))
        .toList();
    for (final k in allKeys) {
      await prefs.remove(k);
    }
  }

  static const NotificationDetails _notifDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'moto_channel_id',
      'Moto Notifications',
      channelDescription: 'แจ้งเตือนเอกสารและบริการรถมอเตอร์ไซค์',
      icon: 'ic_notification',
      importance: Importance.max,
      priority: Priority.high,
    ),
  );

  /// ส่งการแจ้งเตือนเข้า LINE ด้วยข้อความและเงื่อนไขเดียวกับ Local Notification
  Future<void> sendLineAlertOnce({
    required String docId,
    required String suffix,
    required String title,
    required String body,
    String? motoLabel,
  }) async {
    final key = _scheduleKey(docId, 'line_$suffix');
    if (await _isAlreadyScheduled(key)) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (userDoc.exists && userDoc.data()?['isLineLinked'] == true) {
        final lineUserId = userDoc.data()?['lineUserId'] as String?;
        if (lineUserId == null || lineUserId.isEmpty) return;

        final buffer = StringBuffer();
        buffer.writeln(title);
        if (motoLabel != null && motoLabel.isNotEmpty) {
          buffer.writeln('รถ: $motoLabel');
        }
        buffer.writeln(body);

        final success = await LineNotificationService.sendCustomTextMessage(
          lineUserId: lineUserId,
          text: buffer.toString(),
        );

        if (success) {
          await _markAsScheduled(key);
        }
      }
    } catch (e) {
      debugPrint("Error sending direct LINE alert: $e");
    }
  }

  Future<void> showOverdueNotificationOnce({
    required int id,
    required String docId,
    required String title,
    required String body,
    String? motoLabel,
  }) async {
    final key = _scheduleKey(docId, 'overdue');
    if (await _isAlreadyScheduled(key)) return;

    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _notifDetails,
    );
    await _markAsScheduled(key);
  }

  /// ตรวจเช็คระยะกิโลเมตร ("ถึงกิโลเมตร หรือ ถึงวัน อย่างใดอย่างหนึ่งถึงก่อน")
  /// แจ้งเตือนบนเครื่องเมื่อเหลืออีกไม่เกิน 300 กม. หรือเมื่อเกินระยะกิโลเมตรที่ตั้งไว้ (ส่วน LINE ส่งเป็นการ์ดรวมไม่ยิงแยกทีละอันให้รกแชท)
  Future<void> checkAndTriggerMileageAlert({
    required String docId,
    required String type,
    required int nextKm,
    required int currentKm,
    String? motoLabel,
  }) async {
    if (docId.isEmpty || nextKm <= 0) return;
    final int kmLeft = nextKm - currentKm;

    if (kmLeft < 0) {
      final key = _scheduleKey(docId, 'km_overdue');
      if (await _isAlreadyScheduled(key)) return;

      final title = 'เกินระยะเช็คแล้ว: $type';
      final body =
          'ไมล์ปัจจุบัน ${NumberFormat('#,###').format(currentKm)} กม. (กำหนดที่ ${NumberFormat('#,###').format(nextKm)} กม. เกินมา ${NumberFormat('#,###').format(kmLeft.abs())} กม.)';

      await _plugin.show(
        id: '${docId}_km_overdue'.hashCode.abs(),
        title: title,
        body: body,
        notificationDetails: _notifDetails,
      );
      await _markAsScheduled(key);
    } else if (kmLeft <= 300) {
      final key = _scheduleKey(docId, 'km_300');
      if (await _isAlreadyScheduled(key)) return;

      final title = kmLeft == 0
          ? 'ถึงระยะเซอร์วิสพอดี: $type'
          : 'ใกล้ถึงระยะเซอร์วิส: $type (อีก ${NumberFormat('#,###').format(kmLeft)} กม.)';
      final body =
          'ไมล์ปัจจุบัน ${NumberFormat('#,###').format(currentKm)} / กำหนด ${NumberFormat('#,###').format(nextKm)} กม.';

      await _plugin.show(
        id: '${docId}_km_300'.hashCode.abs(),
        title: title,
        body: body,
        notificationDetails: _notifDetails,
      );
      await _markAsScheduled(key);
    }
  }

  Future<void> scheduleNotificationOnce({
    required int id,
    required String docId,
    required String daysSuffix,
    required String title,
    required String body,
    required DateTime scheduledDate,
  }) async {
    final key = _scheduleKey(docId, daysSuffix);
    if (await _isAlreadyScheduled(key)) return;

    final tzDate = tz.TZDateTime.from(scheduledDate, tz.local);

    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tzDate,
      notificationDetails: _notifDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: '$docId|$daysSuffix',
    );

    await _markAsScheduled(key);
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _notifDetails,
    );
  }

  Future<void> cancelAllNotifications() async {
    await _plugin.cancelAll();
  }

  bool _isScheduling = false;
  DateTime? _lastScheduleRunAt;

  Future<List<Map<String, dynamic>>> fetchAndScheduleNotifications({
    bool force = false,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return [];

    // ป้องกันการยิงคิวรีซ้ำซ้อนหลายรอบติดกันเมื่อสลับหน้าหรือเปิดแอปพร้อมกันหลายคอมโพเนนต์
    if (_isScheduling) return [];
    if (!force &&
        _lastScheduleRunAt != null &&
        DateTime.now().difference(_lastScheduleRunAt!).inSeconds < 45) {
      return [];
    }
    _isScheduling = true;

    List<Map<String, dynamic>> tempList = [];
    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);

    final Map<String, List<String>> notificationStructure = {
      'เอกสาร': [
        'พ.ร.บ.',
        'ภาษีประจำปี',
        'ใบขับขี่',
        'ตรวจสภาพรถ',
        'ประกันภัย',
      ],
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

    try {
      final motosQuery = await userRef.collection('motos').get();
      final List<String> motoIds = [];
      final Map<String, String> motoLabelMap = {};
      final Map<String, int> motoDistanceMap = {};

      for (final doc in motosQuery.docs) {
        final d = doc.data();
        motoIds.add(doc.id);
        final brand = (d['brand'] ?? '').toString().trim();
        final model = (d['model'] ?? '').toString().trim();
        final plate = (d['plate'] ?? '').toString().trim();
        final labelParts = [brand, model].where((s) => s.isNotEmpty).join(' ');
        motoLabelMap[doc.id] = plate.isNotEmpty
            ? '$labelParts ($plate)'
            : labelParts;
        motoDistanceMap[doc.id] = (d['distance'] as num?)?.toInt() ?? 0;
      }

      List<Future<QuerySnapshot>> fetchTasks = [];
      List<Map<String, String>> taskMetadatas = [];

      for (var entry in notificationStructure.entries) {
        final category = entry.key;
        final types = entry.value;

        for (String type in types) {
          // ระดับผู้ใช้มีเฉพาะ "ใบขับขี่" เท่านั้น ตัด 18 คิวรีว่างเปล่าออกเพื่อความลื่นไหล
          if (category == 'เอกสาร' && type == 'ใบขับขี่') {
            fetchTasks.add(
              userRef
                  .collection('notifications')
                  .doc(category)
                  .collection(type)
                  .get(),
            );
            taskMetadatas.add({
              'category': category,
              'type': type,
              'motoId': '',
            });
          } else {
            for (String motoId in motoIds) {
              fetchTasks.add(
                userRef
                    .collection('motos')
                    .doc(motoId)
                    .collection('notifications')
                    .doc(category)
                    .collection(type)
                    .get(),
              );
              taskMetadatas.add({
                'category': category,
                'type': type,
                'motoId': motoId,
              });
            }
          }
        }
      }

      final List<QuerySnapshot> results = await Future.wait(fetchTasks);

      for (int i = 0; i < results.length; i++) {
        final querySnapshot = results[i];
        final metadata = taskMetadatas[i];
        final mId = metadata['motoId'] ?? '';

        for (var doc in querySnapshot.docs) {
          final data = doc.data() as Map<String, dynamic>;
          data['docId'] = doc.id;
          data['type'] = metadata['type'];
          data['category'] = metadata['category'];
          data['motoId'] = mId;
          if (mId.isNotEmpty) {
            data['motoLabel'] = motoLabelMap[mId] ?? '';
            data['docPath'] =
                'users/$uid/motos/$mId/notifications/${metadata['category']}/${metadata['type']}/${doc.id}';
          } else {
            data['docPath'] =
                'users/$uid/notifications/${metadata['category']}/${metadata['type']}/${doc.id}';
          }
          tempList.add(data);
        }
      }

      if (motoIds.isNotEmpty) {
        final reminderLists = await Future.wait(
          motoIds.map(
            (mId) => ReminderHelper.fetchMotoReminders(
              uid: uid,
              motoId: mId,
              motoLabel: motoLabelMap[mId] ?? '',
            ),
          ),
        );
        for (final list in reminderLists) {
          tempList.addAll(list);
        }
      }
      tempList = ReminderHelper.deduplicateReminders(tempList);

      tempList.sort((a, b) {
        final Timestamp? tA = a['expiry_date'] as Timestamp?;
        final Timestamp? tB = b['expiry_date'] as Timestamp?;
        if (tA == null && tB == null) return 0;
        if (tA == null) return 1;
        if (tB == null) return -1;
        return tA.compareTo(tB);
      });

      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);

      for (var data in tempList) {
        final String type = (data['type'] ?? '').toString();
        final String docId = (data['docId'] ?? '').toString();
        final String mId = (data['motoId'] ?? '').toString();
        final String? motoLabel = (data['motoLabel'] ?? data['model'])
            ?.toString();

        // 1) เช็คตามระยะกิโลเมตร (ถ้ามีการตั้ง next_km ไว้)
        final dynamic nextKmVal = data['next_km'];
        final int? nextKm = nextKmVal is num
            ? nextKmVal.toInt()
            : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);
        if (nextKm != null && mId.isNotEmpty) {
          final int currentKm = motoDistanceMap[mId] ?? 0;
          await checkAndTriggerMileageAlert(
            docId: docId,
            type: type,
            nextKm: nextKm,
            currentKm: currentKm,
            motoLabel: motoLabel,
          );
        }

        // 2) เช็คตามวันครบกำหนด (ถ้ามีการตั้ง expiry_date ไว้)
        final Timestamp? expiryTimestamp = data['expiry_date'] as Timestamp?;
        if (expiryTimestamp == null) continue;

        final DateTime expiryDate = expiryTimestamp.toDate();
        final DateTime expiryDay = DateTime(
          expiryDate.year,
          expiryDate.month,
          expiryDate.day,
        );
        final int diffDays = expiryDay.difference(today).inDays;

        if (diffDays < 0 || (diffDays == 0 && expiryDate.isBefore(now))) {
          await showOverdueNotificationOnce(
            id: '${docId}overdue'.hashCode.abs(),
            docId: docId,
            title: '⚠️ เลยกำหนดแล้ว: $type',
            body:
                'หมดอายุตั้งแต่ ${DateFormat('dd/MM/yyyy').format(expiryDate)} โปรดรีบดำเนินการ',
            motoLabel: motoLabel,
          );
        } else {
          final String body =
              'จะหมดอายุในวันที่ ${DateFormat('dd/MM/yyyy').format(expiryDate)} โปรดเตรียมตัวดำเนินการ';
          final schedules = [
            {'days': 7, 'label': '(อีก 7 วัน)', 'suffix': '7'},
            {'days': 3, 'label': '(อีก 3 วัน)', 'suffix': '3'},
            {'days': 0, 'label': '(วันนี้!)', 'suffix': '0'},
          ];

          for (var schedule in schedules) {
            final int days = schedule['days'] as int;
            final String suffix = schedule['suffix'] as String;

            DateTime scheduleTime = expiryDate.subtract(Duration(days: days));
            scheduleTime = DateTime(
              scheduleTime.year,
              scheduleTime.month,
              scheduleTime.day,
              9,
              0,
            );

            if (scheduleTime.isAfter(now)) {
              await scheduleNotificationOnce(
                id: '$docId$suffix'.hashCode.abs(),
                docId: docId,
                daysSuffix: suffix,
                title: 'ใกล้หมดอายุ: $type ${schedule['label']}',
                body: body,
                scheduledDate: scheduleTime,
              );
            }
          }
        }
      }

      _lastScheduleRunAt = DateTime.now();
      return tempList;
    } catch (e) {
      debugPrint("Error fetching notifications: $e");
      return [];
    } finally {
      _isScheduling = false;
    }
  }

  /// ตรวจสอบรายการที่ใกล้ถึงกำหนด (ทั้งวันหมดอายุ และ ระยะกิโลเมตร) และส่งแจ้งเตือนสรุปเข้า LINE
  Future<Map<String, dynamic>> checkAndSendLineNotifications({
    bool force = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return {'success': false, 'message': 'ยังไม่ได้เข้าสู่ระบบ'};
    }

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      final userData = userDoc.data();
      final isLineLinked = userData?['isLineLinked'] == true;
      final lineUserId = userData?['lineUserId'] as String?;

      if (!isLineLinked || lineUserId == null || lineUserId.isEmpty) {
        return {'success': false, 'message': 'ยังไม่ได้ผูกบัญชี LINE'};
      }

      final prefs = await SharedPreferences.getInstance();
      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final lastSentDate = prefs.getString('last_line_expiry_noti_date');

      if (!force && lastSentDate == todayStr) {
        debugPrint("LINE notification already sent today ($todayStr)");
        return {
          'success': true,
          'message': 'วันนี้ส่งแจ้งเตือนเข้า LINE แล้ว',
          'skipped': true,
        };
      }

      final motosSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('motos')
          .get();

      final Map<String, String> motoLabelMap = {};
      final Map<String, int> motoDistanceMap = {};
      final List<String> motoIds = [];
      for (var doc in motosSnapshot.docs) {
        final data = doc.data();
        final brand = data['brand'] ?? '';
        final model = data['model'] ?? '';
        final plate = data['plate'] ?? '';
        motoLabelMap[doc.id] = '$brand $model ($plate)'.trim();
        motoDistanceMap[doc.id] = (data['distance'] as num?)?.toInt() ?? 0;
        motoIds.add(doc.id);
      }

      final Map<String, List<String>> structure = {
        'เอกสาร': [
          'พ.ร.บ.',
          'ภาษีประจำปี',
          'ใบขับขี่',
          'ตรวจสภาพรถ',
          'ประกันภัย',
        ],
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

      final userRef = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid);
      List<Future<QuerySnapshot>> tasks = [];
      List<Map<String, String>> metas = [];

      for (var entry in structure.entries) {
        final category = entry.key;
        for (var type in entry.value) {
          tasks.add(
            userRef
                .collection('notifications')
                .doc(category)
                .collection(type)
                .get(),
          );
          metas.add({'category': category, 'type': type, 'motoId': ''});

          for (var motoId in motoIds) {
            tasks.add(
              userRef
                  .collection('motos')
                  .doc(motoId)
                  .collection('notifications')
                  .doc(category)
                  .collection(type)
                  .get(),
            );
            metas.add({'category': category, 'type': type, 'motoId': motoId});
          }
        }
      }

      final results = await Future.wait(tasks);
      List<Map<String, dynamic>> combinedDocs = [];
      for (int i = 0; i < results.length; i++) {
        final snapshot = results[i];
        final meta = metas[i];
        for (var doc in snapshot.docs) {
          final data = Map<String, dynamic>.from(
            doc.data() as Map<String, dynamic>,
          );
          data['type'] = meta['type'];
          data['category'] = meta['category'];
          data['motoId'] = meta['motoId'] ?? '';
          combinedDocs.add(data);
        }
      }

      if (motoIds.isNotEmpty) {
        final reminderLists = await Future.wait(
          motoIds.map(
            (mId) => ReminderHelper.fetchMotoReminders(
              uid: user.uid,
              motoId: mId,
              motoLabel: motoLabelMap[mId] ?? '',
            ),
          ),
        );
        for (final list in reminderLists) {
          combinedDocs.addAll(list);
        }
      }
      combinedDocs = ReminderHelper.deduplicateReminders(combinedDocs);

      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);
      final List<Map<String, dynamic>> expiringItems = [];

      for (final data in combinedDocs) {
        final motoId = (data['motoId'] ?? '').toString();
        final motoLabel = motoId.isNotEmpty ? (motoLabelMap[motoId] ?? '') : '';

        final expiryTimestamp = data['expiry_date'] as Timestamp?;
        int? diffDays;
        String dateStr = '';
        if (expiryTimestamp != null) {
          final expiryDate = expiryTimestamp.toDate();
          final expiryDay = DateTime(
            expiryDate.year,
            expiryDate.month,
            expiryDate.day,
          );
          diffDays = expiryDay.difference(today).inDays;
          dateStr = DateFormat('dd/MM/yyyy').format(expiryDate);
        }

        final dynamic nextKmVal = data['next_km'];
        final int? nextKm = nextKmVal is num
            ? nextKmVal.toInt()
            : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);
        final int? kmLeft = (nextKm != null && motoId.isNotEmpty)
            ? (nextKm - (motoDistanceMap[motoId] ?? 0))
            : null;

        final bool dateMatched =
            diffDays != null && diffDays <= 7 && diffDays >= -7;
        final bool kmMatched = kmLeft != null && kmLeft <= 500;

        if (!dateMatched && !kmMatched) continue;

        String statusText;
        String detailText;
        bool isOverdue = false;
        int sortPriority;

        if (kmMatched && (!dateMatched || kmLeft < 0)) {
          detailText = 'รอบกำหนด ${NumberFormat('#,###').format(nextKm)} กม.';
          if (kmLeft < 0) {
            statusText =
                'เกินระยะ ${NumberFormat('#,###').format(kmLeft.abs())} กม.';
            isOverdue = true;
            sortPriority = -100 - kmLeft.abs();
          } else if (kmLeft == 0) {
            statusText = 'ครบระยะพอดี';
            sortPriority = 0;
          } else {
            statusText = 'อีก ${NumberFormat('#,###').format(kmLeft)} กม.';
            sortPriority = (kmLeft / 50).round();
          }
        } else {
          final d = diffDays!;
          detailText = dateStr.isNotEmpty ? 'ครบกำหนด $dateStr' : '';
          if (d < 0) {
            statusText = 'เลยกำหนด ${d.abs()} วัน';
            isOverdue = true;
            sortPriority = d;
          } else if (d == 0) {
            statusText = 'ครบกำหนดวันนี้';
            sortPriority = 0;
          } else {
            statusText = 'อีก $d วัน';
            sortPriority = d;
          }
        }

        expiringItems.add({
          'type': data['type'],
          'category': data['category'],
          'motoLabel': motoLabel,
          'dateStr': dateStr,
          'detailText': detailText,
          'isOverdue': isOverdue,
          'diffDays': sortPriority,
          'statusText': statusText,
        });
      }

      expiringItems.sort(
        (a, b) => (a['diffDays'] as int).compareTo(b['diffDays'] as int),
      );

      if (expiringItems.isEmpty) {
        return {
          'success': true,
          'message': 'ไม่มีรายการที่ใกล้ถึงกำหนดใน 7 วัน หรือ 500 กม. นี้ 🎉',
          'count': 0,
        };
      }

      final sentSuccess = await LineNotificationService.sendExpirationSummary(
        lineUserId: lineUserId,
        items: expiringItems,
      );

      if (sentSuccess) {
        await prefs.setString('last_line_expiry_noti_date', todayStr);
        return {
          'success': true,
          'message':
              'ส่งการแจ้งเตือนเข้า LINE สำเร็จ (${expiringItems.length} รายการ)',
          'count': expiringItems.length,
        };
      } else {
        return {
          'success': false,
          'message': 'ไม่สามารถส่งข้อความเข้า LINE API ได้',
        };
      }
    } catch (e) {
      debugPrint("Error in checkAndSendLineNotifications: $e");
      return {'success': false, 'message': 'เกิดข้อผิดพลาด: $e'};
    }
  }
}
