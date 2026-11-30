import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../theme/app_theme.dart';
import 'uiverse_loader.dart';
import 'addPaperNoti.dart';
import 'addServiceNoti.dart';
import 'empty_state_card.dart';
import 'widget.dart';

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
  Map<String, int> _motoDistanceMap = {};
  bool _isLoading = true;
  String? _lastMotoId;
  bool _initialized = false;
  int _fetchSeq = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motoId = context.watch<MotoProvider>().selectedMoto?['id']
        ?.toString();
    if (!_initialized || motoId != _lastMotoId) {
      _initialized = true;
      _lastMotoId = motoId;
      _fetchNotifications(targetMotoId: motoId);
    }
  }

  Future<void> _fetchNotifications({String? targetMotoId}) async {
    final int seq = ++_fetchSeq;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted && seq == _fetchSeq) setState(() => _isLoading = false);
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _notifications = [];
      });
    }

    final provider = context.read<MotoProvider>();
    String? selectedMotoId =
        targetMotoId ?? provider.selectedMoto?['id']?.toString();

    if (selectedMotoId == null || selectedMotoId.isEmpty) {
      await provider.loadMotosFromFirestore(uid: uid);
      if (!mounted || seq != _fetchSeq) return;
      selectedMotoId = provider.selectedMoto?['id']?.toString();
    }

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
      if (!mounted || seq != _fetchSeq) return;

      final Map<String, String> motoLabelMap = {};
      final Map<String, int> motoDistanceMap = {};
      for (var doc in motosQuery.docs) {
        final d = doc.data();
        final brand = (d['brand'] ?? '').toString().trim();
        final model = (d['model'] ?? '').toString().trim();
        final variant = (d['variant'] ?? '').toString().trim();
        final plate = (d['plate'] ?? '').toString().trim();
        final labelParts = [
          brand,
          model,
          if (variant.isNotEmpty) '• $variant',
        ].where((s) => s.isNotEmpty).join(' ');
        motoLabelMap[doc.id] = plate.isNotEmpty
            ? '$labelParts ($plate)'
            : labelParts;
        motoDistanceMap[doc.id] = (d['distance'] as num?)?.toInt() ?? 0;
      }

      // ดึงเฉพาะรถคันที่เลือกบนแถบด้านบนเท่านั้น
      final List<String> targetMotoIds =
          (selectedMotoId != null && selectedMotoId.isNotEmpty)
          ? [selectedMotoId]
          : <String>[];

      List<Future<QuerySnapshot>> fetchTasks = [];
      List<Map<String, String>> taskMetadatas = [];

      for (var entry in notificationStructure.entries) {
        final category = entry.key;
        final types = entry.value;

        for (String type in types) {
          // ระดับผู้ใช้: ดึงเฉพาะ "ใบขับขี่" (เอกสารประจำตัวผู้ขับขี่)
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
          }

          if (type != 'ใบขับขี่') {
            for (String motoId in targetMotoIds) {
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
      if (!mounted || seq != _fetchSeq) return;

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
          data['motoLabel'] = mId.isNotEmpty
              ? (motoLabelMap[mId] ?? '')
              : 'เอกสารผู้ขับขี่ (ทุกคัน)';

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

      if (targetMotoIds.isNotEmpty) {
        final reminderLists = await Future.wait(
          targetMotoIds.map(
            (mId) => ReminderHelper.fetchMotoReminders(
              uid: uid,
              motoId: mId,
              motoLabel: motoLabelMap[mId] ?? '',
            ),
          ),
        );
        if (!mounted || seq != _fetchSeq) return;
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

        final dynamic nextKmVal = data['next_km'];
        final int? nextKm = nextKmVal is num
            ? nextKmVal.toInt()
            : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);
        if (nextKm != null && mId.isNotEmpty) {
          await NotificationService().checkAndTriggerMileageAlert(
            docId: docId,
            type: type,
            nextKm: nextKm,
            currentKm: motoDistanceMap[mId] ?? 0,
            motoLabel: motoLabel,
          );
        }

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

      if (mounted && seq == _fetchSeq) {
        setState(() {
          _motoDistanceMap = motoDistanceMap;
          _notifications = tempList;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error fetching notifications: $e");
      if (mounted && seq == _fetchSeq) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleMenuSelected(BuildContext context, int index) async {
    final moto = context.read<MotoProvider>().selectedMoto;
    final String motoId = moto?['id']?.toString() ?? '';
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

    if (result == true && mounted) {
      _fetchNotifications();
    }
  }

  Future<void> _handleEdit(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    final String category = data['category'] ?? '';
    final String motoId = data['motoId'] ?? '';
    final String motoLabel = (data['motoLabel'] ?? data['model'] ?? '')
        .toString();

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

    if (result == true && mounted) {
      _fetchNotifications();
    }
  }

  Widget _buildNotificationItem(Map<String, dynamic> data) {
    final type = (data['type'] ?? 'ไม่ระบุประเภท').toString();
    final category = (data['category'] ?? '').toString();
    final String mId = (data['motoId'] ?? '').toString();
    final String selectedOpt = (data['selected_option'] ?? '')
        .toString()
        .trim();
    final Timestamp? expiryTimestamp = data['expiry_date'] as Timestamp?;
    final DateTime? expiryDate = expiryTimestamp?.toDate();

    final dynamic nextKmVal = data['next_km'];
    final int? nextKm = nextKmVal is num
        ? nextKmVal.toInt()
        : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);
    final int currentKm = _motoDistanceMap[mId] ?? 0;

    bool isExpiredOrClose = false;
    String primaryRightLabel = 'วันครบกำหนด';
    String primaryRightValue = 'ไม่มีกำหนด';
    String? secondaryRightValue;

    if (expiryDate != null) {
      primaryRightValue = DateFormat('dd MMM yyyy').format(expiryDate);
      if (expiryDate.difference(DateTime.now()).inDays <= 30) {
        isExpiredOrClose = true;
      }
      if (nextKm != null) {
        secondaryRightValue = '${NumberFormat('#,###').format(nextKm)} กม.';
      }
    } else if (nextKm != null) {
      primaryRightLabel = 'รอบเลขไมล์';
      primaryRightValue = '${NumberFormat('#,###').format(nextKm)} กม.';
    }

    if (nextKm != null && mId.isNotEmpty && (nextKm - currentKm) <= 500) {
      isExpiredOrClose = true;
    }

    final IconData categoryIcon = category == 'บริการ'
        ? Icons.construction_rounded
        : Icons.description;

    final String baseSubtitle =
        (data['motoLabel'] != null && (data['motoLabel'] as String).isNotEmpty)
        ? '$category • ${data['motoLabel']}'
        : category;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
        ),
        subtitle: Text(
          selectedOpt.isNotEmpty
              ? '$baseSubtitle\nสเปค/ยี่ห้อ: $selectedOpt'
              : baseSubtitle,
          style: const TextStyle(fontSize: 12.5),
        ),
        isThreeLine: selectedOpt.isNotEmpty,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  primaryRightLabel,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
                Text(
                  primaryRightValue,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: isExpiredOrClose ? Colors.red : Colors.black87,
                  ),
                ),
                if (secondaryRightValue != null)
                  Text(
                    secondaryRightValue,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isExpiredOrClose ? Colors.red : Colors.blueGrey,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 4),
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
    final selectedMoto = context.watch<MotoProvider>().selectedMoto;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: _isLoading
                ? Center(child: UiverseLoader())
                : RefreshIndicator(
                    color: colors.primary,
                    backgroundColor: colors.surface,
                    onRefresh: () => _fetchNotifications(
                      targetMotoId: selectedMoto?['id']?.toString(),
                    ),
                    child: _notifications.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: BouncingScrollPhysics(),
                            ),
                            padding: const EdgeInsets.fromLTRB(20, 32, 20, 96),
                            children: [
                              AppEmptyStateCard(
                                colors: colors,
                                icon: Icons.notifications_active_outlined,
                                title: 'ยังไม่มีรายการแจ้งเตือนสำหรับรถคันนี้',
                                subtitle:
                                    'ตั้งเตือนรอบเช็คระยะอะไหล่ตามคู่มือรถ หรือวันต่ออายุ พ.ร.บ. ภาษี และประกันภัย เพื่อให้แอปและ LINE คอยเตือนล่วงหน้า',
                                actionLabel: 'แจ้งเตือนงานบริการ',
                                actionIcon: Icons.construction_rounded,
                                onAction: () => _handleMenuSelected(context, 1),
                                secondaryActionLabel: 'แจ้งเตือนเอกสาร',
                                secondaryActionIcon: Icons.description_outlined,
                                onSecondaryAction: () =>
                                    _handleMenuSelected(context, 0),
                              ),
                            ],
                          )
                        : ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: BouncingScrollPhysics(),
                            ),
                            padding: const EdgeInsets.only(
                              top: 10,
                              bottom: 80,
                            ),
                            itemCount: _notifications.length,
                            itemBuilder: (context, index) {
                              return _buildNotificationItem(
                                _notifications[index],
                              );
                            },
                          ),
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
