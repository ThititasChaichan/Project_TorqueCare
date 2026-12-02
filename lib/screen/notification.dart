import 'package:flutter/material.dart';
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

  static const List<String> _thaiMonthsShort = [
    '',
    'ม.ค.',
    'ก.พ.',
    'มี.ค.',
    'เม.ย.',
    'พ.ค.',
    'มิ.ย.',
    'ก.ค.',
    'ส.ค.',
    'ก.ย.',
    'ต.ค.',
    'พ.ย.',
    'ธ.ค.',
  ];

  List<Map<String, dynamic>> _notifications = [];
  Map<String, int> _motoDistanceMap = {};
  bool _isLoading = true;
  String? _lastMotoId;
  int _lastDataVersion = -1;
  bool _initialized = false;
  int _fetchSeq = 0;

  // ตัวกรองหมวดหมู่สไตล์เดียวกับหน้าประวัติ: 0 = ทั้งหมด, 1 = เอกสาร, 2 = บริการ
  int _selectedCategoryFilter = 0;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _showSearchBar = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.watch<MotoProvider>();
    final motoId = provider.selectedMoto?['id']?.toString();
    final dataVer = provider.dataVersion;

    if (!_initialized || motoId != _lastMotoId) {
      _initialized = true;
      _lastMotoId = motoId;
      _lastDataVersion = dataVer;
      _fetchNotifications(targetMotoId: motoId);
    } else if (dataVer != _lastDataVersion) {
      _lastDataVersion = dataVer;
      _fetchNotifications(targetMotoId: motoId, silent: true);
    }
  }

  Future<void> _fetchNotifications({
    String? targetMotoId,
    bool silent = false,
  }) async {
    final int seq = ++_fetchSeq;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted && seq == _fetchSeq) setState(() => _isLoading = false);
      return;
    }

    if (mounted && !silent) {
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
      // ใช้ข้อมูลรถที่โหลดไว้แล้วใน MotoProvider ทันที ไม่ต้องรอคิวรี motos ซ้ำอีกรอบ
      final Map<String, String> motoLabelMap = {};
      final Map<String, int> motoDistanceMap = {};
      final cachedMotos = provider.motoList.isNotEmpty
          ? provider.motoList
          : (provider.selectedMoto != null ? [provider.selectedMoto!] : const []);
      for (final d in cachedMotos) {
        final id = (d['id'] ?? '').toString();
        if (id.isEmpty) continue;
        final brand = (d['brand'] ?? '').toString().trim();
        final model = (d['model'] ?? '').toString().trim();
        final variant = (d['variant'] ?? '').toString().trim();
        final plate = (d['plate'] ?? '').toString().trim();
        final labelParts = [
          brand,
          model,
          if (variant.isNotEmpty) '• $variant',
        ].where((s) => s.isNotEmpty).join(' ');
        motoLabelMap[id] = plate.isNotEmpty
            ? '$labelParts ($plate)'
            : labelParts;
        motoDistanceMap[id] = (d['distance'] as num?)?.toInt() ?? 0;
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

      // แสดงผลขึ้นหน้าจอทันทีโดยไม่รอการตั้งเวลา Local Notification พื้นหลัง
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
    final provider = context.read<MotoProvider>();
    final moto = provider.selectedMoto;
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
      provider.notifyDataChanged();
      NotificationService().fetchAndScheduleNotifications(force: true);
    }
  }

  Future<void> _handleEdit(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    final provider = context.read<MotoProvider>();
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
      provider.notifyDataChanged();
      NotificationService().fetchAndScheduleNotifications(force: true);
    }
  }

  String _formatThaiDate(DateTime? date) {
    if (date == null) return 'ไม่มีกำหนด';
    final year = (date.year + 543) % 100;
    return '${date.day} ${_thaiMonthsShort[date.month]} $year';
  }

  Widget _buildSearchBarWidget(AppColors colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: _searchCtrl,
        autofocus: true,
        decoration: InputDecoration(
          hintText: 'ค้นหารายการแจ้งเตือน...',
          hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: colors.surface,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 10,
            horizontal: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: colors.primary, width: 1.5),
          ),
        ),
        onChanged: (val) => setState(() => _searchQuery = val),
      ),
    );
  }

  Widget _buildFilterRow(
    AppColors colors,
    int totalCount,
    int serviceCount,
    int docCount,
  ) {
    final filters = [
      {'title': 'ทั้งหมด', 'count': totalCount, 'filter': 0},
      {'title': 'บริการ', 'count': serviceCount, 'filter': 2},
      {'title': 'เอกสาร', 'count': docCount, 'filter': 1},
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          ...filters.map((f) {
            final filterVal = f['filter'] as int;
            final isSelected = _selectedCategoryFilter == filterVal;

            return Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () =>
                      setState(() => _selectedCategoryFilter = filterVal),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colors.primary.withValues(alpha: 0.12)
                          : colors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? colors.primary
                            : Colors.grey.withValues(alpha: 0.2),
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${f['title']} (${f['count']})',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: isSelected
                                ? colors.primary
                                : Colors.grey[700],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              setState(() {
                _showSearchBar = !_showSearchBar;
                if (!_showSearchBar) {
                  _searchCtrl.clear();
                  _searchQuery = '';
                }
              });
            },
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _showSearchBar ? colors.primary : colors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _showSearchBar
                      ? colors.primary
                      : Colors.grey.withValues(alpha: 0.2),
                ),
              ),
              child: Icon(
                _showSearchBar ? Icons.close_rounded : Icons.search_rounded,
                size: 18,
                color: _showSearchBar ? Colors.white : Colors.grey[700],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationContainer(
    List<Map<String, dynamic>> list,
    AppColors colors,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.grey.withValues(alpha: 0.15),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: List.generate(list.length, (i) {
          final isLast = i == list.length - 1;
          return _buildNotificationRow(list[i], colors, isLast: isLast);
        }),
      ),
    );
  }

  Widget _buildNotificationRow(
    Map<String, dynamic> data,
    AppColors colors, {
    required bool isLast,
  }) {
    final type = (data['type'] ?? 'ไม่ระบุรายการ').toString();
    final category = (data['category'] ?? 'บริการ').toString();
    final isDoc = category == 'เอกสาร';
    final categoryColor = isDoc ? colors.docBadge : colors.serviceBadge;
    final IconData categoryIcon = isDoc
        ? Icons.description_outlined
        : Icons.construction_outlined;

    final String mId = (data['motoId'] ?? '').toString();
    final Timestamp? expiryTimestamp = data['expiry_date'] as Timestamp?;
    final DateTime? expiryDate = expiryTimestamp?.toDate();

    final dynamic nextKmVal = data['next_km'];
    final int? nextKm = nextKmVal is num
        ? nextKmVal.toInt()
        : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);
    final int currentKm = _motoDistanceMap[mId] ?? 0;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final int? daysLeft = expiryDate != null
        ? DateTime(
            expiryDate.year,
            expiryDate.month,
            expiryDate.day,
          ).difference(today).inDays
        : null;
    final int? kmLeft = (nextKm != null && mId.isNotEmpty && currentKm > 0)
        ? (nextKm - currentKm)
        : null;

    final bool isOverdue =
        (daysLeft != null && daysLeft < 0) || (kmLeft != null && kmLeft < 0);
    final bool isUrgent =
        !isOverdue &&
        ((daysLeft != null && daysLeft <= 30) ||
            (kmLeft != null && kmLeft <= 1000));

    final String statusLabel;
    final Color statusColor;
    if (isOverdue) {
      statusLabel = 'เลยกำหนด';
      statusColor = const Color(0xFFDC2626);
    } else if (isUrgent) {
      statusLabel = 'ใกล้ถึง';
      statusColor = const Color(0xFFD97706);
    } else if (expiryDate != null || nextKm != null) {
      statusLabel = 'ปกติ';
      statusColor = const Color(0xFF16A34A);
    } else {
      statusLabel = 'ยังไม่ระบุ';
      statusColor = Colors.grey;
    }

    return InkWell(
      onTap: () => _handleEdit(context, data),
      child: Container(
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(
                  bottom: BorderSide(
                    color: Colors.grey.withValues(alpha: 0.12),
                    width: 1,
                  ),
                ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Icon Badge (สไตล์เดียวกับหน้าประวัติ)
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: categoryColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(categoryIcon, color: categoryColor, size: 22),
            ),
            const SizedBox(width: 12),

            // ชื่อรายการ + หมวดหมู่ + กำหนดการสั้นกระชับ (ไม่ซ้ำชื่อรถ/สเปครกตา)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          type,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: categoryColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: categoryColor.withValues(alpha: 0.2),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          category,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: categoryColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 10,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (expiryDate != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 12,
                              color: isOverdue
                                  ? statusColor
                                  : Colors.grey[600],
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatThaiDate(expiryDate),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isOverdue
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: isOverdue
                                    ? statusColor
                                    : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      if (nextKm != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.speed_rounded,
                              size: 12,
                              color: (kmLeft != null && kmLeft < 0)
                                  ? statusColor
                                  : colors.primary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '${NumberFormat('#,###').format(nextKm)} กม.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: (kmLeft != null && kmLeft < 0)
                                    ? statusColor
                                    : colors.primary,
                              ),
                            ),
                          ],
                        ),
                      if (expiryDate == null && nextKm == null)
                        Text(
                          'ไม่มีกำหนด',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[500],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),

            // สถานะสั้นกระชับ + ปุ่มแก้ไข (วางจังหวะเดียวกับหน้าประวัติ)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
                const SizedBox(height: 2),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: Colors.grey[400],
                  ),
                  onPressed: () => _handleEdit(context, data),
                  tooltip: 'แก้ไขรายการ',
                ),
              ],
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

    // กรองตามคำค้นหา
    List<Map<String, dynamic>> searchScoped = _notifications;
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      searchScoped = _notifications.where((item) {
        final type = (item['type'] ?? '').toString().toLowerCase();
        final cat = (item['category'] ?? '').toString().toLowerCase();
        return type.contains(q) || cat.contains(q);
      }).toList();
    }

    int docCount = 0;
    int serviceCount = 0;
    for (final n in searchScoped) {
      if (n['category'] == 'เอกสาร') {
        docCount++;
      } else if (n['category'] == 'บริการ') {
        serviceCount++;
      }
    }

    List<Map<String, dynamic>> displayedList = searchScoped;
    if (_selectedCategoryFilter == 1) {
      displayedList = searchScoped
          .where((n) => n['category'] == 'เอกสาร')
          .toList();
    } else if (_selectedCategoryFilter == 2) {
      displayedList = searchScoped
          .where((n) => n['category'] == 'บริการ')
          .toList();
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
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
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                24,
                                16,
                                96,
                              ),
                              children: [
                                AppEmptyStateCard(
                                  colors: colors,
                                  icon: Icons.notifications_active_outlined,
                                  title: 'ยังไม่มีรายการแจ้งเตือนสำหรับรถคันนี้',
                                  subtitle:
                                      'ตั้งเตือนรอบเช็คระยะอะไหล่ตามคู่มือรถ หรือวันต่ออายุ พ.ร.บ. ภาษี และประกันภัย เพื่อให้แอปและ LINE คอยเตือนล่วงหน้า',
                                  actionLabel: 'แจ้งเตือนงานบริการ',
                                  actionIcon: Icons.construction_rounded,
                                  onAction: () =>
                                      _handleMenuSelected(context, 1),
                                  secondaryActionLabel: 'แจ้งเตือนเอกสาร',
                                  secondaryActionIcon:
                                      Icons.description_outlined,
                                  onSecondaryAction: () =>
                                      _handleMenuSelected(context, 0),
                                ),
                              ],
                            )
                          : ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                96,
                              ),
                              children: [
                                if (_showSearchBar)
                                  _buildSearchBarWidget(colors),
                                _buildFilterRow(
                                  colors,
                                  searchScoped.length,
                                  serviceCount,
                                  docCount,
                                ),
                                const SizedBox(height: 6),
                                if (displayedList.isEmpty)
                                  AppEmptyStateCard(
                                    colors: colors,
                                    compact: true,
                                    icon: _searchQuery.trim().isNotEmpty
                                        ? Icons.search_off_rounded
                                        : Icons.notifications_none_rounded,
                                    title: _searchQuery.trim().isNotEmpty
                                        ? 'ไม่พบรายการที่ค้นหา'
                                        : 'ยังไม่มีรายการแจ้งเตือนในหมวดนี้',
                                    subtitle: _searchQuery.trim().isNotEmpty
                                        ? 'ลองตรวจสอบคำสะกด หรือล้างคำค้นหาเพื่อดูทั้งหมด'
                                        : 'สามารถกดปุ่ม + ด้านล่างเพื่อเพิ่มการแจ้งเตือนใหม่ได้ทันที',
                                  )
                                else
                                  _buildNotificationContainer(
                                    displayedList,
                                    colors,
                                  ),
                              ],
                            ),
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
