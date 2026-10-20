import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../notification_service.dart';
import '../theme/app_theme.dart';
import 'uiverse_loader.dart';
import 'addPaperNoti.dart';
import 'addServiceNoti.dart';
import 'widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  final List<Map<String, dynamic>> _menuItems = const [
    {"icon": Icons.description_rounded, "text": "แจ้งเตือนเอกสาร"},
    {"icon": Icons.construction_rounded, "text": "แจ้งเตือนงานบริการ"},
  ];

  List<Map<String, dynamic>> _notifications = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      setState(() => _isLoading = false);
      return;
    }

    setState(() => _isLoading = true);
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
      ],
    };

    try {
      final motosQuery = await userRef.collection('motos').get();
      final List<String> motoIds = motosQuery.docs
          .map((doc) => doc.id)
          .toList();

      final Map<String, String> motoLabelMap = {};
      for (var doc in motosQuery.docs) {
        final d = doc.data();
        final brand = (d['brand'] ?? '').toString().trim();
        final model = (d['model'] ?? '').toString().trim();
        final plate = (d['plate'] ?? '').toString().trim();
        final labelParts = [brand, model].where((s) => s.isNotEmpty).join(' ');
        motoLabelMap[doc.id] = plate.isNotEmpty ? '$labelParts ($plate)' : labelParts;
      }

      List<Future<QuerySnapshot>> fetchTasks = [];
      List<Map<String, String>> taskMetadatas = [];

      for (var entry in notificationStructure.entries) {
        final category = entry.key;
        final types = entry.value;

        for (String type in types) {
          fetchTasks.add(
            userRef
                .collection('notifications')
                .doc(category)
                .collection(type)
                .get(),
          );
          taskMetadatas.add({'category': category, 'type': type, 'motoId': ''});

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

      final List<QuerySnapshot> results = await Future.wait(fetchTasks);

      for (int i = 0; i < results.length; i++) {
        final querySnapshot = results[i];
        final metadata = taskMetadatas[i];

        for (var doc in querySnapshot.docs) {
          final data = doc.data() as Map<String, dynamic>;
          data['docId'] = doc.id;
          data['type'] = metadata['type'];
          data['category'] = metadata['category'];
          final mId = metadata['motoId'] ?? '';
          data['motoId'] = mId;
          data['motoLabel'] = mId.isNotEmpty ? (motoLabelMap[mId] ?? '') : '';

          if (mId.isNotEmpty) {
            data['docPath'] =
                'users/$uid/motos/$mId/notifications/${metadata['category']}/${metadata['type']}/${doc.id}';
          } else {
            data['docPath'] =
                'users/$uid/notifications/${metadata['category']}/${metadata['type']}/${doc.id}';
          }
          tempList.add(data);
        }
      }

      tempList.sort((a, b) {
        final Timestamp? tA = a['expiry_date'] as Timestamp?;
        final Timestamp? tB = b['expiry_date'] as Timestamp?;
        if (tA == null && tB == null) return 0;
        if (tA == null) return 1;
        if (tB == null) return -1;
        return tA.compareTo(tB);
      });

      // ป้องกันการแสดงผลซ้ำซ้อน: เอกสารชนิดเดียวกันของรถคันเดียวกัน มีได้เพียง 1 รายการ
      final Map<String, Map<String, dynamic>> dedupMap = {};
      for (var data in tempList) {
        final key = '${data['motoId']}_${data['category']}_${data['type']}';
        if (!dedupMap.containsKey(key)) {
          dedupMap[key] = data;
        } else {
          // ถ้ามีซ้ำซ้อน เลือกเก็บอันที่มีการอัปเดตล่าสุด
          final existing = dedupMap[key]!;
          final Timestamp? existingTs =
              (existing['updatedAt'] ?? existing['createdAt']) as Timestamp?;
          final Timestamp? currentTs =
              (data['updatedAt'] ?? data['createdAt']) as Timestamp?;
          if (currentTs != null &&
              (existingTs == null || currentTs.compareTo(existingTs) > 0)) {
            dedupMap[key] = data;
          }
        }
      }
      tempList = dedupMap.values.toList();

      for (var data in tempList) {
        final Timestamp? expiryTimestamp = data['expiry_date'] as Timestamp?;
        if (expiryTimestamp == null) continue;

        final DateTime expiryDate = expiryTimestamp.toDate();
        final String type = data['type'] ?? '';
        final String docId = data['docId'] ?? '';
        final DateTime now = DateTime.now();
        final DateTime today = DateTime(now.year, now.month, now.day);
        final DateTime expiryDay =
            DateTime(expiryDate.year, expiryDate.month, expiryDate.day);
        final int diffDays = expiryDay.difference(today).inDays;
        final String? motoLabel = data['motoLabel'] ?? data['model'];

        // ถ้าเลยกำหนด หรือเป็นวันนี้ที่เวลาหมดอายุผ่านไปแล้ว
        if (diffDays < 0 || (diffDays == 0 && expiryDate.isBefore(now))) {
          await NotificationService().showOverdueNotificationOnce(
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

            // ถ้ารอบแจ้งเตือนตรงกับวันปัจจุบัน (7 วัน, 3 วัน หรือวันนี้!) -> ส่ง LINE ทันที
            if (diffDays == days) {
              await NotificationService().sendLineAlertOnce(
                docId: docId,
                suffix: suffix,
                title: 'ใกล้หมดอายุ: $type ${schedule['label']}',
                body: body,
                motoLabel: motoLabel,
              );
            }

            DateTime scheduleTime = expiryDate.subtract(Duration(days: days));
            scheduleTime = DateTime(
              scheduleTime.year,
              scheduleTime.month,
              scheduleTime.day,
              9,
              0,
            );

            if (scheduleTime.isAfter(now)) {
              await NotificationService().scheduleNotificationOnce(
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

      if (mounted) {
        setState(() {
          _notifications = tempList;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error fetching notifications: $e");
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleMenuSelected(BuildContext context, int index) async {
    final moto = context.read<MotoProvider>().selectedMoto;
    final String motoId = moto?['id'] ?? '';
    final String motoLabel = moto != null
        ? '${moto['brand'] ?? ''} ${moto['model'] ?? ''}'.trim()
        : '';

    Widget page;
    switch (index) {
      case 0:
        page = AddPaperNotificationScreen(motoId: motoId, motoLabel: motoLabel);
        break;
      case 1:
        page = AddServiceNotificationScreen(
          motoId: motoId,
          motoLabel: motoLabel,
        );
        break;
      default:
        return;
    }

    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    );

    if (result == true) {
      _fetchNotifications();
    }
  }

  Future<void> _handleEdit(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    final String category = data['category'] ?? '';
    final String motoId = data['motoId'] ?? '';
    final String motoLabel = data['model'] ?? '';

    Widget page;
    if (category == 'เอกสาร') {
      page = AddPaperNotificationScreen(
        motoId: motoId,
        motoLabel: motoLabel,
        existingData: data,
        docPath: data['docPath'],
      );
    } else {
      page = AddServiceNotificationScreen(
        motoId: motoId,
        motoLabel: motoLabel,
        existingData: data,
        docPath: data['docPath'],
      );
    }

    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    );

    if (result == true) {
      _fetchNotifications();
    }
  }

  Widget _buildNotificationItem(Map<String, dynamic> data) {
    final type = data['type'] ?? 'ไม่ระบุประเภท';
    final category = data['category'] ?? '';
    final Timestamp? expiryTimestamp = data['expiry_date'] as Timestamp?;
    final DateTime? expiryDate = expiryTimestamp?.toDate();

    bool isExpiredOrClose = false;
    String dateText = 'ไม่มีวันหมดอายุ';

    if (expiryDate != null) {
      dateText = DateFormat('dd MMM yyyy').format(expiryDate);
      if (expiryDate.difference(DateTime.now()).inDays <= 30) {
        isExpiredOrClose = true;
      }
    }

    final IconData categoryIcon = category == 'บริการ'
        ? Icons.construction_rounded
        : Icons.description;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: category == 'บริการ'
              ? context.read<ThemeProvider>().colors.serviceBadge
              : context.read<ThemeProvider>().colors.docBadge,
          child: Icon(categoryIcon, color: Colors.white),
        ),
        title: Text(
          type,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        subtitle: Text(
          (data['motoLabel'] != null &&
                  (data['motoLabel'] as String).isNotEmpty)
              ? '$category • ${data['motoLabel']}'
              : category,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'วันหมดอายุ',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                Text(
                  dateText,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isExpiredOrClose ? Colors.red : Colors.black87,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.edit_outlined, color: Colors.grey),
              onPressed: () => _handleEdit(context, data),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: _isLoading
                ? Center(child: UiverseLoader())
                : _notifications.isEmpty
                ? const Center(child: Text('ไม่มีรายการแจ้งเตือน'))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 10, bottom: 80),
                    itemCount: _notifications.length,
                    itemBuilder: (context, index) {
                      return _buildNotificationItem(_notifications[index]);
                    },
                  ),
          ),
          Positioned.fill(
            child: ExpandableFab(
              menuItems: _menuItems,
              onItemSelected: (index) => _handleMenuSelected(context, index),
            ),
          ),
        ],
      ),
    );
  }
}
