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
  static const String _prefAlertLeadDays = 'alert_lead_days';
  static const String _prefAlertLeadKm = 'alert_lead_km';
  static const List<int> kLeadDayOptions = [3, 7, 14, 30];
  static const List<int> kLeadKmOptions = [100, 300, 500, 1000];

  /// โหลดค่าตั้งระยะเตือนล่วงหน้าของผู้ใช้ (วันก่อนครบกำหนด และ กม. ก่อนถึงระยะ)
  Future<(int leadDays, int leadKm)> loadAlertPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    int? days = prefs.getInt(_prefAlertLeadDays);
    int? km = prefs.getInt(_prefAlertLeadKm);

    if (days == null || km == null) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        try {
          final doc = await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .get();
          final d = doc.data();
          final remoteDays = (d?['alertLeadDays'] as num?)?.toInt();
          final remoteKm = (d?['alertLeadKm'] as num?)?.toInt();
          if (remoteDays != null && remoteDays > 0) {
            days ??= remoteDays;
            await prefs.setInt(_prefAlertLeadDays, remoteDays);
          }
          if (remoteKm != null && remoteKm > 0) {
            km ??= remoteKm;
            await prefs.setInt(_prefAlertLeadKm, remoteKm);
          }
        } catch (_) {}
      }
    }

    return (days ?? 7, km ?? 300);
  }

  /// บันทึกระยะการแจ้งเตือนล่วงหน้าที่ผู้ใช้กำหนดเองทั้งในเครื่องและบนบัญชีผู้ใช้
  Future<void> saveAlertPreferences({
    required int leadDays,
    required int leadKm,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefAlertLeadDays, leadDays);
    await prefs.setInt(_prefAlertLeadKm, leadKm);

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'alertLeadDays': leadDays,
          'alertLeadKm': leadKm,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }

    await clearAllScheduledFlags();
    await cancelAllNotifications();
    await fetchAndScheduleNotifications(force: true);
  }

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
    if (docId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    for (final suffix in [
      'overdue',
      '30',
      '14',
      '7',
      '3',
      '0',
      'km_overdue',
      'km_300',
      'line_overdue',
      'line_30',
      'line_14',
      'line_7',
      'line_3',
      'line_0',
      'line_km_overdue',
      'line_km_300',
    ]) {
      await prefs.remove(_scheduleKey(docId, suffix));
    }
    for (final idKey in [
      '${docId}overdue',
      '${docId}30',
      '${docId}14',
      '${docId}7',
      '${docId}3',
      '${docId}0',
      '${docId}_km_overdue',
      '${docId}_km_300',
    ]) {
      try {
        await _plugin.cancel(id: idKey.hashCode.abs());
      } catch (_) {}
    }
  }

  /// ตั้งเวลาแจ้งเตือนล่วงหน้าสำหรับหน้ากิจกรรม / นัดหมาย (เตือนล่วงหน้า 1 วัน 09:00 น. และเช้าวันนัด 08:00 น.)
  Future<void> scheduleEventReminder({
    required String eventId,
    required String title,
    required DateTime eventDate,
    String? motoLabel,
    String? detail,
  }) async {
    if (eventId.isEmpty) return;
    await cancelEventReminder(eventId);

    final now = DateTime.now();
    final vehiclePrefix = (motoLabel != null && motoLabel.trim().isNotEmpty)
        ? '[$motoLabel] '
        : '';
    final cleanDetail = (detail ?? '').trim();
    final bodyText = cleanDetail.isNotEmpty
        ? '$vehiclePrefix$cleanDetail'
        : '$vehiclePrefixนัดหมายวันที่ ${DateFormat('dd/MM/yyyy').format(eventDate)}';

    final dayBefore9am = DateTime(
      eventDate.year,
      eventDate.month,
      eventDate.day,
      9,
      0,
    ).subtract(const Duration(days: 1));
    if (dayBefore9am.isAfter(now)) {
      await _plugin.zonedSchedule(
        id: 'event_${eventId}_1d'.hashCode.abs(),
        title: 'พรุ่งนี้มีนัดหมาย: $title',
        body: bodyText,
        scheduledDate: tz.TZDateTime.from(dayBefore9am, tz.local),
        notificationDetails: _notifDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'event|$eventId|1d',
      );
    }

    final sameDay8am = DateTime(
      eventDate.year,
      eventDate.month,
      eventDate.day,
      8,
      0,
    );
    if (sameDay8am.isAfter(now)) {
      await _plugin.zonedSchedule(
        id: 'event_${eventId}_0d'.hashCode.abs(),
        title: 'วันนี้มีกิจกรรม: $title',
        body: bodyText,
        scheduledDate: tz.TZDateTime.from(sameDay8am, tz.local),
        notificationDetails: _notifDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'event|$eventId|0d',
      );
    }
  }

  Future<void> cancelEventReminder(String eventId) async {
    if (eventId.isEmpty) return;
    for (final idKey in ['event_${eventId}_1d', 'event_${eventId}_0d']) {
      try {
        await _plugin.cancel(id: idKey.hashCode.abs());
      } catch (_) {}
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefix = '${_scheduledKeysPrefix}ev_${eventId}_';
      final keys = prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}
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
    int leadKm = 300,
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
    } else if (kmLeft <= leadKm) {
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

    try {
      final motosQuery = await userRef.collection('motos').get();
      final Map<String, String> motoLabelMap = {};
      final Map<String, int> motoDistanceMap = {};

      for (final doc in motosQuery.docs) {
        final d = doc.data();
        final brand = (d['brand'] ?? '').toString().trim();
        final model = (d['model'] ?? '').toString().trim();
        final plate = (d['plate'] ?? '').toString().trim();
        final labelParts = [brand, model].where((s) => s.isNotEmpty).join(' ');
        motoLabelMap[doc.id] = plate.isNotEmpty
            ? '$labelParts ($plate)'
            : labelParts;
        motoDistanceMap[doc.id] = (d['distance'] as num?)?.toInt() ?? 0;
      }

      final driverDocsFuture = ReminderHelper.fetchDriverLicenseReminders(
        uid: uid,
      );
      final motoReminderFutures = motosQuery.docs.map(
        (doc) => ReminderHelper.fetchMotoReminders(
          uid: uid,
          motoId: doc.id,
          motoData: doc.data(),
          motoLabel: motoLabelMap[doc.id] ?? '',
        ),
      );

      final driverDocs = await driverDocsFuture;
      final motoReminderLists = await Future.wait(motoReminderFutures);

      tempList.addAll(driverDocs);
      for (final list in motoReminderLists) {
        tempList.addAll(list);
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

      final (leadDays, leadKm) = await loadAlertPreferences();
      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);

      for (var data in tempList) {
        if (data['is_enabled'] == false) continue;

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
            leadKm: leadKm,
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
          final schedules = <Map<String, dynamic>>[
            {
              'days': leadDays,
              'label': '(อีก $leadDays วัน)',
              'suffix': '$leadDays',
            },
            if (leadDays > 3)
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

      // 3) ซิงก์นัดหมายล่วงหน้าจากหน้ากิจกรรม (กรณีล็อกอินเครื่องใหม่หรือรีสตาร์ทแอป)
      for (final motoDoc in motosQuery.docs) {
        final mId = motoDoc.id;
        final eventsSnap = await userRef
            .collection('motos')
            .doc(mId)
            .collection('events')
            .where('isUpcomingPlan', isEqualTo: true)
            .get();
        for (final evDoc in eventsSnap.docs) {
          final ev = evDoc.data();
          if (ev['notifyEnabled'] == false) continue;
          final rawDate = (ev['date'] ?? '').toString().trim();
          final parsed = DateTime.tryParse(rawDate);
          if (parsed == null) continue;
          final evDay = DateTime(parsed.year, parsed.month, parsed.day);
          if (evDay.isBefore(today)) continue;

          final syncKey = _scheduleKey('ev_${evDoc.id}', rawDate);
          if (await _isAlreadyScheduled(syncKey)) continue;
          await scheduleEventReminder(
            eventId: evDoc.id,
            title: (ev['title'] ?? 'นัดหมาย').toString(),
            eventDate: evDay,
            motoLabel: motoLabelMap[mId],
            detail: ev['detail']?.toString(),
          );
          await _markAsScheduled(syncKey);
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

      List<Map<String, dynamic>> combinedDocs = [];
      final driverDocs = await ReminderHelper.fetchDriverLicenseReminders(
        uid: user.uid,
      );
      combinedDocs.addAll(driverDocs);

      if (motosSnapshot.docs.isNotEmpty) {
        final reminderLists = await Future.wait(
          motosSnapshot.docs.map(
            (doc) => ReminderHelper.fetchMotoReminders(
              uid: user.uid,
              motoId: doc.id,
              motoData: doc.data(),
              motoLabel: motoLabelMap[doc.id] ?? '',
            ),
          ),
        );
        for (final list in reminderLists) {
          combinedDocs.addAll(list);
        }
      }
      combinedDocs = ReminderHelper.deduplicateReminders(combinedDocs);

      final (leadDays, leadKm) = await loadAlertPreferences();
      final int effectiveLineKmWindow = leadKm > 500 ? leadKm : 500;
      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);
      final List<Map<String, dynamic>> expiringItems = [];

      for (final data in combinedDocs) {
        if (data['is_enabled'] == false) continue;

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
            diffDays != null && diffDays <= leadDays && diffDays >= -7;
        final bool kmMatched =
            kmLeft != null && kmLeft <= effectiveLineKmWindow;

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
