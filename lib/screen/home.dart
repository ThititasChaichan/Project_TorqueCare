import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../thai_oil_price_service.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'editMoto.dart';
import 'empty_state_card.dart';
import 'fuel_bottom_sheet.dart';
import 'uiverse_loader.dart';
import 'tick_bottom_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _notifications = [];
  bool _isLoading = true;
  String? _lastMotoId;
  int _lastDataVersion = -1;
  bool _initialized = false;
  int _fetchSeq = 0;
  int _selectedFilter = 0; // 0: ทั้งหมด, 1: เอกสาร, 2: บริการ

  ThaiFuelStation _oilStation = ThaiFuelStation.ptt;
  ThaiOilPriceSnapshot? _oilSnapshot;
  bool _loadingOilPrices = true;

  @override
  void initState() {
    super.initState();
    _loadOilPrices();
    // หน่วงการตั้งเวลาแจ้งเตือนพื้นหลังเล็กน้อยเพื่อให้เรนเดอร์หน้าแรกลื่นไหลทันทีโดยไม่แย่งแบนด์วิดท์
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) {
        NotificationService().fetchAndScheduleNotifications();
      }
    });
  }

  Future<void> _loadOilPrices({bool forceRefresh = false}) async {
    if (mounted) setState(() => _loadingOilPrices = true);
    try {
      final (prefStation, _) = await ThaiOilPriceService.loadUserPreferences();
      final snap = await ThaiOilPriceService.fetchLatestPrices(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _oilStation = prefStation;
        _oilSnapshot = snap;
        _loadingOilPrices = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOilPrices = false);
    }
  }

  Future<void> _changeOilStation(
    ThaiFuelStation station,
    String? currentMotoFuel,
  ) async {
    setState(() => _oilStation = station);
    await ThaiOilPriceService.saveUserPreferences(
      station: station,
      fuelType: (currentMotoFuel != null && currentMotoFuel.isNotEmpty)
          ? currentMotoFuel
          : 'แก๊สโซฮอล์ 95',
    );
  }

  Future<void> _openEditSelectedMoto(Map<String, dynamic> moto) async {
    final motoId = moto['id']?.toString();
    if (motoId == null || motoId.isEmpty) return;

    final result = await Navigator.push<dynamic>(
      context,
      MaterialPageRoute(
        builder: (_) => EditMotoPage(motoId: motoId, existingData: moto),
      ),
    );
    if (!mounted) return;
    if (result != null) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        await context.read<MotoProvider>().loadMotosFromFirestore(uid: uid);
      }
      if (mounted) {
        _fetchNotifications(silent: true);
      }
    }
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
    String? motoId = targetMotoId ?? provider.selectedMoto?['id']?.toString();

    // หากเปิดแอปมายังไม่ได้เลือกรถ ให้โหลดคันแรกของบัญชีมาเลือกให้อัตโนมัติ
    if (motoId == null || motoId.isEmpty) {
      await provider.loadMotosFromFirestore(uid: uid);
      if (!mounted || seq != _fetchSeq) return;
      motoId = provider.selectedMoto?['id']?.toString();
    }

    try {
      final driverFuture = ReminderHelper.fetchDriverLicenseReminders(uid: uid);
      final motoFuture = (motoId != null && motoId.isNotEmpty)
          ? ReminderHelper.fetchMotoReminders(
              uid: uid,
              motoId: motoId,
              motoData: provider.selectedMoto,
            )
          : Future.value(<Map<String, dynamic>>[]);

      final driverDocs = await driverFuture;
      final motoReminders = await motoFuture;
      if (!mounted || seq != _fetchSeq) return;

      List<Map<String, dynamic>> tempList = [...driverDocs, ...motoReminders];
      tempList = ReminderHelper.deduplicateReminders(tempList);

      // เรียงตาม expiry_date (ใกล้หมดอายุก่อน)
      tempList.sort((a, b) {
        final tA = a['expiry_date'] as Timestamp?;
        final tB = b['expiry_date'] as Timestamp?;
        if (tA == null && tB == null) return 0;
        if (tA == null) return 1;
        if (tB == null) return -1;
        return tA.compareTo(tB);
      });

      if (mounted && seq == _fetchSeq) {
        setState(() {
          _notifications = tempList;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching notifications: $e');
      if (mounted && seq == _fetchSeq) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showTickBottomSheet(Map<String, dynamic> data) {
    showTickBottomSheet(
      context,
      data: data,
      currentMileage:
          context.read<MotoProvider>().selectedMoto?['distance'] ?? 0,
      motoId: context.read<MotoProvider>().selectedMoto?['id'],
      onSaved: _fetchNotifications,
    );
  }

  void _openFuelLogSheet(Map<String, dynamic>? moto) {
    if (moto == null || (moto['id']?.toString().isEmpty ?? true)) {
      showAppToast(
        context,
        'กรุณาเลือกรถจักรยานยนต์ก่อนบันทึกการเติมน้ำมัน',
        isWarning: true,
      );
      return;
    }
    final brand = (moto['brand'] ?? '').toString().trim();
    final model = (moto['model'] ?? '').toString().trim();
    final plate = formatPlateWithProvince(moto['plate'], moto['plateProvince']);
    final currentKm = (moto['distance'] as num?)?.toInt() ?? 0;
    final mId = moto['id']?.toString();

    showFuelBottomSheet(
      context,
      currentMileage: currentKm,
      motoId: mId,
      motoLabel: '$brand $model ($plate)'.trim(),
      onSaved: () => _fetchNotifications(targetMotoId: mId),
    );
  }

  Future<void> _showQuickUpdateMileageDialog(Map<String, dynamic> moto) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final motoId = moto['id']?.toString();
    if (uid == null || motoId == null || motoId.isEmpty) return;

    final int currentKm = (moto['distance'] as num?)?.toInt() ?? 0;
    final ctrl = TextEditingController(text: currentKm.toString());
    String? errorText;

    final int? updatedKm = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Row(
            children: [
              Icon(Icons.speed_rounded, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'อัปเดตเลขไมล์ปัจจุบัน',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${moto['brand'] ?? ''} ${moto['model'] ?? ''} (${moto['plate'] ?? '-'})',
                style: TextStyle(fontSize: 13, color: Colors.grey[700]),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(
                  labelText: 'เลขไมล์หน้าปัดรถ (กม.)',
                  hintText:
                      'เช่น ${NumberFormat('#,###').format(currentKm + 150)}',
                  suffixText: 'กม.',
                  errorText: errorText,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'อัปเดตเลขไมล์เป็นประจำเพื่อให้ระบบเช็คระยะกิโลเมตรได้อย่างแม่นยำ',
                style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ยกเลิก'),
            ),
            ElevatedButton(
              onPressed: () {
                final val = int.tryParse(ctrl.text.trim());
                if (val == null) {
                  setDialogState(() => errorText = 'กรุณากรอกตัวเลข');
                  return;
                }
                if (val < currentKm) {
                  setDialogState(
                    () => errorText =
                        'เลขไมล์ต้องไม่น้อยกว่าเดิม (${NumberFormat('#,###').format(currentKm)} กม.)',
                  );
                  return;
                }
                if (val > 999999 ||
                    (currentKm > 0 && val - currentKm > 50000)) {
                  setDialogState(
                    () => errorText =
                        'เลขไมล์เพิ่มขึ้นสูงผิดปกติ กรุณาตรวจสอบตัวเลขอีกครั้ง',
                  );
                  return;
                }
                Navigator.pop(ctx, val);
              },
              child: const Text('บันทึกไมล์'),
            ),
          ],
        ),
      ),
    );

    if (updatedKm == null || updatedKm == currentKm) return;

    try {
      final nowTs = Timestamp.now();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(motoId)
          .update({
            'distance': updatedKm,
            'updatedAt': FieldValue.serverTimestamp(),
            'mileageLogs': FieldValue.arrayUnion([
              {'km': updatedKm, 'at': nowTs, 'label': 'อัปเดตเลขไมล์'},
            ]),
          });

      if (!mounted) return;
      context.read<MotoProvider>().updateSelectedMotoDistance(
        updatedKm,
        motoId: motoId,
        loggedAt: nowTs,
      );
      // ตรวจสอบแจ้งเตือนระยะกิโลเมตรทันทีหลังอัปเดตไมล์
      NotificationService().fetchAndScheduleNotifications();
      showAppToast(
        context,
        'อัปเดตเลขไมล์เป็น ${NumberFormat('#,###').format(updatedKm)} กม. เรียบร้อย',
      );
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'อัปเดตไมล์ไม่สำเร็จ: $e', isError: true);
      }
    }
  }

  String _formatThaiDate(DateTime? date) {
    if (date == null) return 'ไม่มีกำหนด';
    const thaiMonths = [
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
    final year = (date.year + 543) % 100;
    return '${date.day} ${thaiMonths[date.month]} $year';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final moto = context.watch<MotoProvider>().selectedMoto;
    final now = DateTime.now();

    final int currentKm = moto?['distance'] ?? 0;

    // คำนวณสถิติ
    int overdueCount = 0;
    int urgentCount = 0;
    int docCount = 0;
    int serviceCount = 0;

    for (var n in _notifications) {
      if (n['category'] == 'เอกสาร') docCount++;
      if (n['category'] == 'บริการ') serviceCount++;

      final Timestamp? ts = n['expiry_date'] as Timestamp?;
      final DateTime? exp = ts?.toDate();
      final dynamic nextKmVal = n['next_km'];
      final int? nextKm = nextKmVal is num
          ? nextKmVal.toInt()
          : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);

      final int? days = exp?.difference(now).inDays;
      final int? kmDiff = nextKm != null ? (nextKm - currentKm) : null;

      final bool isOverdue =
          (days != null && days < 0) || (kmDiff != null && kmDiff < 0);
      final bool isUrgent =
          (days != null && days >= 0 && days <= 30) ||
          (kmDiff != null && kmDiff >= 0 && kmDiff <= 1000);

      if (isOverdue) {
        overdueCount++;
      } else if (isUrgent) {
        urgentCount++;
      }
    }

    // จัดเรียงรายการทั้งหมดตามลำดับเวลาและความเร่งด่วนอย่างถูกต้อง
    List<Map<String, dynamic>> sortedNotifications = List.from(_notifications);
    sortedNotifications.sort(
      (a, b) => _compareTimelineOrder(a, b, currentKm, now),
    );

    // กรองตามหมวดหมู่ (0: ทั้งหมด, 1: เอกสาร, 2: งานบริการ)
    List<Map<String, dynamic>> displayedList = sortedNotifications;
    if (_selectedFilter == 1) {
      displayedList = sortedNotifications
          .where((n) => n['category'] == 'เอกสาร')
          .toList();
    } else if (_selectedFilter == 2) {
      displayedList = sortedNotifications
          .where((n) => n['category'] == 'บริการ')
          .toList();
    }

    return Scaffold(
      backgroundColor: colors.background,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openFuelLogSheet(moto),
        backgroundColor: colors.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        icon: const Icon(Icons.local_gas_station_rounded, size: 22),
        label: const Text(
          'เติมน้ำมัน',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ),
      body: _isLoading
          ? Center(child: UiverseLoader())
          : RefreshIndicator(
              color: colors.primary,
              backgroundColor: colors.surface,
              onRefresh: () async {
                await Future.wait([
                  _fetchNotifications(),
                  _loadOilPrices(forceRefresh: true),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                children: [
                  // 1. Motorcycle Status Card (แสดงเสมอแม้ยังไม่มีรายการแจ้งเตือน)
                  _buildHeroDashboard(
                    context,
                    moto,
                    colors,
                    overdueCount,
                    urgentCount,
                  ),

                  // 2. Live Retail Oil Price Card
                  _buildLiveOilPriceCard(colors, moto),

                  if (_notifications.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _buildEmptyState(context, colors, moto),
                    )
                  else ...[
                    // 2. Category Filter Tabs
                    _buildFilterChips(
                      colors,
                      sortedNotifications.length,
                      docCount,
                      serviceCount,
                    ),

                    // 3. Unified Timeline Container
                    if (displayedList.isEmpty)
                      _buildEmptyCategory(colors)
                    else
                      _buildTimelineContainer(
                        displayedList,
                        colors,
                        currentKm,
                        now,
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildHeroDashboard(
    BuildContext context,
    Map<String, dynamic>? moto,
    AppColors colors,
    int overdueCount,
    int urgentCount,
  ) {
    if (moto == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.two_wheeler_rounded,
                color: colors.primary,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ยังไม่ได้เลือกจักรยานยนต์',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'แตะแถบด้านบนเพื่อเลือกรถที่ต้องการจัดการ',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final brand = (moto['brand'] ?? 'รถของฉัน').toString().trim();
    final model = (moto['model'] ?? '').toString().trim();
    final variant = (moto['variant'] ?? '').toString().trim();
    final year = (moto['year'] ?? '').toString().trim();
    final fuelType = (moto['fuelType'] ?? '').toString().trim();
    final int distance = (moto['distance'] is num)
        ? (moto['distance'] as num).toInt()
        : (int.tryParse((moto['distance'] ?? '0').toString()) ?? 0);
    final profile = context.watch<MotoProvider>().selectedMotoProfile;
    final specs = profile?.specs;
    final psi = specs?.tirePressurePsi;
    final num? rawCc = specs?.engineCc ?? (moto['engineCc'] as num?);

    final subtitleParts = <String>[
      if (variant.isNotEmpty) variant,
      if (year.isNotEmpty) 'ปี $year',
      if (rawCc != null && rawCc > 0) '${rawCc.toStringAsFixed(0)} cc',
    ];

    // สถานะสุขภาพรถ (โทนพาสเทลเรียบหรู สอดคล้องกับหน้าแจ้งเตือน)
    final Color statusColor;
    final Color statusBg;
    final Color statusBorder;
    final String statusText;
    final IconData statusIcon;

    if (overdueCount > 0) {
      statusColor = kDestructiveText;
      statusBg = kDestructiveBg;
      statusBorder = kDestructiveBorder;
      statusText = 'เลยกำหนด $overdueCount';
      statusIcon = Icons.error_outline_rounded;
    } else if (urgentCount > 0) {
      statusColor = const Color(0xFFB45309);
      statusBg = const Color(0xFFFFFBEB);
      statusBorder = const Color(0xFFFDE68A);
      statusText = 'ใกล้ถึง $urgentCount';
      statusIcon = Icons.schedule_rounded;
    } else {
      statusColor = const Color(0xFF047857);
      statusBg = const Color(0xFFECFDF5);
      statusBorder = const Color(0xFFA7F3D0);
      statusText = 'สภาพปกติ';
      statusIcon = Icons.verified_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool stackStats = constraints.maxWidth < 310;

          final Widget statusPill = Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
            decoration: BoxDecoration(
              color: statusBg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: statusBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 13.5, color: statusColor),
                const SizedBox(width: 4.5),
                Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          );

          final Widget plateBox = ThaiMotoLicensePlate(
            plate: moto['plate'],
            province: moto['plateProvince'],
          );

          final Widget mileageBox = Tooltip(
            message: 'แตะเพื่ออัปเดตเลขไมล์ปัจจุบัน',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: () => _showQuickUpdateMileageDialog(moto),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: colors.primary.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.speed_rounded,
                            size: 14,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'เลขไมล์สะสม',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(3.5),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(
                              Icons.edit_rounded,
                              size: 11.5,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${NumberFormat('#,###').format(distance)} กม.',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: colors.primary,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'แตะเพื่ออัปเดตเลขไมล์',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: colors.primary.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // แถวบน: โลโก้ค่ายรถ + ชื่อรุ่น/ปี/สเปก + ป้ายสถานะสุขภาพรถ
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: buildMotoBrandLogo(
                      brand,
                      size: 32,
                      fallbackColor: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$brand $model'.trim(),
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                            height: 1.22,
                          ),
                        ),
                        if (subtitleParts.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitleParts.join(' • '),
                            style: const TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!stackStats) ...[const SizedBox(width: 8), statusPill],
                ],
              ),
              if (stackStats) ...[const SizedBox(height: 10), statusPill],

              const Padding(
                padding: EdgeInsets.symmetric(vertical: 13),
                child: Divider(height: 1, color: Color(0xFFF1F5F9)),
              ),

              // แถวกลาง: ป้ายทะเบียนรถจักรยานยนต์จริง 3 บรรทัด (สัดส่วนจริง) คู่กับกล่องเลขไมล์สะสม
              if (stackStats) ...[
                plateBox,
                const SizedBox(height: 8),
                mileageBox,
              ] else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 5, child: plateBox),
                      const SizedBox(width: 12),
                      Expanded(flex: 6, child: mileageBox),
                    ],
                  ),
                ),

              // แถวล่าง: ข้อมูลอ้างอิงด่วน (แรงดันลมยาง & เชื้อเพลิงหลัก) + ปุ่มแก้ไขข้อมูลรถ
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFF1F5F9)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (psi != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.tire_repair_rounded,
                                  size: 14.5,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'ลมยาง ${psi.front}/${psi.rearSolo} PSI',
                                  style: const TextStyle(
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          if (fuelType.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.local_gas_station_outlined,
                                  size: 14.5,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  fuelType,
                                  style: const TextStyle(
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          if (psi == null && fuelType.isEmpty)
                            const Text(
                              'ข้อมูลรถจักรยานยนต์คันที่เลือก',
                              style: TextStyle(
                                fontSize: 11.8,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF64748B),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => _openEditSelectedMoto(moto),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5.5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: colors.primary.withValues(alpha: 0.28),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.edit_outlined,
                                size: 13.5,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'แก้ไขรถ',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLiveOilPriceCard(
    AppColors colors,
    Map<String, dynamic>? selectedMoto,
  ) {
    final motoFuel = (selectedMoto?['fuelType'] ?? '').toString().trim();
    final baseFuels = <String>[
      'แก๊สโซฮอล์ 95',
      'แก๊สโซฮอล์ 91',
      'E20',
      'เบนซิน 95',
    ];
    if (motoFuel.isNotEmpty && !baseFuels.contains(motoFuel)) {
      baseFuels[baseFuels.length - 1] = motoFuel;
    }

    // จัดลำดับให้เชื้อเพลิงหลักของรถคันที่เลือกขึ้นเป็นช่องแรกเสมอ
    final orderedFuels = <String>[
      if (motoFuel.isNotEmpty && baseFuels.contains(motoFuel)) motoFuel,
      ...baseFuels.where((f) => f != motoFuel),
    ];

    final stationColor = _oilStation.brandColor;
    final snap = _oilSnapshot;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: stationColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.local_gas_station_rounded,
                  size: 19,
                  color: stationColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ราคาน้ำมันวันนี้',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    Text(
                      snap != null
                          ? 'อัปเดต ${snap.dateLabel}${snap.isFromCache ? ' (แคชล่าสุด)' : ''}'
                          : (_loadingOilPrices
                                ? 'กำลังโหลดราคาน้ำมันล่าสุด...'
                                : 'แตะปุ่มรีเฟรชเพื่อดึงราคาล่าสุด'),
                      style: const TextStyle(
                        fontSize: 11.2,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<ThaiFuelStation>(
                tooltip: 'เลือกสถานีบริการน้ำมัน',
                onSelected: (st) => _changeOilStation(st, motoFuel),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                itemBuilder: (_) => ThaiFuelStation.values.map((st) {
                  final isSelected = st == _oilStation;
                  return PopupMenuItem<ThaiFuelStation>(
                    value: st,
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: st.brandColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            st.labelTh,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (isSelected)
                          Icon(
                            Icons.check_rounded,
                            size: 17,
                            color: colors.primary,
                          ),
                      ],
                    ),
                  );
                }).toList(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: stationColor.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: stationColor.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: stationColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _oilStation.labelTh,
                        style: TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w700,
                          color: stationColor,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: stationColor,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loadingOilPrices && snap == null)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: colors.primary,
                backgroundColor: colors.primary.withValues(alpha: 0.1),
              ),
            )
          else if (snap == null)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _loadOilPrices(forceRefresh: true),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'ไม่สามารถโหลดราคาน้ำมันได้ • แตะเพื่อลองใหม่',
                      style: TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final bool singleCol = constraints.maxWidth < 290;
                final double tileWidth = singleCol
                    ? constraints.maxWidth
                    : (constraints.maxWidth - 10) / 2;

                return Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: orderedFuels.take(4).map((fuel) {
                    final price = snap.priceFor(_oilStation, fuel);
                    final diffTomorrow = snap.tomorrowDiffByFuelType[fuel];
                    final isBikeFuel = motoFuel.isNotEmpty && fuel == motoFuel;

                    return SizedBox(
                      width: tileWidth,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: isBikeFuel
                              ? colors.primary.withValues(alpha: 0.06)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isBikeFuel
                                ? colors.primary.withValues(alpha: 0.3)
                                : const Color(0xFFE2E8F0),
                            width: isBikeFuel ? 1.3 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    fuel,
                                    style: TextStyle(
                                      fontSize: 11.8,
                                      fontWeight: isBikeFuel
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isBikeFuel
                                          ? colors.primary
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                                if (isBikeFuel)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5.5,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.primary.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'รถคุณ',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: colors.primary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  price != null
                                      ? price.toStringAsFixed(2)
                                      : '-',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                    color: isBikeFuel
                                        ? colors.primary
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Text(
                                  '฿/ลิตร',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                if (diffTomorrow != null &&
                                    diffTomorrow != 0) ...[
                                  const Spacer(),
                                  Text(
                                    '${diffTomorrow > 0 ? '+' : ''}${diffTomorrow.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: diffTomorrow < 0
                                          ? const Color(0xFF059669)
                                          : kDestructiveText,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildFilterChips(
    AppColors colors,
    int totalCount,
    int docCount,
    int serviceCount,
  ) {
    final filters = [
      {'title': 'ทั้งหมด', 'count': totalCount, 'filter': 0},
      {'title': 'เอกสาร', 'count': docCount, 'filter': 1},
      {'title': 'งานบริการ', 'count': serviceCount, 'filter': 2},
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: filters.map((f) {
          final filterVal = f['filter'] as int;
          final isSelected = _selectedFilter == filterVal;

          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: filterVal < 2 ? 8.0 : 0),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selectedFilter = filterVal),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected ? colors.primary : colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? colors.primary
                          : Colors.grey.withValues(alpha: 0.2),
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.25),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : [],
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${f['title']} (${f['count']})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: isSelected ? Colors.white : Colors.grey[700],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  int _compareTimelineOrder(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
    int currentKm,
    DateTime now,
  ) {
    final Timestamp? tsA = a['expiry_date'] as Timestamp?;
    final Timestamp? tsB = b['expiry_date'] as Timestamp?;
    final DateTime? dateA = tsA?.toDate();
    final DateTime? dateB = tsB?.toDate();

    final dynamic kmValA = a['next_km'];
    final dynamic kmValB = b['next_km'];
    final int? kmA = kmValA is num
        ? kmValA.toInt()
        : (kmValA != null ? int.tryParse(kmValA.toString()) : null);
    final int? kmB = kmValB is num
        ? kmValB.toInt()
        : (kmValB != null ? int.tryParse(kmValB.toString()) : null);

    final bool isOverdueA =
        (dateA != null && dateA.isBefore(now)) ||
        (kmA != null && currentKm > kmA);
    final bool isOverdueB =
        (dateB != null && dateB.isBefore(now)) ||
        (kmB != null && currentKm > kmB);

    // 1. รายการที่เลยกำหนด (Overdue) ต้องอยู่ก่อนรายการที่ยังไม่เลยกำหนดเสมอ
    if (isOverdueA && !isOverdueB) return -1;
    if (!isOverdueA && isOverdueB) return 1;

    // 2. ถ้าทั้งสองตัวมี expiry_date -> เรียงตามลำดับเวลาจากอดีตไปหาอนาคต
    // สำหรับรายการที่เลยกำหนด: วันที่เก่าที่สุด (เช่น เลย 4 วัน เทียบกับ เลย 2 วัน)
    // 23 ต.ค. (เลย 4 วัน) จะมาก่อน 25 ต.ค. (เลย 2 วัน) เพราะ dateA.isBefore(dateB)
    if (dateA != null && dateB != null) {
      final cmp = dateA.compareTo(dateB);
      if (cmp != 0) return cmp;
    } else if (dateA != null && dateB == null) {
      return -1;
    } else if (dateA == null && dateB != null) {
      return 1;
    }

    // 3. ถ้าไม่มีวันที่ทั้งคู่ แต่มี next_km
    if (kmA != null && kmB != null) {
      final diffA = kmA - currentKm;
      final diffB = kmB - currentKm;
      final cmp = diffA.compareTo(diffB);
      if (cmp != 0) return cmp;
    } else if (kmA != null) {
      return -1;
    } else if (kmB != null) {
      return 1;
    }

    // 4. Fallback เรียงตามชื่อ
    return (a['type'] ?? '').toString().compareTo((b['type'] ?? '').toString());
  }

  Widget _buildEmptyCategory(AppColors colors) {
    return AppEmptyStateCard(
      colors: colors,
      icon: _selectedFilter == 1
          ? Icons.description_outlined
          : Icons.construction_outlined,
      title: _selectedFilter == 1
          ? 'ยังไม่มีรายการแจ้งเตือนหมวดเอกสาร'
          : 'ยังไม่มีรายการแจ้งเตือนหมวดงานบริการ',
      subtitle: 'ไม่มีรายการที่ตั้งเตือนไว้ในหมวดหมู่นี้สำหรับรถคันที่เลือก',
      actionLabel: _selectedFilter != 0 ? 'ดูรายการทั้งหมด' : null,
      actionIcon: Icons.visibility_outlined,
      onAction: _selectedFilter != 0
          ? () => setState(() => _selectedFilter = 0)
          : null,
      compact: true,
    );
  }

  Widget _buildTimelineContainer(
    List<Map<String, dynamic>> list,
    AppColors colors,
    int currentKm,
    DateTime now,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.grey.withValues(alpha: 0.15),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Icon(
                  _selectedFilter == 1
                      ? Icons.description_outlined
                      : _selectedFilter == 2
                      ? Icons.construction_outlined
                      : Icons.timeline_rounded,
                  size: 18,
                  color: _selectedFilter == 1
                      ? colors.docBadge
                      : _selectedFilter == 2
                      ? colors.serviceBadge
                      : colors.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  _selectedFilter == 1
                      ? 'เอกสาร'
                      : _selectedFilter == 2
                      ? 'งานบริการ'
                      : 'ไทม์ไลน์แจ้งเตือน',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${list.length} รายการ',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: colors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: Colors.grey.withValues(alpha: 0.12),
          ),

          // Timeline Rows
          ...List.generate(list.length, (i) {
            final isFirst = (i == 0);
            final isLast = (i == list.length - 1);
            return _buildTimelineRow(
              list[i],
              colors,
              currentKm,
              now,
              isFirst: isFirst,
              isLast: isLast,
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTimelineRow(
    Map<String, dynamic> data,
    AppColors colors,
    int currentKm,
    DateTime now, {
    required bool isFirst,
    required bool isLast,
  }) {
    final Timestamp? ts = data['expiry_date'] as Timestamp?;
    final DateTime? expiry = ts?.toDate();
    final dynamic nextKmVal = data['next_km'];
    final int? nextKm = nextKmVal is num
        ? nextKmVal.toInt()
        : (nextKmVal != null ? int.tryParse(nextKmVal.toString()) : null);

    final int? daysLeft = expiry?.difference(now).inDays;
    final int? kmLeft = nextKm != null ? (nextKm - currentKm) : null;

    final bool dayOverdue = daysLeft != null && daysLeft < 0;
    final bool kmOverdue = kmLeft != null && kmLeft < 0;
    final bool isOverdue = dayOverdue || kmOverdue;

    final bool dayUrgent = daysLeft != null && daysLeft >= 0 && daysLeft <= 7;
    final bool kmUrgent = kmLeft != null && kmLeft >= 0 && kmLeft <= 300;
    final bool isUrgent = dayUrgent || kmUrgent;

    final bool dayWarn = daysLeft != null && daysLeft > 7 && daysLeft <= 30;
    final bool kmWarn = kmLeft != null && kmLeft > 300 && kmLeft <= 1000;
    final bool isWarning = dayWarn || kmWarn;

    Color statusColor;
    Color statusBg;
    Color statusBorder;
    String statusBadgeLabel;

    if (isOverdue) {
      statusColor = const Color(0xFFDC2626);
      statusBg = const Color(0xFFFEF2F2);
      statusBorder = const Color(0xFFFECACA);
      if (kmOverdue && !dayOverdue) {
        statusBadgeLabel =
            'เกินระยะ ${NumberFormat('#,###').format(kmLeft.abs())} กม.';
      } else {
        statusBadgeLabel = 'เลยกำหนด ${daysLeft!.abs()} วัน';
      }
    } else if (isUrgent) {
      statusColor = const Color(0xFFC2410C);
      statusBg = const Color(0xFFFFF7ED);
      statusBorder = const Color(0xFFFFEDD5);
      if (kmUrgent && !dayUrgent) {
        statusBadgeLabel = 'อีก ${NumberFormat('#,###').format(kmLeft)} กม.!';
      } else {
        statusBadgeLabel = 'อีก $daysLeft วัน!';
      }
    } else if (isWarning) {
      statusColor = const Color(0xFFB45309);
      statusBg = const Color(0xFFFFFBEB);
      statusBorder = const Color(0xFFFDE68A);
      if (kmWarn && !dayWarn) {
        statusBadgeLabel = 'อีก ${NumberFormat('#,###').format(kmLeft)} กม.';
      } else {
        statusBadgeLabel = 'อีก $daysLeft วัน';
      }
    } else if (daysLeft != null || kmLeft != null) {
      statusColor = const Color(0xFF15803D);
      statusBg = const Color(0xFFF0FDF4);
      statusBorder = const Color(0xFFBBF7D0);
      statusBadgeLabel = 'ปกติ';
    } else {
      statusColor = Colors.grey.shade600;
      statusBg = Colors.grey.shade100;
      statusBorder = Colors.grey.shade300;
      statusBadgeLabel = 'ไม่มีกำหนด';
    }

    final type = data['type'] ?? 'ไม่ระบุ';
    final category = data['category'] ?? '';
    final isDoc = category == 'เอกสาร';
    final categoryColor = isDoc ? colors.docBadge : colors.serviceBadge;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showTickBottomSheet(data),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // แกนไทม์ไลน์ด้านซ้าย (เส้นต่อเนื่องไร้รอยต่อ + จุด Node จัดกึ่งกลางแกนเป๊ะ)
              SizedBox(
                width: 44,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    // เส้นแนวตั้งเชื่อมต่อ
                    if (!(isFirst && isLast))
                      Positioned(
                        top: isFirst ? 28 : 0,
                        bottom: isLast ? null : 0,
                        height: isLast ? 28 : null,
                        child: Container(
                          width: 2,
                          color: const Color(0xFFE2E8F0),
                        ),
                      ),
                    // จุด Node ไทม์ไลน์ จัดกึ่งกลางที่ y = 28.0 แน่นอน
                    Positioned(
                      top: 16,
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: Center(
                          child: _buildTimelineNode(
                            isOverdue: isOverdue,
                            isUrgent: isUrgent,
                            isWarning: isWarning,
                            hasDate: daysLeft != null || kmLeft != null,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ข้อมูลฝั่งขวา พร้อมเส้นขีดคั่นล่างในตัว
              Expanded(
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
                  padding: const EdgeInsets.fromLTRB(4, 17, 16, 17),
                  child: Row(
                    children: [
                      // เนื้อหาข้อมูล
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // แถวที่ 1: ชื่อรายการ + ป้ายหมวดหมู่
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    type,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                // ป้ายระบุหมวด
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: categoryColor.withValues(
                                      alpha: 0.08,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: categoryColor.withValues(
                                        alpha: 0.2,
                                      ),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isDoc
                                            ? Icons.description_outlined
                                            : Icons.construction_outlined,
                                        size: 11,
                                        color: categoryColor,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        category,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: categoryColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),

                            // แถวที่ 2: ป้ายสถานะ + วันที่ / ระยะทาง (แสดงครบทุกตัวอักษร)
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                // Badge สถานะ
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusBg,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: statusBorder,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    statusBadgeLabel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: statusColor,
                                    ),
                                  ),
                                ),

                                // วันครบกำหนด และ/หรือ ระยะทาง
                                Text(
                                  expiry != null && nextKm != null
                                      ? '${_formatThaiDate(expiry)} • ${NumberFormat('#,###').format(nextKm)} กม.'
                                      : (expiry != null
                                            ? 'ครบกำหนด: ${_formatThaiDate(expiry)}'
                                            : (nextKm != null
                                                  ? 'ระยะ: ${NumberFormat('#,###').format(nextKm)} กม.'
                                                  : 'ไม่มีกำหนด')),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[600],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),

                      // ปุ่มบันทึกทำรายการ (Tick)
                      Tooltip(
                        message: 'บันทึกทำรายการ',
                        child: InkWell(
                          onTap: () => _showTickBottomSheet(data),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: colors.primary.withValues(alpha: 0.25),
                                width: 1.2,
                              ),
                            ),
                            child: Icon(
                              Icons.check_rounded,
                              color: colors.primary,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineNode({
    required bool isOverdue,
    required bool isUrgent,
    required bool isWarning,
    required bool hasDate,
  }) {
    if (isOverdue) {
      return Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: const Color(0xFFDC2626),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFDC2626).withValues(alpha: 0.45),
              blurRadius: 6,
              spreadRadius: 1,
            ),
          ],
        ),
      );
    }

    if (isUrgent) {
      return Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: const Color(0xFFEA580C),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFEA580C).withValues(alpha: 0.35),
              blurRadius: 5,
            ),
          ],
        ),
      );
    }

    if (isWarning) {
      return Container(
        width: 15,
        height: 15,
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.25),
              blurRadius: 4,
            ),
          ],
        ),
      );
    }

    if (hasDate) {
      return Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(
          color: const Color(0xFF16A34A),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      );
    }

    return Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(
        color: Colors.grey.shade400,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AppColors colors,
    Map<String, dynamic>? moto,
  ) {
    return AppEmptyStateCard(
      colors: colors,
      icon: Icons.task_alt_rounded,
      title: 'ยังไม่มีรายการแจ้งเตือนของรถคันนี้',
      subtitle:
          'ขณะนี้ยังไม่มีรายการครบกำหนดซ่อมบำรุงหรือต่ออายุเอกสาร คุณสามารถตั้งแจ้งเตือนล่วงหน้าได้ที่เมนู "การแจ้งเตือน" ด้านล่าง',
    );
  }
}
