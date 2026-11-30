import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../line_notification_service.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../reminder_helper.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'empty_state_card.dart';
import 'fuel_bottom_sheet.dart';
import 'uiverse_loader.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  List<Map<String, dynamic>> _historyList = [];
  List<Map<String, dynamic>> _activeReminders = [];
  bool _isLoading = true;
  String? _lastMotoId;
  bool _initialized = false;
  int _fetchSeq = 0;

  // สถานะการเชื่อมต่อ LINE สำหรับปุ่มส่งสรุปปลายเดือน
  bool _isLineLinked = false;
  String? _lineUserId;

  // แท็บหลัก 3 แท็บ:
  // 0 = 📅 ในเดือนนี้ (สรุปปลายเดือน + วงแหวนสัดส่วน + พยากรณ์งบหน้า)
  // 1 = 📊 เทียบรายเดือน (กราฟแท่งซ้อน 12 เดือน + เส้นค่าเฉลี่ย)
  // 2 = 🗓️ เทียบรายปี (ตารางเทียบ 4 KPI + กราฟแท่งคู่แยกตามระบบรถ)
  int _activeTab = 0;

  // สำหรับแท็บ 0: เดือนที่เลือก
  DateTime _selectedMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    1,
  );

  // สำหรับแท็บ 1: ปีที่เลือกดูรายเดือน
  int _selectedYearForMonthly = DateTime.now().year;

  // สำหรับแท็บ 2: ปีหลัก A และปีเปรียบเทียบ B
  int _yearA = DateTime.now().year;
  int _yearB = DateTime.now().year - 1;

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

  static const List<String> _thaiMonthsFull = [
    '',
    'มกราคม',
    'กุมภาพันธ์',
    'มีนาคม',
    'เมษายน',
    'พฤษภาคม',
    'มิถุนายน',
    'กรกฎาคม',
    'สิงหาคม',
    'กันยายน',
    'ตุลาคม',
    'พฤศจิกายน',
    'ธันวาคม',
  ];

  static const Map<String, List<String>> _legacyNotificationStructure = {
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

  static const Map<String, PartCategory> _partIdToCategory = {
    'OIL_ENGINE': PartCategory.fluids,
    'OIL_GEAR': PartCategory.fluids,
    'COOLANT': PartCategory.fluids,
    'BRAKE_FLUID': PartCategory.fluids,
    'OIL_FILTER': PartCategory.engine,
    'OIL_STRAINER': PartCategory.engine,
    'AIR_FILTER': PartCategory.engine,
    'SPARK_PLUG': PartCategory.engine,
    'VALVE_CLEARANCE': PartCategory.engine,
    'THROTTLE_INJECTOR': PartCategory.engine,
    'FUEL_FILTER': PartCategory.engine,
    'CVT_AIR_FILTER': PartCategory.driveTrain,
    'CVT_CLEANING': PartCategory.driveTrain,
    'YECVT_SERVICE': PartCategory.driveTrain,
    'V_BELT': PartCategory.driveTrain,
    'V_BELT_STD': PartCategory.driveTrain,
    'V_BELT_YECVT': PartCategory.driveTrain,
    'CHAIN_MAINTENANCE': PartCategory.driveTrain,
    'CHAIN_SPROCKET': PartCategory.driveTrain,
    'CLUTCH_CABLE': PartCategory.driveTrain,
    'CLUTCH_PLATES': PartCategory.driveTrain,
    'BRAKE_PAD_FRONT': PartCategory.braking,
    'BRAKE_PAD_REAR': PartCategory.braking,
    'BRAKE_SHOE_FRONT': PartCategory.braking,
    'BRAKE_SHOE_REAR': PartCategory.braking,
    'BRAKE_DISC': PartCategory.braking,
    'FORK_OIL_SEALS': PartCategory.suspension,
    'REAR_SHOCK': PartCategory.suspension,
    'WHEEL_STEERING_BEARINGS': PartCategory.wheelsTires,
    'TIRES': PartCategory.wheelsTires,
    'BATTERY': PartCategory.electrical,
    'SMART_KEY_BATTERY': PartCategory.electrical,
    'LIGHTS_HORN': PartCategory.electrical,
    'CABLES_ADJUST': PartCategory.body,
  };

  static const Map<String, String> _canonicalDisplayNameByPartId = {
    'OIL_ENGINE': 'น้ำมันเครื่อง',
    'OIL_GEAR': 'น้ำมันเฟืองท้าย',
    'TIRES': 'ยางนอก / ยางใน',
    'BRAKE_PAD_FRONT': 'ผ้าเบรก',
    'BRAKE_FLUID': 'น้ำมันเบรก',
    'SPARK_PLUG': 'หัวเทียน',
    'BATTERY': 'แบตเตอรี่',
    'FORK_OIL_SEALS': 'โช้คอัพหน้า / ซีลโช้ค',
    'WHEEL_STEERING_BEARINGS': 'ลูกปืนล้อ / ลูกปืนคอ',
  };

  static const Map<String, double> _defaultFallbackEstimateByType = {
    'พ.ร.บ.': 323,
    'ภาษีประจำปี': 100,
    'ตรวจสภาพรถ': 60,
    'ประกันภัย': 1500,
    'ใบขับขี่': 205,
    'OIL_ENGINE': 220,
    'OIL_GEAR': 90,
    'BRAKE_FLUID': 150,
    'SPARK_PLUG': 150,
    'BATTERY': 650,
    'TIRES': 1600,
    'BRAKE_PAD_FRONT': 280,
    'BRAKE_PAD_REAR': 280,
    'BRAKE_SHOE_REAR': 220,
    'AIR_FILTER': 220,
    'COOLANT': 180,
    'CHAIN_SPROCKET': 950,
    'V_BELT': 650,
  };

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
    _selectedYearForMonthly = now.year;
    _yearA = now.year;
    _yearB = now.year - 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motoId = context.watch<MotoProvider>().selectedMoto?['id']
        ?.toString();
    if (!_initialized || motoId != _lastMotoId) {
      _initialized = true;
      _lastMotoId = motoId;
      _fetchHistoryData(targetMotoId: motoId);
    }
  }

  Future<void> _fetchHistoryData({String? targetMotoId}) async {
    final int seq = ++_fetchSeq;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted && seq == _fetchSeq) setState(() => _isLoading = false);
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _historyList = [];
        _activeReminders = [];
      });
    }

    final moto = context.read<MotoProvider>().selectedMoto;
    final String? motoId = targetMotoId ?? moto?['id']?.toString();
    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);

    List<Map<String, dynamic>> tempHistory = [];
    List<Map<String, dynamic>> tempReminders = [];

    try {
      // 0. ดึงสถานะผูกบัญชี LINE ของผู้ใช้ควบคู่กัน
      final userDocFuture = userRef.get();
      final userHistoryFuture = userRef.collection('history').get();
      final motoHistoryFuture = (motoId != null && motoId.isNotEmpty)
          ? userRef.collection('motos').doc(motoId).collection('history').get()
          : null;
      final flatRemindersFuture = (motoId != null && motoId.isNotEmpty)
          ? ReminderHelper.fetchMotoReminders(uid: uid, motoId: motoId)
          : Future.value(<Map<String, dynamic>>[]);

      // เตรียมดึง notifications เดิม (เฉพาะรถคันที่เลือก + ใบขับขี่ผู้ขับขี่)
      final List<Future<QuerySnapshot<Map<String, dynamic>>>> legacyTasks = [];
      final List<Map<String, String>> legacyMeta = [];

      for (final entry in _legacyNotificationStructure.entries) {
        final category = entry.key;
        for (final type in entry.value) {
          if (category == 'เอกสาร' && type == 'ใบขับขี่') {
            legacyTasks.add(
              userRef
                  .collection('notifications')
                  .doc(category)
                  .collection(type)
                  .get(),
            );
            legacyMeta.add({'category': category, 'type': type, 'motoId': ''});
          } else if (motoId != null && motoId.isNotEmpty) {
            legacyTasks.add(
              userRef
                  .collection('motos')
                  .doc(motoId)
                  .collection('notifications')
                  .doc(category)
                  .collection(type)
                  .get(),
            );
            legacyMeta.add({
              'category': category,
              'type': type,
              'motoId': motoId,
            });
          }
        }
      }

      final userDoc = await userDocFuture;
      final userHistorySnap = await userHistoryFuture;
      final motoHistorySnap = motoHistoryFuture != null
          ? await motoHistoryFuture
          : null;
      final flatReminders = await flatRemindersFuture;
      final legacySnaps = await Future.wait(legacyTasks);

      if (!mounted || seq != _fetchSeq) return;

      final userData = userDoc.data();
      final linked = userData?['isLineLinked'] == true;
      final lineId = userData?['lineUserId']?.toString();

      // 1. ประวัติของรถคันที่เลือก
      if (motoHistorySnap != null) {
        for (final doc in motoHistorySnap.docs) {
          final data = doc.data();
          data['id'] = doc.id;
          data['docPath'] = doc.reference.path;
          tempHistory.add(data);
        }
      }

      // 2. ประวัติระดับผู้ใช้ (เฉพาะใบขับขี่ หรือรายการที่ผูกกับรถคันนี้)
      for (final doc in userHistorySnap.docs) {
        final data = doc.data();
        final itemMotoId = (data['motoId'] ?? '').toString();
        final itemType = (data['type'] ?? '').toString();
        final belongsToSelected =
            (motoId != null && motoId.isNotEmpty && itemMotoId == motoId) ||
            (itemMotoId.isEmpty && itemType == 'ใบขับขี่');
        if (!belongsToSelected) continue;

        data['id'] = doc.id;
        data['docPath'] = doc.reference.path;
        tempHistory.add(data);
      }

      tempHistory.sort((a, b) {
        final tA = _extractTimestamp(a);
        final tB = _extractTimestamp(b);
        if (tA == null && tB == null) return 0;
        if (tA == null) return 1;
        if (tB == null) return -1;
        return tB.compareTo(tA);
      });

      // 3. รวมรายการแจ้งเตือนสำหรับพยากรณ์งบและดัชนีวินัยการดูแล
      for (int i = 0; i < legacySnaps.length; i++) {
        final snap = legacySnaps[i];
        final meta = legacyMeta[i];
        for (final doc in snap.docs) {
          final data = Map<String, dynamic>.from(doc.data());
          data['docId'] = doc.id;
          data['type'] = meta['type'];
          data['category'] = meta['category'];
          data['motoId'] = meta['motoId'] ?? '';
          tempReminders.add(data);
        }
      }
      tempReminders.addAll(flatReminders);
      tempReminders = ReminderHelper.deduplicateReminders(tempReminders);

      if (mounted && seq == _fetchSeq) {
        setState(() {
          _isLineLinked = linked && lineId != null && lineId.isNotEmpty;
          _lineUserId = lineId;
          _historyList = tempHistory;
          _activeReminders = tempReminders;
          _isLoading = false;

          // ถ้าเดือนปัจจุบันไม่มีข้อมูล ให้สลับไปเดือนล่าสุดที่มีบันทึกเพื่อให้เห็นกราฟทันที
          if (tempHistory.isNotEmpty) {
            final latestDate = _extractTimestamp(tempHistory.first);
            if (latestDate != null) {
              final hasCurrent = tempHistory.any((item) {
                final d = _extractTimestamp(item);
                return d != null &&
                    d.year == _selectedMonth.year &&
                    d.month == _selectedMonth.month;
              });
              if (!hasCurrent) {
                _selectedMonth = DateTime(latestDate.year, latestDate.month, 1);
                _selectedYearForMonthly = latestDate.year;
                _yearA = latestDate.year;
                _yearB = latestDate.year - 1;
              }
            }
          }
        });
      }
    } catch (e) {
      debugPrint('Error fetching report data: $e');
      if (mounted && seq == _fetchSeq) setState(() => _isLoading = false);
    }
  }

  // ===========================================================================
  // Helpers การดึงค่าและคำนวณสถิติเชิงลึก
  // ===========================================================================

  DateTime? _extractTimestamp(Map<String, dynamic> item) {
    final dynamic val = item['doneAt'] ?? item['date'] ?? item['createdAt'];
    if (val is Timestamp) return val.toDate();
    if (val is String) return DateTime.tryParse(val);
    return null;
  }

  int? _extractMileage(Map<String, dynamic> item) {
    final dynamic raw = item['mileage'] ?? item['distance'];
    if (raw is num) {
      final v = raw.toInt();
      return v > 0 ? v : null;
    }
    if (raw is String) {
      final cleaned = raw.replaceAll(',', '').trim();
      final v = int.tryParse(cleaned);
      return (v != null && v > 0) ? v : null;
    }
    return null;
  }

  int _getCurrentOdometer(Map<String, dynamic>? moto) {
    final raw = moto?['distance'];
    if (raw is num) return raw.toInt();
    if (raw is String) {
      return int.tryParse(raw.replaceAll(',', '').trim()) ?? 0;
    }
    return 0;
  }

  bool _isServiceItem(Map<String, dynamic> item) {
    final cat = (item['category'] ?? '').toString();
    return cat == 'บริการ' || cat == 'service';
  }

  bool _isDocItem(Map<String, dynamic> item) {
    final cat = (item['category'] ?? '').toString();
    return cat == 'เอกสาร' || cat == 'document' || cat == 'paper';
  }

  bool _isFuelItem(Map<String, dynamic> item) {
    final cat = (item['category'] ?? '').toString();
    return cat == 'เชื้อเพลิง' || cat == 'fuel';
  }

  double? _extractLiters(Map<String, dynamic> item) {
    final dynamic raw = item['liters'];
    if (raw is num) {
      final v = raw.toDouble();
      return v > 0 ? v : null;
    }
    if (raw is String) {
      final v = double.tryParse(raw.trim());
      return (v != null && v > 0) ? v : null;
    }
    return null;
  }

  /// คำนวณอัตราสิ้นเปลืองเฉลี่ย (กม./ลิตร) จากรายการเติมน้ำมันที่มีเลขไมล์และจำนวนลิตร
  double? _calculateAverageKmPerLiter(List<Map<String, dynamic>> items) {
    final fuelLogs = items
        .where((it) => _isFuelItem(it))
        .toList()
      ..sort((a, b) {
        final tA = _extractTimestamp(a);
        final tB = _extractTimestamp(b);
        if (tA == null && tB == null) return 0;
        if (tA == null) return -1;
        if (tB == null) return 1;
        return tA.compareTo(tB);
      });

    if (fuelLogs.isEmpty) return null;

    // กรณีมีบันทึกเติมน้ำมันตั้งแต่ 2 ครั้งขึ้นไปที่มีเลขไมล์และลิตรครบ -> ใช้ระยะทางจริงหารลิตรที่เติมเพิ่ม
    final validTankLogs = fuelLogs
        .where((it) => _extractMileage(it) != null && _extractLiters(it) != null)
        .toList();
    if (validTankLogs.length >= 2) {
      final firstKm = _extractMileage(validTankLogs.first)!;
      final lastKm = _extractMileage(validTankLogs.last)!;
      double litersAfterFirst = 0.0;
      for (int i = 1; i < validTankLogs.length; i++) {
        litersAfterFirst += _extractLiters(validTankLogs[i]) ?? 0.0;
      }
      final dist = lastKm - firstKm;
      if (dist >= 10 && litersAfterFirst > 0) {
        final kml = dist / litersAfterFirst;
        if (kml >= 8.0 && kml <= 100.0) return kml;
      }
    }

    // กรณีเพิ่งบันทึกครั้งแรกๆ แต่มี distance_delta + เติมเต็มถัง + ลิตร
    double sumDeltaKm = 0.0;
    double sumLiters = 0.0;
    for (final it in fuelLogs) {
      final delta = (it['distance_delta'] as num?)?.toDouble();
      final liters = _extractLiters(it);
      final full = it['is_full_tank'] != false;
      if (full && delta != null && delta >= 10 && liters != null && liters > 0) {
        sumDeltaKm += delta;
        sumLiters += liters;
      }
    }
    if (sumDeltaKm >= 10 && sumLiters > 0) {
      final kml = sumDeltaKm / sumLiters;
      if (kml >= 8.0 && kml <= 100.0) return kml;
    }
    return null;
  }

  double _getItemCost(Map<String, dynamic> item) {
    final c = item['cost'];
    if (c is num) return c.toDouble();
    if (c is String) return double.tryParse(c.replaceAll(',', '')) ?? 0.0;
    return 0.0;
  }

  List<int> get _availableYears {
    final Set<int> years = {DateTime.now().year, DateTime.now().year - 1};
    for (final item in _historyList) {
      final d = _extractTimestamp(item);
      if (d != null) years.add(d.year);
    }
    final list = years.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  List<Map<String, dynamic>> _getItemsForMonth(DateTime month) {
    return _historyList.where((item) {
      final d = _extractTimestamp(item);
      return d != null && d.year == month.year && d.month == month.month;
    }).toList();
  }

  List<Map<String, dynamic>> _getItemsForYear(int year) {
    return _historyList.where((item) {
      final d = _extractTimestamp(item);
      return d != null && d.year == year;
    }).toList();
  }

  /// ยอดใช้จ่ายสะสมทั้งหมดของรถคันนี้
  double get _allTimeTotalCost =>
      _historyList.fold<double>(0.0, (acc, item) => acc + _getItemCost(item));

  /// จำนวนเดือนนับจากบันทึกแรกสุดจนถึงเดือนปัจจุบัน (ขั้นต่ำ 1 เดือน)
  int get _activeSpanMonths {
    DateTime? earliest;
    for (final item in _historyList) {
      final d = _extractTimestamp(item);
      if (d == null) continue;
      if (earliest == null || d.isBefore(earliest)) {
        earliest = d;
      }
    }
    if (earliest == null) return 1;
    final now = DateTime.now();
    final span =
        (now.year - earliest.year) * 12 + (now.month - earliest.month) + 1;
    return span.clamp(1, 9999);
  }

  /// ค่าใช้จ่ายเฉลี่ยต่อเดือนตลอดอายุการบันทึกของรถคันนี้
  double get _overallMonthlyAverage =>
      _historyList.isEmpty ? 0.0 : _allTimeTotalCost / _activeSpanMonths;

  /// คำนวณต้นทุนดูแลต่อกิโลเมตรสะสม (คืน `null` หากระยะไมล์ที่บันทึกห่างกันไม่ถึง 100 กม.)
  double? _calculateCostPerKm(Map<String, dynamic>? moto) {
    if (_historyList.isEmpty) return null;
    final List<int> kms = [];
    for (final item in _historyList) {
      final km = _extractMileage(item);
      if (km != null) kms.add(km);
    }
    if (kms.isEmpty) return null;

    final currentOdo = _getCurrentOdometer(moto);
    if (currentOdo > 0) kms.add(currentOdo);
    if (kms.length < 2) return null;

    int minKm = kms.first;
    int maxKm = kms.first;
    for (final k in kms) {
      if (k < minKm) minKm = k;
      if (k > maxKm) maxKm = k;
    }
    final deltaKm = maxKm - minKm;
    if (deltaKm < 100) return null;
    return _allTimeTotalCost / deltaKm;
  }

  /// คำนวณระยะทางที่วิ่งในปีที่กำหนด (กม.)
  int? _calculateYearMileageSpan(int year, Map<String, dynamic>? moto) {
    final items = _getItemsForYear(year);
    final List<int> kms = [];
    for (final it in items) {
      final km = _extractMileage(it);
      if (km != null) kms.add(km);
    }
    // ถ้าเป็นปีปัจจุบัน นำเลขไมล์ปัจจุบันของรถมาเป็นขอบบนได้หากมีจุดเริ่มต้นในปีนี้
    if (year == DateTime.now().year && kms.isNotEmpty) {
      final odo = _getCurrentOdometer(moto);
      if (odo > 0) kms.add(odo);
    }
    if (kms.length < 2) return null;
    int minKm = kms.first;
    int maxKm = kms.first;
    for (final k in kms) {
      if (k < minKm) minKm = k;
      if (k > maxKm) maxKm = k;
    }
    final diff = maxKm - minKm;
    return diff > 0 ? diff : null;
  }

  PartCategory _inferPartCategory(Map<String, dynamic> item) {
    final savedCat = item['part_category']?.toString();
    if (savedCat != null && savedCat.isNotEmpty) {
      return PartCategoryX.fromString(savedCat);
    }
    final rawPartId = item['part_id']?.toString();
    final typeName = (item['type'] ?? '').toString().trim();
    final normPartId = (rawPartId != null && rawPartId.isNotEmpty)
        ? ReminderHelper.normalizePartId(rawPartId)
        : ReminderHelper.legacyTypeToPartId[typeName];
    if (normPartId != null && _partIdToCategory.containsKey(normPartId)) {
      return _partIdToCategory[normPartId]!;
    }
    return PartCategory.others;
  }

  Color _colorForCategory(PartCategory cat, AppColors colors) {
    switch (cat) {
      case PartCategory.fluids:
        return const Color(0xFF0284C7);
      case PartCategory.braking:
        return const Color(0xFFE11D48);
      case PartCategory.driveTrain:
        return const Color(0xFFD97706);
      case PartCategory.wheelsTires:
        return const Color(0xFF4F46E5);
      case PartCategory.engine:
        return const Color(0xFFEA580C);
      case PartCategory.suspension:
        return const Color(0xFF0D9488);
      case PartCategory.electrical:
        return const Color(0xFF7C3AED);
      case PartCategory.body:
        return const Color(0xFF475569);
      case PartCategory.labor:
        return const Color(0xFF059669);
      case PartCategory.others:
        return colors.serviceBadge;
    }
  }

  /// คำนวณข้อมูลวงแหวนสัดส่วนค่าดูแล (รวมทั้งหมวดระบบรถและงานเอกสารให้ครบ 100%)
  List<_DonutSlice> _buildDonutSlices(
    List<Map<String, dynamic>> items,
    AppColors colors,
  ) {
    final Map<String, _DonutSliceBuilder> map = {};
    double total = 0.0;

    for (final item in items) {
      final cost = _getItemCost(item);
      if (cost <= 0) continue;
      total += cost;

      if (_isFuelItem(item)) {
        const key = 'FUEL_ALL';
        final b = map.putIfAbsent(
          key,
          () => _DonutSliceBuilder(
            key: key,
            label: 'น้ำมันเชื้อเพลิง',
            icon: Icons.local_gas_station_rounded,
            color: kFuelAccentColor,
          ),
        );
        b.cost += cost;
        b.count += 1;
      } else if (_isServiceItem(item)) {
        final cat = _inferPartCategory(item);
        final key = 'CAT_${cat.name}';
        final b = map.putIfAbsent(
          key,
          () => _DonutSliceBuilder(
            key: key,
            label: cat.labelTh,
            icon: cat.icon,
            color: _colorForCategory(cat, colors),
          ),
        );
        b.cost += cost;
        b.count += 1;
      } else {
        const key = 'DOC_ALL';
        final b = map.putIfAbsent(
          key,
          () => _DonutSliceBuilder(
            key: key,
            label: 'งานเอกสาร/ทะเบียน',
            icon: Icons.description_rounded,
            color: colors.docBadge,
          ),
        );
        b.cost += cost;
        b.count += 1;
      }
    }

    if (total <= 0) return const [];
    final list = map.values
        .map(
          (b) => _DonutSlice(
            key: b.key,
            label: b.label,
            icon: b.icon,
            color: b.color,
            cost: b.cost,
            count: b.count,
            percent: (b.cost / total) * 100,
          ),
        )
        .toList()
      ..sort((a, b) => b.cost.compareTo(a.cost));
    return list;
  }

  /// คำนวณสัดส่วนค่าใช้จ่ายแยกตามรหัสอะไหล่มาตรฐาน
  List<Map<String, dynamic>> _calculateMonthlyItemBreakdown(
    List<Map<String, dynamic>> monthItems,
    AppColors colors,
  ) {
    final Map<String, Map<String, dynamic>> itemMap = {};
    double totalCost = 0.0;

    for (final item in monthItems) {
      final rawName = (item['type'] ?? item['title'] ?? 'ไม่ระบุ')
          .toString()
          .trim();
      final cost = _getItemCost(item);
      final isService = _isServiceItem(item);
      final isFuel = _isFuelItem(item);

      String groupKey;
      String displayName = rawName;
      Color itemColor = colors.docBadge;

      if (isFuel) {
        groupKey = 'FUEL_ALL';
        displayName = 'เติมน้ำมันเชื้อเพลิง';
        itemColor = kFuelAccentColor;
      } else if (isService) {
        final cat = _inferPartCategory(item);
        itemColor = _colorForCategory(cat, colors);
        final rawPartId = item['part_id']?.toString();
        final normPartId = (rawPartId != null && rawPartId.isNotEmpty)
            ? ReminderHelper.normalizePartId(rawPartId)
            : ReminderHelper.legacyTypeToPartId[rawName];
        if (normPartId != null && normPartId.isNotEmpty) {
          groupKey = 'SRV_$normPartId';
          if (rawPartId == null &&
              _canonicalDisplayNameByPartId.containsKey(normPartId)) {
            displayName = _canonicalDisplayNameByPartId[normPartId]!;
          }
        } else {
          groupKey = 'SRV_NAME_$rawName';
        }
      } else {
        groupKey = 'DOC_$rawName';
      }

      totalCost += cost;

      if (!itemMap.containsKey(groupKey)) {
        itemMap[groupKey] = {
          'name': displayName,
          'cost': 0.0,
          'count': 0,
          'isService': isService,
          'color': itemColor,
        };
      } else if (!isFuel &&
          rawName.length > (itemMap[groupKey]!['name'] as String).length) {
        itemMap[groupKey]!['name'] = rawName;
      }

      itemMap[groupKey]!['cost'] =
          (itemMap[groupKey]!['cost'] as double) + cost;
      itemMap[groupKey]!['count'] = (itemMap[groupKey]!['count'] as int) + 1;
    }

    final List<Map<String, dynamic>> result = itemMap.values.toList()
      ..sort((a, b) => (b['cost'] as double).compareTo(a['cost'] as double));

    for (final r in result) {
      final cost = r['cost'] as double;
      r['percent'] = totalCost > 0 ? (cost / totalCost) * 100 : 0.0;
    }
    return result;
  }

  /// ประเมินสถานะการดูแลและดึงรายการที่จะครบกำหนดใน 30 วัน หรือ 1,000 กม.
  _ForecastSummary _evaluateRemindersAndForecast({
    required Map<String, dynamic>? moto,
    required MotoMaintenanceProfile? profile,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final currentKm = _getCurrentOdometer(moto);
    final variant = moto?['variant']?.toString();

    int overdueCount = 0;
    int urgentCount = 0;
    final List<_ForecastItem> upcomingItems = [];

    for (final rem in _activeReminders) {
      final type = (rem['type'] ?? 'รายการดูแล').toString().trim();
      final category = (rem['category'] ?? 'บริการ').toString().trim();
      final partId = rem['part_id']?.toString();

      int? daysLeft;
      final expiryRaw = rem['expiry_date'];
      if (expiryRaw is Timestamp) {
        final d = expiryRaw.toDate();
        final expiryDay = DateTime(d.year, d.month, d.day);
        daysLeft = expiryDay.difference(today).inDays;
      }

      int? kmLeft;
      final nextKmRaw = rem['next_km'];
      final int? nextKm = nextKmRaw is num
          ? nextKmRaw.toInt()
          : (nextKmRaw != null ? int.tryParse(nextKmRaw.toString()) : null);
      if (nextKm != null && nextKm > 0 && currentKm > 0) {
        kmLeft = nextKm - currentKm;
      }

      final bool isOverdue =
          (daysLeft != null && daysLeft < 0) || (kmLeft != null && kmLeft < 0);
      final bool isUrgent =
          !isOverdue &&
          ((daysLeft != null && daysLeft <= 15) ||
              (kmLeft != null && kmLeft <= 300));
      final bool isWithinForecastWindow =
          isOverdue ||
          (daysLeft != null && daysLeft <= 30) ||
          (kmLeft != null && kmLeft <= 1000);

      if (isOverdue) overdueCount++;
      if (isUrgent) urgentCount++;

      if (!isWithinForecastWindow) continue;

      // ประเมินงบประมาณของรายการนี้
      double estCost = 0.0;
      bool isExactUserPrice = false;
      final dynamic savedPrice =
          rem['price'] ?? rem['cost'] ?? rem['estimated_price'];
      if (savedPrice is num && savedPrice > 0) {
        estCost = savedPrice.toDouble();
        isExactUserPrice = true;
      } else if (savedPrice is String) {
        final parsed = double.tryParse(savedPrice.replaceAll(',', ''));
        if (parsed != null && parsed > 0) {
          estCost = parsed;
          isExactUserPrice = true;
        }
      }

      if (estCost <= 0) {
        final matchedPart = ReminderHelper.findMatchingPart(
          profile,
          partId: partId,
          typeName: type,
          variant: variant,
        );
        if (matchedPart != null && matchedPart.estimatedPrice > 0) {
          estCost = matchedPart.estimatedPrice;
        } else {
          final normId = (partId != null && partId.isNotEmpty)
              ? ReminderHelper.normalizePartId(partId)
              : ReminderHelper.legacyTypeToPartId[type];
          estCost =
              _defaultFallbackEstimateByType[type] ??
              (normId != null ? _defaultFallbackEstimateByType[normId] : null) ??
              0.0;
        }
      }

      // ข้อความป้ายกำหนดการ
      String dueLabel;
      int sortScore;
      if (kmLeft != null && kmLeft < 0) {
        dueLabel = 'เลยระยะ ${NumberFormat('#,###').format(kmLeft.abs())} กม.';
        sortScore = kmLeft; // ติดลบขึ้นก่อน
      } else if (daysLeft != null && daysLeft < 0) {
        dueLabel = 'เลยกำหนด ${daysLeft.abs()} วัน';
        sortScore = daysLeft * 10;
      } else if (kmLeft != null &&
          (daysLeft == null || (kmLeft / 30.0) <= daysLeft)) {
        dueLabel = kmLeft == 0
            ? 'ครบระยะไมล์พอดี'
            : 'อีก ${NumberFormat('#,###').format(kmLeft)} กม.';
        sortScore = kmLeft;
      } else if (daysLeft != null) {
        dueLabel = daysLeft == 0 ? 'ครบกำหนดวันนี้' : 'อีก $daysLeft วัน';
        sortScore = daysLeft * 30;
      } else {
        dueLabel = 'ใกล้ครบกำหนด';
        sortScore = 9999;
      }

      upcomingItems.add(
        _ForecastItem(
          title: type,
          isService: category != 'เอกสาร',
          dueLabel: dueLabel,
          isOverdue: isOverdue,
          estimatedCost: estCost,
          isExactUserPrice: isExactUserPrice,
          sortScore: sortScore,
        ),
      );
    }

    upcomingItems.sort((a, b) => a.sortScore.compareTo(b.sortScore));
    final totalForecast = upcomingItems.fold<double>(
      0.0,
      (acc, it) => acc + it.estimatedCost,
    );

    return _ForecastSummary(
      totalReminders: _activeReminders.length,
      overdueCount: overdueCount,
      urgentCount: urgentCount,
      upcomingItems: upcomingItems,
      totalEstimatedBudget: totalForecast,
    );
  }

  String _formatCompactBaht(double value) {
    if (value >= 10000) {
      return '${(value / 1000).toStringAsFixed(0)}k';
    }
    if (value >= 1000) {
      final k = value / 1000;
      return k == k.roundToDouble()
          ? '${k.toInt()}k'
          : '${k.toStringAsFixed(1)}k';
    }
    return NumberFormat('#,##0').format(value);
  }

  // ===========================================================================
  // Bottom Sheet สรุปปลายเดือน (ส่งเข้า LINE / คัดลอกข้อความ)
  // ===========================================================================

  String _composeMonthlyDigestText({
    required Map<String, dynamic>? moto,
    required DateTime month,
    required double totalCost,
    required double fuelCost,
    required int fuelCount,
    required double serviceCost,
    required int serviceCount,
    required double docCost,
    required int docCount,
    required List<Map<String, dynamic>> itemBreakdown,
    required _ForecastSummary forecast,
  }) {
    final brand = (moto?['brand'] ?? '').toString().trim();
    final model = (moto?['model'] ?? '').toString().trim();
    final variant = (moto?['variant'] ?? '').toString().trim();
    final plate = formatPlateWithProvince(
      moto?['plate'],
      moto?['plateProvince'],
    );
    final odo = _getCurrentOdometer(moto);
    final bikeName = [
      brand,
      model,
      if (variant.isNotEmpty) '• $variant',
    ].where((s) => s.isNotEmpty).join(' ');

    final monthLabel = '${_thaiMonthsFull[month.month]} ${month.year + 543}';
    final fmt = NumberFormat('#,##0');
    final sb = StringBuffer();

    sb.writeln('📊 สรุปการดูแลรถประจำเดือน$monthLabel');
    if (bikeName.isNotEmpty) {
      sb.writeln('🏍️ $bikeName ($plate)');
    }
    if (odo > 0) {
      sb.writeln('🛣️ เลขไมล์ปัจจุบัน: ${fmt.format(odo)} กม.');
    }
    sb.writeln('────────────────────');
    sb.writeln(
      '💰 ยอดใช้จ่ายเดือนนี้: ฿${fmt.format(totalCost)} (${fuelCount + serviceCount + docCount} รายการ)',
    );
    if (fuelCount > 0 || serviceCount > 0 || docCount > 0) {
      if (fuelCount > 0) {
        sb.writeln(
          ' • เติมน้ำมันเชื้อเพลิง: ฿${fmt.format(fuelCost)} ($fuelCount ครั้ง)',
        );
      }
      sb.writeln(
        ' • งานซ่อมบำรุง: ฿${fmt.format(serviceCost)} ($serviceCount ครั้ง)',
      );
      sb.writeln(' • งานเอกสาร: ฿${fmt.format(docCost)} ($docCount ครั้ง)');
    }
    if (itemBreakdown.isNotEmpty) {
      final top = itemBreakdown.first;
      sb.writeln(
        '🏆 รายการหลัก: ${top['name']} (฿${fmt.format(top['cost'])})',
      );
    }
    sb.writeln('────────────────────');
    if (forecast.upcomingItems.isEmpty) {
      sb.writeln('✅ แผน 30 วัน / 1,000 กม. ข้างหน้า: ยังไม่มีรายการครบกำหนด');
    } else {
      sb.writeln(
        '🔮 งบที่ควรเตรียมรอบถัดไป: ~฿${fmt.format(forecast.totalEstimatedBudget)}',
      );
      for (final up in forecast.upcomingItems.take(4)) {
        final priceTag = up.estimatedCost > 0
            ? ' (~฿${fmt.format(up.estimatedCost)})'
            : '';
        sb.writeln(' • ${up.title}: ${up.dueLabel}$priceTag');
      }
      if (forecast.upcomingItems.length > 4) {
        sb.writeln(
          ' • และอีก ${forecast.upcomingItems.length - 4} รายการในแอป',
        );
      }
    }
    return sb.toString().trim();
  }

  void _showMonthlyDigestSheet({
    required AppColors colors,
    required String digestText,
    required String monthTitle,
  }) {
    bool isSendingLine = false;
    final messenger = ScaffoldMessenger.of(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.of(context).padding.bottom + 20,
            ),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.summarize_rounded,
                        color: colors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'สรุปปลายเดือน$monthTitle',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            'ส่งเก็บเข้าแชท LINE หรือคัดลอกข้อความสรุป',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 240),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      digestText,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.55,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: digestText),
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'คัดลอกข้อความสรุปปลายเดือนเรียบร้อยแล้ว',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.primary,
                          side: BorderSide(
                            color: colors.primary.withValues(alpha: 0.5),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text(
                          'คัดลอกสรุป',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isSendingLine
                            ? null
                            : () async {
                                if (!_isLineLinked ||
                                    _lineUserId == null ||
                                    _lineUserId!.isEmpty) {
                                  await Clipboard.setData(
                                    ClipboardData(text: digestText),
                                  );
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'บัญชียังไม่ได้เชื่อม LINE — คัดลอกข้อความสรุปให้แทนแล้ว (เชื่อม LINE ได้ที่หน้าตั้งค่า)',
                                      ),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  return;
                                }

                                setSheetState(() => isSendingLine = true);
                                final ok =
                                    await LineNotificationService.sendCustomTextMessage(
                                      lineUserId: _lineUserId!,
                                      text: digestText,
                                    );
                                if (!ctx.mounted) return;
                                setSheetState(() => isSendingLine = false);
                                Navigator.pop(ctx);
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'ส่งรายงานสรุปปลายเดือนเข้า LINE เรียบร้อยแล้ว'
                                          : 'ส่งเข้า LINE ไม่สำเร็จ กรุณาลองกดคัดลอกข้อความแทน',
                                    ),
                                    backgroundColor: ok
                                        ? const Color(0xFF06C755)
                                        : const Color(0xFFDC2626),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06C755),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: isSendingLine
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 17),
                        label: Text(
                          isSendingLine ? 'กำลังส่ง...' : 'ส่งเข้า LINE',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ===========================================================================
  // Dialogs เลือกเดือน/ปี พ.ศ.
  // ===========================================================================

  void _showMonthYearPickerDialog() {
    final colors = context.read<ThemeProvider>().colors;
    int pickerYear = _selectedMonth.year;
    final int pickerMonth = _selectedMonth.month;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final thaiYear = pickerYear + 543;
          return AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            title: Row(
              children: [
                const Expanded(
                  child: Text(
                    'เลือกเดือนที่ต้องการดูสถิติ',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: () => setDialogState(() => pickerYear--),
                      ),
                      Text(
                        'พ.ศ. $thaiYear',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: () => setDialogState(() => pickerYear++),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(12, (index) {
                    final monthNum = index + 1;
                    final isSelected =
                        pickerYear == _selectedMonth.year &&
                        pickerMonth == monthNum;

                    final hasData = _historyList.any((item) {
                      final d = _extractTimestamp(item);
                      return d != null &&
                          d.year == pickerYear &&
                          d.month == monthNum;
                    });

                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setState(() {
                          _selectedMonth = DateTime(pickerYear, monthNum, 1);
                        });
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        width: 68,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colors.primary
                              : hasData
                              ? colors.primary.withValues(alpha: 0.08)
                              : colors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? colors.primary
                                : hasData
                                ? colors.primary.withValues(alpha: 0.3)
                                : Colors.grey.shade300,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _thaiMonthsShort[monthNum],
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSelected || hasData
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: isSelected
                                    ? Colors.white
                                    : hasData
                                    ? colors.primary
                                    : Colors.grey.shade600,
                              ),
                            ),
                            if (hasData) ...[
                              const SizedBox(height: 3),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? Colors.white
                                      : colors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showYearPickerDialog({
    required bool isForMonthlyView,
    bool isYearA = true,
  }) {
    final colors = context.read<ThemeProvider>().colors;
    final years = _availableYears;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'เลือกปี พ.ศ.',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: years.map((y) {
            final isSelected = isForMonthlyView
                ? y == _selectedYearForMonthly
                : (isYearA ? y == _yearA : y == _yearB);
            final thaiYear = y + 543;
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                setState(() {
                  if (isForMonthlyView) {
                    _selectedYearForMonthly = y;
                  } else {
                    if (isYearA) {
                      _yearA = y;
                    } else {
                      _yearB = y;
                    }
                  }
                });
                Navigator.pop(ctx);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? colors.primary : colors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? colors.primary : Colors.grey.shade300,
                  ),
                ),
                child: Text(
                  'พ.ศ. $thaiYear',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : colors.textPrimary,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  // ===========================================================================
  // Build หลัก
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final motoProvider = context.watch<MotoProvider>();
    final moto = motoProvider.selectedMoto;
    final profile = motoProvider.selectedMotoProfile;
    final forecast = _evaluateRemindersAndForecast(
      moto: moto,
      profile: profile,
    );

    return Scaffold(
      backgroundColor: colors.background,
      body: _isLoading
          ? Center(child: UiverseLoader())
          : RefreshIndicator(
              color: colors.primary,
              backgroundColor: colors.surface,
              onRefresh: _fetchHistoryData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. การ์ดภาพรวมรถ + ดัชนีสุขภาพการดูแล 3 ช่อง
                    _buildVehicleExecutiveCard(colors, moto, forecast),
                    const SizedBox(height: 12),

                    if (_historyList.isEmpty) ...[
                      AppEmptyStateCard(
                        colors: colors,
                        icon: Icons.insights_rounded,
                        title: 'ยังไม่มีข้อมูลสถิติของรถคันนี้',
                        subtitle:
                            'เมื่อมีการบันทึกประวัติซ่อมบำรุงหรือต่ออายุเอกสาร ระบบจะวิเคราะห์แผนภูมิสัดส่วน สรุปปลายเดือน และเปรียบเทียบรายปีให้อัตโนมัติ',
                      ),
                      if (_activeReminders.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildUpcomingForecastCard(colors, forecast),
                      ],
                    ] else ...[
                      // 2. แถบสลับ 3 แท็บหลัก (ในเดือนนี้ | เทียบรายเดือน | เทียบรายปี)
                      _buildMainTabSwitcher(colors),
                      const SizedBox(height: 16),

                      // 3. เนื้อหาตามแท็บที่เลือก
                      if (_activeTab == 0)
                        _buildWithinMonthView(colors, moto, forecast)
                      else if (_activeTab == 1)
                        _buildMonthComparisonView(colors)
                      else
                        _buildYearComparisonView(colors, moto),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  // ===========================================================================
  // ส่วนหัวคงที่: Vehicle Executive Overview Card + 3-KPI Health Strip
  // ===========================================================================

  Widget _buildVehicleExecutiveCard(
    AppColors colors,
    Map<String, dynamic>? moto,
    _ForecastSummary forecast,
  ) {
    final brand = (moto?['brand'] ?? '').toString().trim();
    final model = (moto?['model'] ?? '').toString().trim();
    final variant = (moto?['variant'] ?? '').toString().trim();
    final plate = formatPlateWithProvince(
      moto?['plate'],
      moto?['plateProvince'],
    );
    final distance = _getCurrentOdometer(moto);

    final motoTitle = [brand, model].where((s) => s.isNotEmpty).join(' ');
    final displayTitle = motoTitle.isNotEmpty
        ? '$motoTitle${variant.isNotEmpty ? ' • $variant' : ''}'
        : 'รายงานการบำรุงรักษา';

    final allTimeTotal = _allTimeTotalCost;
    final monthlyAvg = _overallMonthlyAverage;
    final costPerKm = _calculateCostPerKm(moto);
    final avgKmPerL = _calculateAverageKmPerLiter(_historyList);

    String statusText;
    Color statusColor;
    IconData statusIcon;
    if (forecast.totalReminders == 0) {
      statusText = 'ยังไม่ตั้งเตือน';
      statusColor = const Color(0xFF64748B);
      statusIcon = Icons.notifications_none_rounded;
    } else if (forecast.overdueCount > 0) {
      statusText = 'เลยกำหนด ${forecast.overdueCount}';
      statusColor = const Color(0xFFDC2626);
      statusIcon = Icons.warning_amber_rounded;
    } else if (forecast.urgentCount > 0) {
      statusText = 'ใกล้ถึง ${forecast.urgentCount}';
      statusColor = const Color(0xFFD97706);
      statusIcon = Icons.schedule_rounded;
    } else {
      statusText = 'ปกติครบถ้วน';
      statusColor = const Color(0xFF16A34A);
      statusIcon = Icons.verified_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colors.primary,
                      colors.primary.withValues(alpha: 0.8),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.two_wheeler_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      moto != null
                          ? 'ทะเบียน $plate  •  ไมล์ ${NumberFormat('#,###').format(distance)} กม.'
                          : 'เลือกจักรยานยนต์เพื่อดูรายงานสถิติ',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildSummaryStatItem(
                  label: 'รายการสะสมทั้งหมด',
                  value: '${_historyList.length}',
                  unit: 'ครั้ง',
                  color: colors.primary,
                ),
              ),
              Container(
                width: 1,
                height: 32,
                color: Colors.grey.withValues(alpha: 0.2),
              ),
              Expanded(
                child: _buildSummaryStatItem(
                  label: 'ค่าใช้จ่ายสะสมทั้งหมด',
                  value: NumberFormat('#,##0').format(allTimeTotal),
                  unit: 'บาท',
                  color: const Color(0xFFD97706),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // แถบดัชนีสุขภาพการดูแล 3 ช่อง (เฉลี่ย/เดือน • ต้นทุน/กม. • สถานะการดูแล)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.16)),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _buildKpiMiniCell(
                      title: 'เฉลี่ยต่อเดือน',
                      value: _historyList.isEmpty
                          ? '—'
                          : '฿${NumberFormat('#,##0').format(monthlyAvg)}',
                      valueColor: colors.textPrimary,
                    ),
                  ),
                  VerticalDivider(
                    width: 8,
                    thickness: 1,
                    color: Colors.grey.withValues(alpha: 0.2),
                  ),
                  Expanded(
                    child: _buildKpiMiniCell(
                      title: 'ต้นทุน/ระยะทาง',
                      value: costPerKm != null
                          ? '฿${costPerKm.toStringAsFixed(2)}/กม.'
                          : 'รอสะสมไมล์',
                      valueColor: costPerKm != null
                          ? colors.primary
                          : colors.textSecondary,
                    ),
                  ),
                  VerticalDivider(
                    width: 8,
                    thickness: 1,
                    color: Colors.grey.withValues(alpha: 0.2),
                  ),
                  Expanded(
                    child: _buildKpiMiniCell(
                      title: 'สถานะการดูแล',
                      value: statusText,
                      valueColor: statusColor,
                      leadingIcon: statusIcon,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (avgKmPerL != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: kFuelAccentColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.local_gas_station_rounded,
                    size: 14,
                    color: kFuelAccentColor,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'อัตราสิ้นเปลืองเชื้อเพลิงเฉลี่ย ${avgKmPerL.toStringAsFixed(1)} กม./ลิตร',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: kFuelAccentColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKpiMiniCell({
    required String title,
    required String value,
    required Color valueColor,
    IconData? leadingIcon,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(fontSize: 10.5, color: Colors.grey[600]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leadingIcon != null) ...[
                Icon(leadingIcon, size: 13, color: valueColor),
                const SizedBox(width: 3),
              ],
              Text(
                value,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: valueColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryStatItem({
    required String label,
    required String value,
    required String unit,
    required Color color,
  }) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey[600]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              const SizedBox(width: 3),
              Text(
                unit,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMainTabSwitcher(AppColors colors) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildTabPill(
              title: 'ในเดือนนี้',
              icon: Icons.calendar_today_rounded,
              isSelected: _activeTab == 0,
              colors: colors,
              onTap: () => setState(() => _activeTab = 0),
            ),
          ),
          Expanded(
            child: _buildTabPill(
              title: 'เทียบรายเดือน',
              icon: Icons.bar_chart_rounded,
              isSelected: _activeTab == 1,
              colors: colors,
              onTap: () => setState(() => _activeTab = 1),
            ),
          ),
          Expanded(
            child: _buildTabPill(
              title: 'เทียบรายปี',
              icon: Icons.date_range_rounded,
              isSelected: _activeTab == 2,
              colors: colors,
              onTap: () => setState(() => _activeTab = 2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabPill({
    required String title,
    required IconData icon,
    required bool isSelected,
    required AppColors colors,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? Colors.white : colors.textSecondary,
            ),
            const SizedBox(width: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? Colors.white : colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // แท็บ 0: 📅 ในเดือนนี้ (สรุปปลายเดือน + วงแหวนสัดส่วน + พยากรณ์งบหน้า)
  // ===========================================================================

  Widget _buildWithinMonthView(
    AppColors colors,
    Map<String, dynamic>? moto,
    _ForecastSummary forecast,
  ) {
    final monthItems = _getItemsForMonth(_selectedMonth);
    final thaiYear = _selectedMonth.year + 543;
    final monthName = _thaiMonthsFull[_selectedMonth.month];

    double totalCost = 0.0;
    double fuelCost = 0.0;
    double fuelLiters = 0.0;
    double serviceCost = 0.0;
    double docCost = 0.0;
    int fuelCount = 0;
    int serviceCount = 0;
    int docCount = 0;
    final List<int> monthMileages = [];

    for (final it in monthItems) {
      final cost = _getItemCost(it);
      totalCost += cost;
      if (_isFuelItem(it)) {
        fuelCost += cost;
        fuelCount++;
        fuelLiters += _extractLiters(it) ?? 0.0;
      } else if (_isServiceItem(it)) {
        serviceCost += cost;
        serviceCount++;
      } else if (_isDocItem(it)) {
        docCost += cost;
        docCount++;
      }
      final km = _extractMileage(it);
      if (km != null) monthMileages.add(km);
    }

    final double fuelPercent = totalCost > 0
        ? (fuelCost / totalCost) * 100
        : 0.0;
    final double servicePercent = totalCost > 0
        ? (serviceCost / totalCost) * 100
        : 0.0;
    final double docPercent = totalCost > 0 ? (docCost / totalCost) * 100 : 0.0;
    final double? monthKmPerL = _calculateAverageKmPerLiter(monthItems);

    final itemBreakdown = _calculateMonthlyItemBreakdown(monthItems, colors);
    final donutSlices = _buildDonutSlices(monthItems, colors);

    // เปรียบเทียบยอดเดือนนี้กับค่าเฉลี่ยรายเดือนของรถคันนี้
    final avg = _overallMonthlyAverage;
    String badgeLabel;
    Color badgeColor;
    if (monthItems.isEmpty) {
      badgeLabel = 'ไม่มีรายจ่ายในเดือนนี้';
      badgeColor = const Color(0xFF16A34A);
    } else if (avg <= 0) {
      badgeLabel = '${monthItems.length} รายการ';
      badgeColor = colors.primary;
    } else if (totalCost <= avg * 0.85) {
      badgeLabel =
          'ต่ำกว่าเฉลี่ย ฿${NumberFormat('#,##0').format(avg - totalCost)}';
      badgeColor = const Color(0xFF16A34A);
    } else if (totalCost <= avg * 1.2) {
      badgeLabel = 'ใกล้เคียงค่าเฉลี่ยปกติ';
      badgeColor = const Color(0xFF0284C7);
    } else {
      badgeLabel =
          'สูงกว่าเฉลี่ย +฿${NumberFormat('#,##0').format(totalCost - avg)}';
      badgeColor = const Color(0xFFD97706);
    }

    // ไฮไลต์สั้นท้ายการ์ดสรุปปลายเดือน
    String? mileageHighlight;
    if (monthMileages.length >= 2) {
      monthMileages.sort();
      final span = monthMileages.last - monthMileages.first;
      if (span > 0) {
        mileageHighlight =
            'ระยะไมล์ที่ขี่เพิ่มในเดือนนี้ ${NumberFormat('#,###').format(span)} กม.';
      }
    } else if (monthMileages.length == 1) {
      mileageHighlight =
          'ไมล์ที่บันทึกล่าสุด ${NumberFormat('#,###').format(monthMileages.first)} กม.';
    }

    final digestText = _composeMonthlyDigestText(
      moto: moto,
      month: _selectedMonth,
      totalCost: totalCost,
      fuelCost: fuelCost,
      fuelCount: fuelCount,
      serviceCost: serviceCost,
      serviceCount: serviceCount,
      docCost: docCost,
      docCount: docCount,
      itemBreakdown: itemBreakdown,
      forecast: forecast,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. แถบเลื่อนเลือกเดือน
        _buildMonthNavigatorBar(colors),
        const SizedBox(height: 14),

        // 2. การ์ดสรุปปลายเดือนอัจฉริยะ (Monthly Digest Card)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'สรุปยอดเดือน$monthName $thaiYear',
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '฿${NumberFormat('#,##0').format(totalCost)}',
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '(${monthItems.length} รายการ)',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _showMonthlyDigestSheet(
                      colors: colors,
                      digestText: digestText,
                      monthTitle: '$monthName $thaiYear',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.ios_share_rounded,
                            size: 15,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'สรุปปลายเดือน',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // ป้ายเปรียบเทียบกับค่าเฉลี่ยรายเดือนของรถคันนี้
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.analytics_outlined,
                      size: 13,
                      color: badgeColor,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: badgeColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (totalCost > 0) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        if (fuelPercent > 0)
                          Expanded(
                            flex: fuelPercent.round().clamp(1, 100),
                            child: Container(color: kFuelAccentColor),
                          ),
                        if (servicePercent > 0)
                          Expanded(
                            flex: servicePercent.round().clamp(1, 100),
                            child: Container(color: colors.serviceBadge),
                          ),
                        if (docPercent > 0)
                          Expanded(
                            flex: docPercent.round().clamp(1, 100),
                            child: Container(color: colors.docBadge),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],

              Row(
                children: [
                  Expanded(
                    child: _buildMiniCategoryTile(
                      label: 'น้ำมัน ($fuelCount)',
                      amount: fuelCost,
                      badgeColor: kFuelAccentColor,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildMiniCategoryTile(
                      label: 'บริการ ($serviceCount)',
                      amount: serviceCost,
                      badgeColor: colors.serviceBadge,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildMiniCategoryTile(
                      label: 'เอกสาร ($docCount)',
                      amount: docCost,
                      badgeColor: colors.docBadge,
                      colors: colors,
                    ),
                  ),
                ],
              ),

              if (mileageHighlight != null ||
                  itemBreakdown.isNotEmpty ||
                  fuelLiters > 0) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.grey.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (itemBreakdown.isNotEmpty)
                        Row(
                          children: [
                            Icon(
                              Icons.workspace_premium_rounded,
                              size: 15,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'จ่ายสูงสุดของเดือน: ${itemBreakdown.first['name']} (฿${NumberFormat('#,##0').format(itemBreakdown.first['cost'])})',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      if (fuelLiters > 0) ...[
                        if (itemBreakdown.isNotEmpty) const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(
                              Icons.local_gas_station_rounded,
                              size: 15,
                              color: kFuelAccentColor,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'เติมน้ำมันรวม ${fuelLiters.toStringAsFixed(2)} ลิตร${monthKmPerL != null ? ' • เฉลี่ย ${monthKmPerL.toStringAsFixed(1)} กม./ลิตร' : ''}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: kFuelAccentColor,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (mileageHighlight != null) ...[
                        if (itemBreakdown.isNotEmpty || fuelLiters > 0)
                          const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.route_rounded,
                              size: 15,
                              color: colors.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                mileageHighlight,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.textSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. แผนภูมิวงแหวนสัดส่วนค่าใช้จ่าย (แสดงเฉพาะเมื่อมีตั้งแต่ 2 หมวดขึ้นไปเพื่อการเปรียบเทียบที่มีความหมาย)
        if (donutSlices.length >= 2) ...[
          _buildDonutBreakdownCard(colors, donutSlices, totalCost),
          const SizedBox(height: 16),
        ],

        // 4. อันดับค่าใช้จ่ายรายชิ้นส่วน (Top Item Breakdown)
        _buildTopItemsCard(colors, itemBreakdown, monthName),
        const SizedBox(height: 16),

        // 5. การ์ดพยากรณ์งบที่ต้องเตรียมเร็วๆ นี้ (แทนลิสต์ประวัติที่ซ้ำซ้อน)
        _buildUpcomingForecastCard(colors, forecast),
      ],
    );
  }

  Widget _buildMiniCategoryTile({
    required String label,
    required double amount,
    required Color badgeColor,
    required AppColors colors,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: badgeColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '฿${NumberFormat('#,##0').format(amount)}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDonutBreakdownCard(
    AppColors colors,
    List<_DonutSlice> slices,
    double totalCost,
  ) {
    final topSlice = slices.first;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'สัดส่วนค่าดูแลแยกตามหมวดระบบรถ',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.donut_large_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // วงแหวน Donut Chart
              SizedBox(
                width: 126,
                height: 126,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(126, 126),
                      painter: _DonutChartPainter(slices: slices),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'อันดับ 1',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: colors.textSecondary,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${topSlice.percent.toStringAsFixed(0)}%',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: topSlice.color,
                              ),
                            ),
                          ),
                          Text(
                            topSlice.label,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // คำอธิบายสีแต่ละหมวด (Legend)
              Expanded(
                child: Column(
                  children: slices.map((s) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: s.color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '${s.label} (${s.count})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '฿${NumberFormat('#,##0').format(s.cost)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopItemsCard(
    AppColors colors,
    List<Map<String, dynamic>> itemBreakdown,
    String monthName,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'อันดับค่าใช้จ่ายรายรายการ',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.format_list_numbered_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (itemBreakdown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.receipt_long_outlined,
                        size: 22,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'ไม่มีรายการบันทึกในเดือน$monthName',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'สามารถกดลูกศรด้านบนเพื่อเลือกดูสถิติของเดือนอื่นได้',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...itemBreakdown.asMap().entries.map((entry) {
              final rank = entry.key + 1;
              final item = entry.value;
              final name = item['name'] as String;
              final cost = item['cost'] as double;
              final count = item['count'] as int;
              final percent = item['percent'] as double;
              final barColor = item['color'] as Color;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: barColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '$rank',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: barColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          cost > 0
                              ? '฿${NumberFormat('#,##0').format(cost)} (${percent.toStringAsFixed(0)}%)'
                              : 'ฟรี',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Stack(
                      children: [
                        Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: (percent / 100).clamp(0.03, 1.0),
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ดำเนินการ $count ครั้ง',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  /// การ์ดพยากรณ์งบที่ต้องเตรียมเร็วๆ นี้ (30 วัน หรือ 1,000 กม. ข้างหน้า)
  Widget _buildUpcomingForecastCard(
    AppColors colors,
    _ForecastSummary forecast,
  ) {
    final items = forecast.upcomingItems;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: forecast.overdueCount > 0
              ? const Color(0xFFDC2626).withValues(alpha: 0.25)
              : colors.primary.withValues(alpha: 0.18),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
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
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  color: colors.primary,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'พยากรณ์งบที่ต้องเตรียมเร็วๆ นี้',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'รายการครบกำหนดใน 30 วัน หรือ 1,000 กม. ข้างหน้า',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (forecast.totalReminders == 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'ยังไม่มีรายการตั้งเตือนของรถคันนี้ เมื่อเพิ่มรายการแจ้งเตือนระบบจะช่วยคำนวณงบล่วงหน้าให้อัตโนมัติ',
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            )
          else if (items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF16A34A),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ยังไม่มีรายการครบกำหนดใน 30 วัน หรือ 1,000 กม. ข้างหน้า (งบสำรอง ฿0)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            // แถบยอดรวมงบประมาณที่ควรสำรองไว้
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'งบสำรองโดยประมาณ (${items.length} รายการ)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                  ),
                  Text(
                    '~฿${NumberFormat('#,##0').format(forecast.totalEstimatedBudget)}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            ...items.take(6).map((up) {
              final badgeColor = up.isOverdue
                  ? const Color(0xFFDC2626)
                  : const Color(0xFFD97706);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(
                      up.isService
                          ? Icons.build_circle_outlined
                          : Icons.description_outlined,
                      size: 18,
                      color: up.isService
                          ? colors.serviceBadge
                          : colors.docBadge,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            up.title,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            up.dueLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: badgeColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      up.estimatedCost > 0
                          ? '${up.isExactUserPrice ? '' : '~'}฿${NumberFormat('#,##0').format(up.estimatedCost)}'
                          : 'เช็คตามระยะ',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: up.estimatedCost > 0
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          const SizedBox(height: 6),
          Text(
            '* ดูประวัติใบเสร็จย้อนหลังทุกรายการได้ที่เมนู ประวัติการใช้งาน',
            style: TextStyle(fontSize: 10.5, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthNavigatorBar(AppColors colors) {
    final thaiYear = _selectedMonth.year + 543;
    final monthName = _thaiMonthsFull[_selectedMonth.month];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () {
              setState(() {
                _selectedMonth = DateTime(
                  _selectedMonth.year,
                  _selectedMonth.month - 1,
                  1,
                );
              });
            },
          ),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _showMonthYearPickerDialog,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.calendar_month_rounded,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$monthName $thaiYear',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_drop_down, size: 18, color: colors.primary),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () {
              setState(() {
                _selectedMonth = DateTime(
                  _selectedMonth.year,
                  _selectedMonth.month + 1,
                  1,
                );
              });
            },
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // แท็บ 1: 📊 เทียบรายเดือน (12-Month Stacked Bar + Average Line + Smart Delta)
  // ===========================================================================

  Widget _buildMonthComparisonView(AppColors colors) {
    final thaiYear = _selectedYearForMonthly + 543;
    final yearItems = _getItemsForYear(_selectedYearForMonthly);

    final List<Map<String, dynamic>> monthlyStats = List.generate(12, (index) {
      return {
        'month': index + 1,
        'cost': 0.0,
        'fuelCost': 0.0,
        'serviceCost': 0.0,
        'docCost': 0.0,
        'count': 0,
      };
    });

    double yearTotal = 0.0;
    for (final it in yearItems) {
      final d = _extractTimestamp(it);
      if (d == null) continue;
      final mIdx = d.month - 1;
      final cost = _getItemCost(it);
      yearTotal += cost;
      monthlyStats[mIdx]['cost'] = (monthlyStats[mIdx]['cost'] as double) + cost;
      monthlyStats[mIdx]['count'] = (monthlyStats[mIdx]['count'] as int) + 1;
      if (_isFuelItem(it)) {
        monthlyStats[mIdx]['fuelCost'] =
            (monthlyStats[mIdx]['fuelCost'] as double) + cost;
      } else if (_isServiceItem(it)) {
        monthlyStats[mIdx]['serviceCost'] =
            (monthlyStats[mIdx]['serviceCost'] as double) + cost;
      } else if (_isDocItem(it)) {
        monthlyStats[mIdx]['docCost'] =
            (monthlyStats[mIdx]['docCost'] as double) + cost;
      }
    }

    // หาเดือนที่มียอดสูงสุดของปี + ค่าเฉลี่ยรายเดือนตามจำนวนเดือนที่ผ่านไปจริงของปีนั้น
    double maxMonthCost = 0.0;
    int peakMonth = 1;
    for (final m in monthlyStats) {
      final c = m['cost'] as double;
      if (c > maxMonthCost) {
        maxMonthCost = c;
        peakMonth = m['month'] as int;
      }
    }

    final now = DateTime.now();
    final int elapsedMonths = _selectedYearForMonthly == now.year
        ? now.month.clamp(1, 12)
        : 12;
    final double yearlyMonthlyAvg = yearTotal > 0
        ? yearTotal / elapsedMonths
        : 0.0;
    final double chartTopMax = math.max(maxMonthCost, yearlyMonthlyAvg);
    final double safeMax = chartTopMax > 0 ? chartTopMax * 1.12 : 1.0;

    // รายการหลักของเดือนที่จ่ายสูงสุด
    String peakTopItem = '-';
    if (maxMonthCost > 0) {
      final peakItems = _getItemsForMonth(
        DateTime(_selectedYearForMonthly, peakMonth, 1),
      );
      final breakdown = _calculateMonthlyItemBreakdown(peakItems, colors);
      if (breakdown.isNotEmpty) {
        peakTopItem = breakdown.first['name'] as String;
      }
    }

    // เดือนที่กำลังเลือกเทียบ vs เดือนก่อนหน้า (แสดงผลต่างเป็นจำนวนเงินจริง ไม่หลอกตาด้วย +100%)
    final DateTime currentMonth = DateTime(
      _selectedYearForMonthly,
      _selectedMonth.month,
      1,
    );
    final DateTime prevMonth = currentMonth.month == 1
        ? DateTime(currentMonth.year - 1, 12, 1)
        : DateTime(currentMonth.year, currentMonth.month - 1, 1);

    final itemsCurr = _getItemsForMonth(currentMonth);
    final itemsPrev = _getItemsForMonth(prevMonth);
    final costCurr = itemsCurr.fold<double>(
      0.0,
      (acc, it) => acc + _getItemCost(it),
    );
    final costPrev = itemsPrev.fold<double>(
      0.0,
      (acc, it) => acc + _getItemCost(it),
    );
    final diffPrev = costCurr - costPrev;
    final diffAvg = costCurr - yearlyMonthlyAvg;

    String deltaBadgeText;
    Color deltaBadgeColor;
    if (diffPrev == 0) {
      deltaBadgeText = 'เท่ากับเดือนก่อน';
      deltaBadgeColor = const Color(0xFF64748B);
    } else if (diffPrev > 0) {
      deltaBadgeText = '+฿${NumberFormat('#,##0').format(diffPrev)} จากเดือนก่อน';
      deltaBadgeColor = const Color(0xFFD97706);
    } else {
      deltaBadgeText =
          '-฿${NumberFormat('#,##0').format(diffPrev.abs())} จากเดือนก่อน';
      deltaBadgeColor = const Color(0xFF16A34A);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. แถบเลือกปี พ.ศ.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'ปีที่แสดงแนวโน้ม 12 เดือน',
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showYearPickerDialog(isForMonthlyView: true),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'พ.ศ. $thaiYear',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_drop_down,
                        size: 18,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. แผนภูมิแท่งซ้อน 12 เดือน (บริการ + เอกสาร) พร้อมเส้นประค่าเฉลี่ยรายเดือน
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'กราฟรายจ่าย 12 เดือน ($thaiYear)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    'แตะแท่งเพื่อเทียบ',
                    style: TextStyle(fontSize: 11, color: colors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // คำอธิบายสีของกราฟแท่งซ้อน + เส้นค่าเฉลี่ย
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _buildSmallLegendDot(
                    color: kFuelAccentColor,
                    label: 'น้ำมัน',
                    textColor: colors.textSecondary,
                  ),
                  _buildSmallLegendDot(
                    color: colors.serviceBadge,
                    label: 'บริการ',
                    textColor: colors.textSecondary,
                  ),
                  _buildSmallLegendDot(
                    color: colors.docBadge,
                    label: 'เอกสาร',
                    textColor: colors.textSecondary,
                  ),
                  if (yearlyMonthlyAvg > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 14,
                          height: 2,
                          color: const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'เฉลี่ย ฿${NumberFormat('#,##0').format(yearlyMonthlyAvg)}/ด.',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // พื้นที่กราฟพร้อมแกน Y และเส้นประค่าเฉลี่ย
              SizedBox(
                height: 170,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // แกน Y ด้านซ้าย
                    SizedBox(
                      width: 34,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 22),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              maxMonthCost > 0
                                  ? _formatCompactBaht(safeMax)
                                  : '0',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: colors.textSecondary,
                              ),
                            ),
                            Text(
                              maxMonthCost > 0
                                  ? _formatCompactBaht(safeMax / 2)
                                  : '',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: colors.textSecondary,
                              ),
                            ),
                            Text(
                              '0',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),

                    // แท่งกราฟ 12 เดือน + เส้นประค่าเฉลี่ย
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          const double labelHeight = 22.0;
                          final double plotHeight = math.max(
                            40.0,
                            constraints.maxHeight - labelHeight,
                          );
                          final double avgRatio = yearlyMonthlyAvg > 0
                              ? (yearlyMonthlyAvg / safeMax).clamp(0.0, 1.0)
                              : 0.0;
                          final double avgBottomOffset =
                              labelHeight + (plotHeight * avgRatio);

                          return Stack(
                            children: [
                              // เส้นตารางแนวนอนบางๆ
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 1,
                                  color: Colors.grey.withValues(alpha: 0.12),
                                ),
                              ),
                              Positioned(
                                top: plotHeight / 2,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 1,
                                  color: Colors.grey.withValues(alpha: 0.12),
                                ),
                              ),
                              Positioned(
                                bottom: labelHeight,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 1,
                                  color: Colors.grey.withValues(alpha: 0.2),
                                ),
                              ),

                              // เส้นประค่าเฉลี่ยรายเดือน
                              if (yearlyMonthlyAvg > 0)
                                Positioned(
                                  bottom: avgBottomOffset,
                                  left: 0,
                                  right: 0,
                                  child: CustomPaint(
                                    size: const Size(double.infinity, 1.5),
                                    painter: _DashedHorizontalLinePainter(
                                      color: const Color(
                                        0xFFD97706,
                                      ).withValues(alpha: 0.85),
                                    ),
                                  ),
                                ),

                              // แท่งซ้อน 12 เดือน
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: List.generate(12, (index) {
                                  final monthNum = index + 1;
                                  final isSelected =
                                      _selectedMonth.month == monthNum;
                                  final mData = monthlyStats[index];
                                  final cost = mData['cost'] as double;
                                  final fuelCost = mData['fuelCost'] as double;
                                  final srvCost =
                                      mData['serviceCost'] as double;
                                  final docCost = mData['docCost'] as double;
                                  final totalBarHeight = cost > 0
                                      ? math.max(
                                          6.0,
                                          (cost / safeMax).clamp(0.0, 1.0) *
                                              plotHeight,
                                        )
                                      : 4.0;
                                  final double fuelFlex = cost > 0
                                      ? fuelCost / cost
                                      : 0.0;
                                  final double srvFlex = cost > 0
                                      ? srvCost / cost
                                      : 0.0;
                                  final double docFlex = cost > 0
                                      ? docCost / cost
                                      : 0.0;

                                  return Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () {
                                        setState(() {
                                          _selectedMonth = DateTime(
                                            _selectedYearForMonthly,
                                            monthNum,
                                            1,
                                          );
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.only(top: 2),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? colors.primary.withValues(
                                                  alpha: 0.07,
                                                )
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: SizedBox(
                                                width: isSelected ? 14 : 11,
                                                height: totalBarHeight,
                                                child: cost <= 0
                                                    ? Container(
                                                        color: Colors
                                                            .grey
                                                            .shade200,
                                                      )
                                                    : Column(
                                                        children: [
                                                          if (docFlex > 0)
                                                            Expanded(
                                                              flex:
                                                                  (docFlex *
                                                                          1000)
                                                                      .round()
                                                                      .clamp(
                                                                        1,
                                                                        1000,
                                                                      ),
                                                              child: Container(
                                                                color: isSelected
                                                                    ? colors
                                                                          .docBadge
                                                                    : colors
                                                                          .docBadge
                                                                          .withValues(
                                                                            alpha:
                                                                                0.7,
                                                                          ),
                                                              ),
                                                            ),
                                                          if (srvFlex > 0)
                                                            Expanded(
                                                              flex:
                                                                  (srvFlex *
                                                                          1000)
                                                                      .round()
                                                                      .clamp(
                                                                        1,
                                                                        1000,
                                                                      ),
                                                              child: Container(
                                                                color: isSelected
                                                                    ? colors
                                                                          .serviceBadge
                                                                    : colors
                                                                          .serviceBadge
                                                                          .withValues(
                                                                            alpha:
                                                                                0.7,
                                                                          ),
                                                              ),
                                                            ),
                                                          if (fuelFlex > 0)
                                                            Expanded(
                                                              flex:
                                                                  (fuelFlex *
                                                                          1000)
                                                                      .round()
                                                                      .clamp(
                                                                        1,
                                                                        1000,
                                                                      ),
                                                              child: Container(
                                                                color: isSelected
                                                                    ? kFuelAccentColor
                                                                    : kFuelAccentColor
                                                                          .withValues(
                                                                            alpha:
                                                                                0.72,
                                                                          ),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                              ),
                                            ),
                                            SizedBox(
                                              height: labelHeight,
                                              child: Center(
                                                child: Text(
                                                  _thaiMonthsShort[monthNum],
                                                  style: TextStyle(
                                                    fontSize: 9,
                                                    fontWeight:
                                                        isSelected || cost > 0
                                                        ? FontWeight.bold
                                                        : FontWeight.normal,
                                                    color: isSelected
                                                        ? colors.primary
                                                        : (cost > 0
                                                              ? colors
                                                                    .textPrimary
                                                              : colors
                                                                    .textSecondary),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. การ์ดวิเคราะห์ผลต่างรายเดือน & เดือนที่จ่ายสูงสุดของปี
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'วิเคราะห์เดือนที่เลือกเทียบเกณฑ์',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: deltaBadgeColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        deltaBadgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: deltaBadgeColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_thaiMonthsFull[currentMonth.month]} ${currentMonth.year + 543}',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '฿${NumberFormat('#,##0').format(costCurr)}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          yearlyMonthlyAvg > 0
                              ? (diffAvg <= 0
                                    ? 'ต่ำกว่าเฉลี่ยปี ฿${NumberFormat('#,##0').format(diffAvg.abs())}'
                                    : 'สูงกว่าเฉลี่ยปี +฿${NumberFormat('#,##0').format(diffAvg)}')
                              : 'ยังไม่มีค่าเฉลี่ยปีนี้',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, height: 38, color: Colors.grey.shade200),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'เดือนก่อน (${_thaiMonthsShort[prevMonth.month]} ${prevMonth.year + 543})',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '฿${NumberFormat('#,##0').format(costPrev)}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '${itemsPrev.length} รายการ',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (maxMonthCost > 0) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.grey.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.trending_up_rounded,
                        size: 16,
                        color: Color(0xFFD97706),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'เดือนจ่ายสูงสุดของปี: ${_thaiMonthsFull[peakMonth]} (฿${NumberFormat('#,##0').format(maxMonthCost)}) • หลักจาก $peakTopItem',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. สรุปรายเดือนที่มีการดูแลจริง (แตะเพื่อเปิดดูรายละเอียดในแท็บ 0 ได้ทันที)
        if (yearTotal > 0) ...[
          Text(
            'เดือนที่มีรายการดูแลในปี $thaiYear',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          ...monthlyStats.where((m) => (m['count'] as int) > 0).map((m) {
            final mNum = m['month'] as int;
            final cost = m['cost'] as double;
            final fuelCost = m['fuelCost'] as double;
            final servCost = m['serviceCost'] as double;
            final docCost = m['docCost'] as double;
            final count = m['count'] as int;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  setState(() {
                    _selectedMonth = DateTime(_selectedYearForMonthly, mNum, 1);
                    _activeTab = 0;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _thaiMonthsFull[mNum],
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            Text(
                              'น้ำมัน ฿${NumberFormat('#,##0').format(fuelCost)} • บริการ ฿${NumberFormat('#,##0').format(servCost)} • เอกสาร ฿${NumberFormat('#,##0').format(docCost)} ($count รายการ)',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textSecondary,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '฿${NumberFormat('#,##0').format(cost)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSmallLegendDot({
    required Color color,
    required String label,
    required Color textColor,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: textColor)),
      ],
    );
  }

  // ===========================================================================
  // แท็บ 2: 🗓️ เทียบรายปี (4-KPI Grid + Category Side-by-Side Comparison Bars)
  // ===========================================================================

  Widget _buildYearComparisonView(
    AppColors colors,
    Map<String, dynamic>? moto,
  ) {
    final thaiA = _yearA + 543;
    final thaiB = _yearB + 543;

    final itemsA = _getItemsForYear(_yearA);
    final itemsB = _getItemsForYear(_yearB);

    final costA = itemsA.fold<double>(0.0, (acc, it) => acc + _getItemCost(it));
    final costB = itemsB.fold<double>(0.0, (acc, it) => acc + _getItemCost(it));
    final diff = costA - costB;

    final now = DateTime.now();
    final int monthsA = _yearA == now.year ? now.month.clamp(1, 12) : 12;
    final int monthsB = _yearB == now.year ? now.month.clamp(1, 12) : 12;
    final double avgA = costA / monthsA;
    final double avgB = costB / monthsB;

    final int? kmSpanA = _calculateYearMileageSpan(_yearA, moto);
    final int? kmSpanB = _calculateYearMileageSpan(_yearB, moto);

    // คำนวณยอดเปรียบเทียบหมวดต่อหมวดระหว่าง ปี A กับ ปี B
    final categoryRows = _buildYearOverYearCategoryRows(itemsA, itemsB, colors);
    const Color yearBColor = Color(0xFF64748B);

    String diffBadgeText;
    Color diffBadgeColor;
    if (diff == 0) {
      diffBadgeText = 'ยอดรวมเท่ากัน';
      diffBadgeColor = const Color(0xFF64748B);
    } else if (diff > 0) {
      diffBadgeText = '+฿${NumberFormat('#,##0').format(diff)} จากปี $thaiB';
      diffBadgeColor = const Color(0xFFD97706);
    } else {
      diffBadgeText =
          '-฿${NumberFormat('#,##0').format(diff.abs())} จากปี $thaiB';
      diffBadgeColor = const Color(0xFF16A34A);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. แถบเลือกคู่ปีเปรียบเทียบ
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _showYearPickerDialog(
                    isForMonthlyView: false,
                    isYearA: true,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ปีหลัก (A)',
                          style: TextStyle(
                            fontSize: 10,
                            color: colors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'พ.ศ. $thaiA',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            Icon(
                              Icons.arrow_drop_down,
                              size: 18,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'VS',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _showYearPickerDialog(
                    isForMonthlyView: false,
                    isYearA: false,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ปีเปรียบเทียบ (B)',
                          style: TextStyle(
                            fontSize: 10,
                            color: colors.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'พ.ศ. $thaiB',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            Icon(
                              Icons.arrow_drop_down,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. ตารางการ์ดเทียบ 4 ตัวชี้วัดหลัก (ปี A เทียบ ปี B)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'ภาพรวมปี $thaiA เทียบปี $thaiB',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: diffBadgeColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        diffBadgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: diffBadgeColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _buildYoYKpiBox(
                      title: 'ยอดรวมทั้งปี',
                      icon: Icons.payments_outlined,
                      yearALabel: '$thaiA',
                      valA: '฿${NumberFormat('#,##0').format(costA)}',
                      yearBLabel: '$thaiB',
                      valB: '฿${NumberFormat('#,##0').format(costB)}',
                      colorA: colors.primary,
                      colorB: yearBColor,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildYoYKpiBox(
                      title: 'เฉลี่ยต่อเดือน',
                      icon: Icons.calendar_view_month_rounded,
                      yearALabel: '$thaiA',
                      valA: '฿${NumberFormat('#,##0').format(avgA)}',
                      yearBLabel: '$thaiB',
                      valB: '฿${NumberFormat('#,##0').format(avgB)}',
                      colorA: colors.primary,
                      colorB: yearBColor,
                      colors: colors,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildYoYKpiBox(
                      title: 'จำนวนครั้งที่ดูแล',
                      icon: Icons.handyman_outlined,
                      yearALabel: '$thaiA',
                      valA: '${itemsA.length} ครั้ง',
                      yearBLabel: '$thaiB',
                      valB: '${itemsB.length} ครั้ง',
                      colorA: colors.primary,
                      colorB: yearBColor,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildYoYKpiBox(
                      title: 'ระยะทางที่บันทึก',
                      icon: Icons.route_outlined,
                      yearALabel: '$thaiA',
                      valA: kmSpanA != null
                          ? '${NumberFormat('#,###').format(kmSpanA)} กม.'
                          : 'รอสะสมไมล์',
                      yearBLabel: '$thaiB',
                      valB: kmSpanB != null
                          ? '${NumberFormat('#,###').format(kmSpanB)} กม.'
                          : 'รอสะสมไมล์',
                      colorA: colors.primary,
                      colorB: yearBColor,
                      colors: colors,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. แผนภูมิแท่งคู่เทียบแยกตามหมวดระบบรถ (Category Side-by-Side Comparison Bars)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'เทียบค่าใช้จ่ายแยกตามหมวดระบบรถ',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 14,
                children: [
                  _buildSmallLegendDot(
                    color: colors.primary,
                    label: 'ปี พ.ศ. $thaiA',
                    textColor: colors.textPrimary,
                  ),
                  _buildSmallLegendDot(
                    color: yearBColor,
                    label: 'ปี พ.ศ. $thaiB',
                    textColor: colors.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (categoryRows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      'ยังไม่มีรายการค่าใช้จ่ายในปี $thaiA และ $thaiB',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                )
              else
                ...categoryRows.map((row) {
                  final double maxRowVal = math.max(
                    1.0,
                    categoryRows.first.maxVal,
                  );
                  final double factorA = row.costA > 0
                      ? (row.costA / maxRowVal).clamp(0.03, 1.0)
                      : 0.0;
                  final double factorB = row.costB > 0
                      ? (row.costB / maxRowVal).clamp(0.03, 1.0)
                      : 0.0;
                  final double catDiff = row.costA - row.costB;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(row.icon, size: 16, color: row.accentColor),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                row.label,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              catDiff == 0
                                  ? 'เท่ากัน'
                                  : '${catDiff > 0 ? '+' : '-'}฿${NumberFormat('#,##0').format(catDiff.abs())}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: catDiff > 0
                                    ? const Color(0xFFD97706)
                                    : catDiff < 0
                                    ? const Color(0xFF16A34A)
                                    : colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),

                        // แถบปี A
                        _buildSideBySideBarRow(
                          yearTag: '$thaiA',
                          barFactor: factorA,
                          barColor: colors.primary,
                          amountText:
                              '฿${NumberFormat('#,##0').format(row.costA)}',
                          textColor: colors.textPrimary,
                          isBold: true,
                        ),
                        const SizedBox(height: 5),

                        // แถบปี B
                        _buildSideBySideBarRow(
                          yearTag: '$thaiB',
                          barFactor: factorB,
                          barColor: yearBColor,
                          amountText:
                              '฿${NumberFormat('#,##0').format(row.costB)}',
                          textColor: colors.textSecondary,
                          isBold: false,
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  List<_YoYCategoryRow> _buildYearOverYearCategoryRows(
    List<Map<String, dynamic>> itemsA,
    List<Map<String, dynamic>> itemsB,
    AppColors colors,
  ) {
    final Map<String, _YoYCategoryRow> map = {};

    void accumulate(List<Map<String, dynamic>> list, bool isYearA) {
      for (final item in list) {
        final cost = _getItemCost(item);
        if (_isFuelItem(item)) {
          const key = 'FUEL_ALL';
          final row = map.putIfAbsent(
            key,
            () => _YoYCategoryRow(
              label: 'น้ำมันเชื้อเพลิง',
              icon: Icons.local_gas_station_rounded,
              accentColor: kFuelAccentColor,
            ),
          );
          if (isYearA) {
            row.costA += cost;
          } else {
            row.costB += cost;
          }
        } else if (_isServiceItem(item)) {
          final cat = _inferPartCategory(item);
          final key = 'CAT_${cat.name}';
          final row = map.putIfAbsent(
            key,
            () => _YoYCategoryRow(
              label: cat.labelTh,
              icon: cat.icon,
              accentColor: _colorForCategory(cat, colors),
            ),
          );
          if (isYearA) {
            row.costA += cost;
          } else {
            row.costB += cost;
          }
        } else if (_isDocItem(item)) {
          const key = 'DOC_ALL';
          final row = map.putIfAbsent(
            key,
            () => _YoYCategoryRow(
              label: 'งานเอกสาร/ทะเบียน',
              icon: Icons.description_rounded,
              accentColor: colors.docBadge,
            ),
          );
          if (isYearA) {
            row.costA += cost;
          } else {
            row.costB += cost;
          }
        }
      }
    }

    accumulate(itemsA, true);
    accumulate(itemsB, false);

    final out = map.values
        .where((r) => r.costA > 0 || r.costB > 0)
        .toList()
      ..sort((a, b) => b.maxVal.compareTo(a.maxVal));
    return out;
  }

  Widget _buildYoYKpiBox({
    required String title,
    required IconData icon,
    required String yearALabel,
    required String valA,
    required String yearBLabel,
    required String valB,
    required Color colorA,
    required Color colorB,
    required AppColors colors,
  }) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: colors.textSecondary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 11, color: colors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                yearALabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: colorA,
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    valA,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                yearBLabel,
                style: TextStyle(fontSize: 10.5, color: colorB),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    valB,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colorB,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSideBySideBarRow({
    required String yearTag,
    required double barFactor,
    required Color barColor,
    required String amountText,
    required Color textColor,
    required bool isBold,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            yearTag,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
              color: isBold ? barColor : textColor,
            ),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              if (barFactor > 0)
                FractionallySizedBox(
                  widthFactor: barFactor,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 66,
          child: Text(
            amountText,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: textColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Data Models & CustomPainters สำหรับแผนภูมิวงแหวนและเส้นค่าเฉลี่ย
// =============================================================================

class _DonutSliceBuilder {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  double cost = 0.0;
  int count = 0;

  _DonutSliceBuilder({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
  });
}

class _DonutSlice {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  final double cost;
  final int count;
  final double percent;

  const _DonutSlice({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.cost,
    required this.count,
    required this.percent,
  });
}

class _ForecastItem {
  final String title;
  final bool isService;
  final String dueLabel;
  final bool isOverdue;
  final double estimatedCost;
  final bool isExactUserPrice;
  final int sortScore;

  const _ForecastItem({
    required this.title,
    required this.isService,
    required this.dueLabel,
    required this.isOverdue,
    required this.estimatedCost,
    required this.isExactUserPrice,
    required this.sortScore,
  });
}

class _ForecastSummary {
  final int totalReminders;
  final int overdueCount;
  final int urgentCount;
  final List<_ForecastItem> upcomingItems;
  final double totalEstimatedBudget;

  const _ForecastSummary({
    required this.totalReminders,
    required this.overdueCount,
    required this.urgentCount,
    required this.upcomingItems,
    required this.totalEstimatedBudget,
  });
}

class _YoYCategoryRow {
  final String label;
  final IconData icon;
  final Color accentColor;
  double costA = 0.0;
  double costB = 0.0;

  _YoYCategoryRow({
    required this.label,
    required this.icon,
    required this.accentColor,
  });

  double get maxVal => math.max(costA, costB);
}

class _DonutChartPainter extends CustomPainter {
  final List<_DonutSlice> slices;

  const _DonutChartPainter({required this.slices});

  @override
  void paint(Canvas canvas, Size size) {
    const double strokeWidth = 17.0;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    final Paint trackPaint = Paint()
      ..color = const Color(0xFFF1F5F9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (slices.isEmpty) return;

    final double gapRadians = slices.length > 1 ? 0.035 : 0.0;
    double startAngle = -math.pi / 2;

    for (final s in slices) {
      final double sweep = (s.percent / 100.0) * (2 * math.pi);
      final double effectiveSweep = math.max(0.01, sweep - gapRadians);
      final Paint arcPaint = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        rect,
        startAngle + (gapRadians / 2),
        effectiveSweep,
        false,
        arcPaint,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    return oldDelegate.slices != slices;
  }
}

class _DashedHorizontalLinePainter extends CustomPainter {
  final Color color;

  const _DashedHorizontalLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    const double dashWidth = 5.0;
    const double dashSpace = 4.0;
    double x = 0.0;
    final double y = size.height / 2;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashWidth, size.width), y),
        paint,
      );
      x += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedHorizontalLinePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
