import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../reminder_helper.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'empty_state_card.dart';
import 'fuel_bottom_sheet.dart';
import 'report_export_sheet.dart';
import 'uiverse_loader.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  List<Map<String, dynamic>> _historyList = [];
  List<Map<String, dynamic>> _activeReminders = [];
  List<_MotoCostComparisonItem> _multiMotoComparison = [];
  bool _isLoading = true;
  String? _lastMotoId;
  int _lastDataVersion = -1;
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

  // สำหรับกราฟการเติบโตของเลขไมล์: 0 = 6 เดือน, 1 = 1 ปี, 2 = ทั้งหมด
  int _mileageRange = 2;
  int? _selectedMileageIdx;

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
    final provider = context.watch<MotoProvider>();
    final motoId = provider.selectedMoto?['id']?.toString();
    final dataVer = provider.dataVersion;

    if (!_initialized || motoId != _lastMotoId) {
      _initialized = true;
      _lastMotoId = motoId;
      _lastDataVersion = dataVer;
      final now = DateTime.now();
      _selectedMonth = DateTime(now.year, now.month, 1);
      _selectedYearForMonthly = now.year;
      _yearA = now.year;
      _yearB = now.year - 1;
      _fetchHistoryData(targetMotoId: motoId);
    } else if (dataVer != _lastDataVersion) {
      _lastDataVersion = dataVer;
      _fetchHistoryData(targetMotoId: motoId, silent: true);
    }
  }

  Future<void> _fetchHistoryData({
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
        _historyList = [];
        _activeReminders = [];
        _selectedMileageIdx = null;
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
      final allMotosSnapFuture = userRef.collection('motos').get();
      final userHistoryFuture = userRef.collection('history').get();
      final motoHistoryFuture = (motoId != null && motoId.isNotEmpty)
          ? userRef.collection('motos').doc(motoId).collection('history').get()
          : null;
      final flatRemindersFuture = (motoId != null && motoId.isNotEmpty)
          ? ReminderHelper.fetchMotoReminders(
              uid: uid,
              motoId: motoId,
              motoData: moto,
            )
          : Future.value(<Map<String, dynamic>>[]);
      final driverLicenseFuture = ReminderHelper.fetchDriverLicenseReminders(
        uid: uid,
      );

      final userDoc = await userDocFuture;
      final allMotosSnap = await allMotosSnapFuture;
      final userHistorySnap = await userHistoryFuture;
      final motoHistorySnap = motoHistoryFuture != null
          ? await motoHistoryFuture
          : null;
      final flatReminders = await flatRemindersFuture;
      final driverReminders = await driverLicenseFuture;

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
      tempReminders.addAll(driverReminders);
      tempReminders.addAll(flatReminders);
      tempReminders = ReminderHelper.deduplicateReminders(tempReminders);

      // 4. สรุปเปรียบเทียบค่าใช้จ่ายของรถแต่ละคันในบัญชีเดียวกัน
      final List<_MotoCostComparisonItem> tempMultiMoto = [];
      if (allMotosSnap.docs.isNotEmpty) {
        final otherHistFutures = allMotosSnap.docs.map((mDoc) async {
          if (mDoc.id == motoId && motoHistorySnap != null) {
            return MapEntry(mDoc, motoHistorySnap.docs);
          }
          final snap = await mDoc.reference.collection('history').get();
          return MapEntry(mDoc, snap.docs);
        });
        final allHistEntries = await Future.wait(otherHistFutures);

        for (final entry in allHistEntries) {
          final mDoc = entry.key;
          final mData = mDoc.data();
          final mId = mDoc.id;
          final brand = (mData['brand'] ?? '').toString().trim();
          final model = (mData['model'] ?? '').toString().trim();
          final plate = formatPlateWithProvince(
            mData['plate'],
            mData['plateProvince'],
          );
          final label = [brand, model].where((s) => s.isNotEmpty).join(' ');

          double serviceSum = 0;
          double fuelSum = 0;
          double docSum = 0;
          int itemCount = 0;

          void accumulateDoc(Map<String, dynamic> h) {
            final c = _getItemCost(h);
            itemCount++;
            if (_isFuelItem(h)) {
              fuelSum += c;
            } else if (_isDocItem(h)) {
              docSum += c;
            } else {
              serviceSum += c;
            }
          }

          for (final hDoc in entry.value) {
            accumulateDoc(hDoc.data());
          }
          for (final uDoc in userHistorySnap.docs) {
            final uData = uDoc.data();
            if ((uData['motoId'] ?? '').toString() == mId) {
              accumulateDoc(uData);
            }
          }

          final curOdo = _getCurrentOdometer(mData);
          final initOdo = _parseKm(mData['initialDistance']) ?? 0;
          final int drivenKm = curOdo > initOdo ? (curOdo - initOdo) : 0;

          tempMultiMoto.add(
            _MotoCostComparisonItem(
              motoId: mId,
              title: label.isNotEmpty ? label : 'รถจักรยานยนต์',
              plateText: plate,
              serviceCost: serviceSum,
              fuelCost: fuelSum,
              docCost: docSum,
              recordCount: itemCount,
              drivenKm: drivenKm,
            ),
          );
        }
        tempMultiMoto.sort((a, b) => b.totalCost.compareTo(a.totalCost));
      }

      if (mounted && seq == _fetchSeq) {
        setState(() {
          _isLineLinked = linked && lineId != null && lineId.isNotEmpty;
          _lineUserId = lineId;
          _historyList = tempHistory;
          _activeReminders = tempReminders;
          _multiMotoComparison = tempMultiMoto;
          _isLoading = false;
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
    final fuelLogs = items.where((it) => _isFuelItem(it)).toList()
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
        .where(
          (it) => _extractMileage(it) != null && _extractLiters(it) != null,
        )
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
      if (full &&
          delta != null &&
          delta >= 10 &&
          liters != null &&
          liters > 0) {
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
    final list =
        map.values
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

      // ประเมินงบประมาณของรายการนี้ (รองรับกรณีผู้ใช้ระบุ 0 บาทเองโดยไม่ถูกค่าพยากรณ์ทับ)
      double estCost = 0.0;
      bool isExactUserPrice = false;
      final bool isExplicitCustomPrice = rem['is_custom_price'] == true;
      final dynamic savedPrice =
          rem['price'] ?? rem['cost'] ?? rem['estimated_price'];
      if (savedPrice is num &&
          (savedPrice > 0 || (isExplicitCustomPrice && savedPrice >= 0))) {
        estCost = savedPrice.toDouble();
        isExactUserPrice = true;
      } else if (savedPrice is String) {
        final parsed = double.tryParse(savedPrice.replaceAll(',', ''));
        if (parsed != null &&
            (parsed > 0 || (isExplicitCustomPrice && parsed >= 0))) {
          estCost = parsed;
          isExactUserPrice = true;
        }
      }

      if (!isExactUserPrice && estCost <= 0) {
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
              (normId != null
                  ? _defaultFallbackEstimateByType[normId]
                  : null) ??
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

  String _formatCompactKm(double value) {
    if (value >= 10000) {
      final k = value / 1000.0;
      return k == k.roundToDouble()
          ? '${k.toInt()}k'
          : '${k.toStringAsFixed(1)}k';
    }
    return NumberFormat('#,##0').format(value.round());
  }

  DateTime? _parseAnyDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  // ===========================================================================
  // กราฟการเติบโตของเลขไมล์สะสม (Cumulative Odometer Growth Chart)
  // ===========================================================================

  int? _parseKm(dynamic raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.replaceAll(',', '').trim());
    return null;
  }

  /// เก็บเฉพาะลำดับจุดที่เลขไมล์ไม่ลดลงที่ยาวที่สุด (Longest Non-Decreasing Subsequence)
  /// ตัดจุดที่พิมพ์ผิด/บันทึกย้อนหลังที่ทำให้เส้นกราฟตกลงออกไป เพราะเลขไมล์จริงไม่มีทางลดลง
  List<_MileagePoint> _longestNonDecreasing(List<_MileagePoint> pts) {
    if (pts.length <= 1) return pts;
    final List<int> tailIdx = [];
    final List<int> prev = List.filled(pts.length, -1);
    for (int i = 0; i < pts.length; i++) {
      final int km = pts[i].km;
      // หาตำแหน่งแรกที่ค่ามากกว่า km (upper bound) เพื่อรองรับค่าเท่ากัน
      int lo = 0, hi = tailIdx.length;
      while (lo < hi) {
        final int mid = (lo + hi) >> 1;
        if (pts[tailIdx[mid]].km <= km) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo > 0) prev[i] = tailIdx[lo - 1];
      if (lo == tailIdx.length) {
        tailIdx.add(i);
      } else {
        tailIdx[lo] = i;
      }
    }
    final List<_MileagePoint> result = [];
    int k = tailIdx.last;
    while (k != -1) {
      result.add(pts[k]);
      k = prev[k];
    }
    return result.reversed.toList();
  }

  List<_MileagePoint> _collectMileagePoints(Map<String, dynamic>? moto) {
    final List<_MileagePoint> rawPoints = [];

    // 2. ประวัติการอัปเดตเลขไมล์โดยตรงจากหน้าหลัก (mileageLogs)
    final logsRaw = moto?['mileageLogs'];
    if (logsRaw is List) {
      for (final entry in logsRaw) {
        if (entry is Map) {
          final kmRaw = entry['km'];
          final int km = kmRaw is num
              ? kmRaw.toInt()
              : (int.tryParse(kmRaw?.toString() ?? '') ?? 0);
          final dt = _parseAnyDate(entry['at']);
          if (km > 0 && dt != null) {
            rawPoints.add(
              _MileagePoint(
                date: dt,
                km: km,
                label: (entry['label'] ?? 'อัปเดตเลขไมล์').toString(),
                priority: 2,
              ),
            );
          }
        }
      }
    }

    // 3. ประวัติการเติมน้ำมัน ซ่อมบำรุง และเอกสารที่มีเลขไมล์กำกับ
    for (final it in _historyList) {
      final km = _extractMileage(it);
      final dt = _extractTimestamp(it);
      if (km != null && km > 0 && dt != null) {
        final String label = _isFuelItem(it)
            ? 'เติมน้ำมัน'
            : (it['type'] ?? it['title'] ?? 'บันทึกดูแลรถ').toString().trim();
        rawPoints.add(
          _MileagePoint(
            date: dt,
            km: km,
            label: label.isEmpty ? 'บันทึกดูแลรถ' : label,
            priority: 3,
          ),
        );
      }
    }

    final int currentOdo = _getCurrentOdometer(moto);

    // เลขไมล์ความจริงไม่มีทางเกินไมล์ปัจจุบัน ตัดค่าที่พิมพ์เกินออกก่อน
    if (currentOdo > 0) {
      rawPoints.removeWhere((p) => p.km > currentOdo);
    }
    rawPoints.sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.km.compareTo(b.km);
    });

    // 1. จุดตั้งต้น: เลขไมล์ตอนเพิ่มรถเข้าระบบ (initialDistance) เป็นฐานของกราฟเสมอ
    final int? initDist = _parseKm(moto?['initialDistance']);
    final DateTime? createdAt = _parseAnyDate(moto?['createdAt']);
    _MileagePoint? baseline;
    if (initDist != null && initDist >= 0) {
      // จุดประวัติที่บันทึกหลังเพิ่มรถแต่ไมล์ต่ำกว่าไมล์ตั้งต้น = ข้อมูลผิดพลาด
      if (createdAt != null) {
        rawPoints.removeWhere(
          (p) => !p.date.isBefore(createdAt) && p.km < initDist,
        );
      }
      final DateTime baseDate =
          createdAt ??
          (rawPoints.isNotEmpty ? rawPoints.first.date : DateTime.now());
      if (createdAt != null) {
        // ประวัติย้อนหลังก่อนวันเพิ่มรถ ต้องมีไมล์ไม่เกินไมล์ตั้งต้น
        rawPoints.removeWhere(
          (p) => p.date.isBefore(createdAt) && p.km > initDist,
        );
      } else {
        // ไม่รู้วันเพิ่มรถ: ใช้ไมล์ตั้งต้นเป็นจุดแรกสุด ตัดค่าที่ต่ำกว่าออก
        rawPoints.removeWhere((p) => p.km < initDist);
      }
      baseline = _MileagePoint(
        date: DateTime(baseDate.year, baseDate.month, baseDate.day),
        km: initDist,
        label: 'เลขไมล์ตั้งต้น (เพิ่มรถเข้าระบบ)',
        priority: 9,
      );
    }

    if (rawPoints.isEmpty && baseline == null && currentOdo <= 0) {
      return const [];
    }

    // รวมจุดที่อยู่วันเดียวกันให้เหลือค่าไมล์สูงสุดของวันนั้น
    final Map<String, _MileagePoint> byDay = {};
    for (final p in rawPoints) {
      final dayKey =
          '${p.date.year}-${p.date.month.toString().padLeft(2, '0')}-${p.date.day.toString().padLeft(2, '0')}';
      final existing = byDay[dayKey];
      if (existing == null ||
          p.km > existing.km ||
          (p.km == existing.km && p.priority > existing.priority)) {
        byDay[dayKey] = _MileagePoint(
          date: DateTime(p.date.year, p.date.month, p.date.day),
          km: p.km,
          label: p.label,
          priority: p.priority,
        );
      }
    }

    final daySorted = byDay.values.toList()
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : a.km.compareTo(b.km);
      });

    // บังคับให้เส้นไมล์เติบโตขึ้นเรื่อยๆ (ไม่มีจุดตกลง) และยึดจุดไมล์ตั้งต้นไว้เสมอ
    final List<_MileagePoint> allSorted;
    if (baseline != null) {
      final b = baseline;
      final before = daySorted.where((p) => p.date.isBefore(b.date)).toList();
      final after = daySorted
          .where((p) => !p.date.isBefore(b.date) && p.km > b.km)
          .toList();
      allSorted = [
        ..._longestNonDecreasing(before),
        b,
        ..._longestNonDecreasing(after),
      ];
    } else {
      allSorted = _longestNonDecreasing(daySorted);
    }

    // จุดสุดท้าย = เลขไมล์ปัจจุบันของรถ (เพิ่มเมื่อสูงกว่าจุดล่าสุดที่มีอยู่)
    if (currentOdo > 0 &&
        (allSorted.isEmpty || currentOdo > allSorted.last.km)) {
      final DateTime today = DateTime.now();
      DateTime curDate = _parseAnyDate(moto?['updatedAt']) ?? today;
      if (allSorted.isNotEmpty && !curDate.isAfter(allSorted.last.date)) {
        curDate = today.isAfter(allSorted.last.date)
            ? today
            : allSorted.last.date.add(const Duration(days: 1));
      }
      allSorted.add(
        _MileagePoint(
          date: DateTime(curDate.year, curDate.month, curDate.day),
          km: currentOdo,
          label: 'เลขไมล์ปัจจุบัน',
          priority: 1,
        ),
      );
    }
    if (allSorted.isEmpty) return const [];

    // กรองตามช่วงเวลา (6 เดือน / 1 ปี / ทั้งหมด) โดยคงจุดก่อนช่วงไว้ 1 จุดเป็นฐานเส้นต่อเนื่อง
    List<_MileagePoint> scoped;
    if (_mileageRange == 2 || allSorted.length <= 2) {
      scoped = allSorted;
    } else {
      final now = DateTime.now();
      final cutoff = _mileageRange == 0
          ? DateTime(now.year, now.month - 6, now.day)
          : DateTime(now.year - 1, now.month, now.day);
      final inWindow = allSorted
          .where((p) => !p.date.isBefore(cutoff))
          .toList();
      final beforeWindow = allSorted
          .where((p) => p.date.isBefore(cutoff))
          .toList();
      final candidate = [
        if (beforeWindow.isNotEmpty) beforeWindow.last,
        ...inWindow,
      ];
      scoped = candidate.length >= 2 ? candidate : allSorted;
    }

    // หากมีจุดถี่มาก ให้ยุบเป็นรายเดือนโดยคงจุดแรกสุดและจุดล่าสุดไว้
    if (scoped.length > 40) {
      final Map<String, _MileagePoint> byMonth = {};
      for (int i = 1; i < scoped.length - 1; i++) {
        final p = scoped[i];
        final mKey =
            '${p.date.year}-${p.date.month.toString().padLeft(2, '0')}';
        final prev = byMonth[mKey];
        if (prev == null || p.km >= prev.km) {
          byMonth[mKey] = p;
        }
      }
      final middle = byMonth.values.toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      scoped = [scoped.first, ...middle, scoped.last];
    }

    return scoped;
  }

  String _formatShortThaiDayMonth(DateTime d) {
    final yr = (d.year + 543) % 100;
    return '${d.day} ${_thaiMonthsShort[d.month]} $yr';
  }

  Widget _buildMileageGrowthCard(AppColors colors, Map<String, dynamic>? moto) {
    final points = _collectMileagePoints(moto);
    if (points.isEmpty) return const SizedBox.shrink();

    final fmt = NumberFormat('#,###');
    final int effectiveIdx =
        (_selectedMileageIdx != null &&
            _selectedMileageIdx! >= 0 &&
            _selectedMileageIdx! < points.length)
        ? _selectedMileageIdx!
        : points.length - 1;

    final firstPt = points.first;
    final lastPt = points.last;
    final int growthKm = math.max(0, lastPt.km - firstPt.km);
    final int spanDays = math.max(
      1,
      lastPt.date.difference(firstPt.date).inDays,
    );
    final double kmPerDay = points.length >= 2 ? growthKm / spanDays : 0.0;
    final double kmPerMonth = kmPerDay * 30.0;

    Widget buildRangePill(int index, String text) {
      final selected = _mileageRange == index;
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          if (_mileageRange == index) return;
          setState(() {
            _mileageRange = index;
            _selectedMileageIdx = null;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? colors.primary
                : Colors.grey.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              color: selected ? Colors.white : colors.textSecondary,
            ),
          ),
        ),
      );
    }

    // คำนวณขอบเขตแกน Y เพื่อให้เห็นความชันการเติบโตชัดเจน
    int minKm = points.first.km;
    int maxKm = points.first.km;
    for (final p in points) {
      if (p.km < minKm) minKm = p.km;
      if (p.km > maxKm) maxKm = p.km;
    }
    final int rawSpread = math.max(100, maxKm - minKm);
    final double padY = rawSpread * 0.16;
    final double chartMinY = math.max(0.0, minKm - padY);
    final double chartMaxY = maxKm + padY;
    final double chartMidY = (chartMinY + chartMaxY) / 2.0;

    final selectedPt = points[effectiveIdx];
    final int? deltaFromPrev = effectiveIdx > 0
        ? selectedPt.km - points[effectiveIdx - 1].km
        : null;

    // ตำแหน่งแกน X ตามเวลาจริง (ช่วงที่ขี่นานกว่า = ระยะห่างมากกว่า) ความชันของเส้นจึงสะท้อนอัตราการขี่จริง
    final int totalSpanMs = math.max(
      1,
      lastPt.date.millisecondsSinceEpoch - firstPt.date.millisecondsSinceEpoch,
    );
    final List<double> xFractions = points.length < 2
        ? const [0.0]
        : points
              .map(
                (p) =>
                    ((p.date.millisecondsSinceEpoch -
                                firstPt.date.millisecondsSinceEpoch) /
                            totalSpanMs)
                        .clamp(0.0, 1.0),
              )
              .toList();
    final DateTime midDate = DateTime.fromMillisecondsSinceEpoch(
      firstPt.date.millisecondsSinceEpoch + totalSpanMs ~/ 2,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ส่วนหัว + ตัวเลือกช่วงเวลา (6 ด. / 1 ปี / ทั้งหมด)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.trending_up_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    'กราฟการเติบโตของเลขไมล์',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
              if (points.length >= 2)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildRangePill(0, '6 ด.'),
                    const SizedBox(width: 4),
                    buildRangePill(1, '1 ปี'),
                    const SizedBox(width: 4),
                    buildRangePill(2, 'ทั้งหมด'),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),

          if (points.length < 2)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.timeline_rounded, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'เลขไมล์ตั้งต้น ${fmt.format(firstPt.km)} กม. (${_formatShortThaiDayMonth(firstPt.date)}) — เมื่อมีการบันทึกเลขไมล์เพิ่มตอนเติมน้ำมัน ซ่อมบำรุง หรืออัปเดตไมล์ ระบบจะวาดเส้นแนวโน้มการเติบโตให้อัตโนมัติ',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            // แถบสรุประยะทางที่เพิ่มขึ้น & อัตราขี่เฉลี่ย
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ระยะทางสะสมที่เพิ่มขึ้น',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '+${fmt.format(growthKm)} กม.',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          Text(
                            '${fmt.format(firstPt.km)} → ${fmt.format(lastPt.km)} กม.',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    VerticalDivider(
                      width: 18,
                      thickness: 1,
                      color: Colors.grey.withValues(alpha: 0.2),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'อัตราการขับขี่เฉลี่ย',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '~${kmPerDay >= 10 ? kmPerDay.toStringAsFixed(0) : kmPerDay.toStringAsFixed(1)} กม./วัน',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            'ประมาณ ${fmt.format(kmPerMonth.round())} กม./เดือน',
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
              ),
            ),
            const SizedBox(height: 14),

            // พื้นที่กราฟเส้นพร้อมไล่เฉดสี (แตะหรือลากนิ้วดูแต่ละจุดได้)
            SizedBox(
              height: 165,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 40,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatCompactKm(chartMaxY),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatCompactKm(chartMidY),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatCompactKm(chartMinY),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const double xLabelHeight = 22.0;
                        final double plotWidth = constraints.maxWidth;
                        final double plotHeight = math.max(
                          40.0,
                          constraints.maxHeight - xLabelHeight,
                        );

                        void selectNearest(double localDx) {
                          if (points.length < 2 || plotWidth <= 0) return;
                          const double hPad = 8.0;
                          final double usableW = math.max(
                            1.0,
                            plotWidth - hPad * 2,
                          );
                          final double ratio = ((localDx - hPad) / usableW)
                              .clamp(0.0, 1.0);
                          int idx = 0;
                          double best = double.infinity;
                          for (int i = 0; i < xFractions.length; i++) {
                            final double d = (xFractions[i] - ratio).abs();
                            if (d < best) {
                              best = d;
                              idx = i;
                            }
                          }
                          if (_selectedMileageIdx != idx) {
                            setState(() => _selectedMileageIdx = idx);
                          }
                        }

                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) => selectNearest(d.localPosition.dx),
                          onHorizontalDragUpdate: (d) =>
                              selectNearest(d.localPosition.dx),
                          child: Column(
                            children: [
                              SizedBox(
                                width: plotWidth,
                                height: plotHeight,
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    size: Size(plotWidth, plotHeight),
                                    painter: _MileageGrowthChartPainter(
                                      points: points,
                                      xFractions: xFractions,
                                      minY: chartMinY,
                                      maxY: chartMaxY,
                                      lineColor: colors.primary,
                                      selectedIdx: effectiveIdx,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: xLabelHeight,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _formatShortThaiDayMonth(firstPt.date),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                    if (points.length >= 3)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          _formatShortThaiDayMonth(midDate),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _formatShortThaiDayMonth(lastPt.date),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),

            // แถบแสดงรายละเอียดจุดที่กำลังแตะเลือก (หรือจุดล่าสุด)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_formatShortThaiDayMonth(selectedPt.date)} • ${selectedPt.label}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    '${fmt.format(selectedPt.km)} กม.${deltaFromPrev != null && deltaFromPrev != 0 ? ' (${deltaFromPrev > 0 ? '+' : ''}${fmt.format(deltaFromPrev)} กม.)' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: colors.primary,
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

  // ===========================================================================
  // ระบบส่งออกรายงานผล (จุดเดียว ไม่ซ้ำซ้อน)
  // ===========================================================================

  void _openExportSheet({
    required AppColors colors,
    required Map<String, dynamic>? moto,
    required _ForecastSummary forecast,
    ReportExportScope? forceScope,
  }) {
    final defaultScope =
        forceScope ??
        (_activeTab == 0 ? ReportExportScope.month : ReportExportScope.year);
    final targetYear = _activeTab == 1
        ? _selectedYearForMonthly
        : (_activeTab == 2 ? _yearA : _selectedMonth.year);

    showReportExportSheet(
      context: context,
      colors: colors,
      moto: moto,
      allHistoryItems: _historyList,
      selectedMonth: _selectedMonth,
      selectedYear: targetYear,
      initialScope: defaultScope,
      upcomingForecast: forecast.upcomingItems
          .map(
            (f) => ReportExportForecastItem(
              title: f.title,
              dueLabel: f.dueLabel,
              isOverdue: f.isOverdue,
              estimatedCost: f.estimatedCost,
            ),
          )
          .toList(),
      isLineLinked: _isLineLinked,
      lineUserId: _lineUserId,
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
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final int cols = constraints.maxWidth < 250 ? 3 : 4;
                  final double tileWidth =
                      (constraints.maxWidth - ((cols - 1) * 8)) / cols;
                  return Column(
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
                              onPressed: () =>
                                  setDialogState(() => pickerYear--),
                            ),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'พ.ศ. $thaiYear',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.chevron_right_rounded),
                              onPressed: pickerYear >= DateTime.now().year
                                  ? null
                                  : () => setDialogState(() => pickerYear++),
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
                          final now = DateTime.now();
                          final isFutureMonth =
                              pickerYear > now.year ||
                              (pickerYear == now.year && monthNum > now.month);
                          final isSelected =
                              pickerYear == _selectedMonth.year &&
                              pickerMonth == monthNum;

                          final hasData =
                              !isFutureMonth &&
                              _historyList.any((item) {
                                final d = _extractTimestamp(item);
                                return d != null &&
                                    d.year == pickerYear &&
                                    d.month == monthNum;
                              });

                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: isFutureMonth
                                ? null
                                : () {
                                    setState(() {
                                      _selectedMonth = DateTime(
                                        pickerYear,
                                        monthNum,
                                        1,
                                      );
                                    });
                                    Navigator.pop(ctx);
                                  },
                            child: Opacity(
                              opacity: isFutureMonth ? 0.35 : 1.0,
                              child: Container(
                                width: tileWidth,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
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
                            ),
                          );
                        }),
                      ),
                    ],
                  );
                },
              ),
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
                    // 1. การ์ดภาพรวมรถ + ดัชนีสุขภาพการดูแล 3 ช่อง (พร้อมปุ่มส่งออกจุดเดียวด้านขวาบน)
                    _buildVehicleExecutiveCard(colors, moto, forecast),
                    const SizedBox(height: 12),

                    // 2. กราฟการเติบโตของเลขไมล์สะสม
                    if (moto != null) ...[
                      _buildMileageGrowthCard(colors, moto),
                      const SizedBox(height: 14),
                    ],

                    // 2.5 การ์ดเปรียบเทียบค่าใช้จ่ายรถแต่ละคันในบัญชี (แสดงบนหน้าหลักรายงานทันทีเมื่อมีรถตั้งแต่ 2 คัน)
                    if (_multiMotoComparison.length >= 2) ...[
                      _buildMultiMotoComparisonCard(
                        colors,
                        moto?['id']?.toString(),
                      ),
                      const SizedBox(height: 14),
                    ],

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
                      // 3. แถบสลับ 3 แท็บวิเคราะห์ค่าใช้จ่าย (ในเดือนนี้ | เทียบรายเดือน | เทียบรายปี)
                      _buildMainTabSwitcher(colors),
                      const SizedBox(height: 16),

                      // 4. เนื้อหาตามแท็บที่เลือก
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
            crossAxisAlignment: CrossAxisAlignment.start,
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
                    ),
                  ],
                ),
              ),
              if (_historyList.isNotEmpty || _activeReminders.isNotEmpty) ...[
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openExportSheet(
                    colors: colors,
                    moto: moto,
                    forecast: forecast,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.22),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.ios_share_rounded,
                          size: 14,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'ส่งออก',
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
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: kFuelAccentColor,
                      ),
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
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            style: TextStyle(fontSize: 10.5, color: Colors.grey[600]),
          ),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: Colors.grey[600]),
            ),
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
      ),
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
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: isSelected ? Colors.white : colors.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? Colors.white : colors.textSecondary,
                ),
              ),
            ],
          ),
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
              Column(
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      Text(
                        '฿${NumberFormat('#,##0').format(totalCost)}',
                        style: TextStyle(
                          fontSize: 28,
                          height: 1.1,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '(${monthItems.length} รายการ)',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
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
                    Icon(Icons.analytics_outlined, size: 13, color: badgeColor),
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.workspace_premium_rounded,
                                size: 15,
                                color: colors.primary,
                              ),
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
                              ),
                            ),
                          ],
                        ),
                      if (fuelLiters > 0) ...[
                        if (itemBreakdown.isNotEmpty) const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.local_gas_station_rounded,
                                size: 15,
                                color: kFuelAccentColor,
                              ),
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
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (mileageHighlight != null) ...[
                        if (itemBreakdown.isNotEmpty || fuelLiters > 0)
                          const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.route_rounded,
                                size: 15,
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                mileageHighlight,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.textSecondary,
                                ),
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

    Widget buildDonutRing() {
      return SizedBox(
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
              padding: const EdgeInsets.symmetric(horizontal: 20),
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
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      topSlice.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget buildLegendColumn() {
      return Column(
        children: slices.map((s) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: s.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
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
                  ),
                ),
                const SizedBox(width: 6),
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
      );
    }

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
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 310) {
                return Column(
                  children: [
                    Center(child: buildDonutRing()),
                    const SizedBox(height: 14),
                    buildLegendColumn(),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  buildDonutRing(),
                  const SizedBox(width: 16),
                  Expanded(child: buildLegendColumn()),
                ],
              );
            },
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
                      crossAxisAlignment: CrossAxisAlignment.start,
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
                      'งบประมาณที่ต้องเตรียมเร็วๆ นี้',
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        up.isService
                            ? Icons.build_circle_outlined
                            : Icons.description_outlined,
                        size: 18,
                        color: up.isService
                            ? colors.serviceBadge
                            : colors.docBadge,
                      ),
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
                    const SizedBox(width: 8),
                    Text(
                      up.estimatedCost > 0
                          ? '${up.isExactUserPrice ? '' : '~'}฿${NumberFormat('#,##0').format(up.estimatedCost)}'
                          : (up.isExactUserPrice ? 'ฟรี (฿0)' : 'เช็คตามระยะ'),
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
    final now = DateTime.now();
    final isAtCurrentOrFuture =
        _selectedMonth.year > now.year ||
        (_selectedMonth.year == now.year && _selectedMonth.month >= now.month);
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
          Flexible(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _showMonthYearPickerDialog,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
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
                      Icon(
                        Icons.arrow_drop_down,
                        size: 18,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: isAtCurrentOrFuture
                ? null
                : () {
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
      monthlyStats[mIdx]['cost'] =
          (monthlyStats[mIdx]['cost'] as double) + cost;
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
      deltaBadgeText =
          '+฿${NumberFormat('#,##0').format(diffPrev)} จากเดือนก่อน';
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
                                                                color:
                                                                    isSelected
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
                                                                color:
                                                                    isSelected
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
                                                                color:
                                                                    isSelected
                                                                    ? kFuelAccentColor
                                                                    : kFuelAccentColor.withValues(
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
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 1,
                                                      ),
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(
                                                      _thaiMonthsShort[monthNum],
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            isSelected ||
                                                                cost > 0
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
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'วิเคราะห์เดือนที่เลือกเทียบเกณฑ์',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                  Container(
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
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: deltaBadgeColor,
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.trending_up_rounded,
                          size: 16,
                          color: Color(0xFFD97706),
                        ),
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
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'ภาพรวมปี $thaiA เทียบปี $thaiB',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                  Container(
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
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: diffBadgeColor,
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
        if (_multiMotoComparison.isNotEmpty) ...[
          const SizedBox(height: 16),
          _buildMultiMotoComparisonCard(colors, moto?['id']?.toString()),
        ],
      ],
    );
  }

  Widget _buildMultiMotoComparisonCard(
    AppColors colors,
    String? selectedMotoId,
  ) {
    final fmt = NumberFormat('#,##0');
    final double maxTotal = _multiMotoComparison.fold<double>(
      1.0,
      (prev, e) => math.max(prev, e.totalCost),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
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
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.compare_arrows_rounded,
                  size: 18,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'เปรียบเทียบค่าใช้จ่ายรถแต่ละคันในบัญชี',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'สรุปยอดสะสมแยกตามงานบริการ น้ำมันเชื้อเพลิง และเอกสาร (${_multiMotoComparison.length} คัน)',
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
          ..._multiMotoComparison.map((item) {
            final bool isCurrent = item.motoId == selectedMotoId;
            final double ratio = (item.totalCost / maxTotal).clamp(0.0, 1.0);
            final double? costPerKm =
                (item.drivenKm >= 50 && item.totalCost > 0)
                ? (item.totalCost / item.drivenKm)
                : null;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isCurrent
                    ? colors.primary.withValues(alpha: 0.05)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isCurrent
                      ? colors.primary.withValues(alpha: 0.35)
                      : Colors.grey.shade200,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${item.title} (${item.plateText})${isCurrent ? ' • คันที่เลือก' : ''}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: isCurrent
                              ? colors.primary
                              : colors.textPrimary,
                        ),
                      ),
                      Text(
                        '฿${fmt.format(item.totalCost)}',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: item.totalCost > 0 ? math.max(0.04, ratio) : 0.0,
                      minHeight: 7,
                      backgroundColor: Colors.grey.shade200,
                      color: isCurrent
                          ? colors.primary
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      Text(
                        'ซ่อมบำรุง ฿${fmt.format(item.serviceCost)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                      Text(
                        'น้ำมัน ฿${fmt.format(item.fuelCost)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: kFuelAccentColor,
                        ),
                      ),
                      Text(
                        'เอกสาร ฿${fmt.format(item.docCost)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                      if (costPerKm != null)
                        Text(
                          'เฉลี่ย ฿${costPerKm.toStringAsFixed(2)}/กม.',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: colors.primary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }),
          if (_multiMotoComparison.length == 1)
            Text(
              'หมายเหตุ: เมื่อคุณเพิ่มรถจักรยานยนต์คันที่ 2 ในบัญชี ระบบจะแสดงกราฟเปรียบเทียบค่าใช้จ่ายระหว่างรถแต่ละคันในส่วนนี้โดยอัตโนมัติ',
              style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
            ),
        ],
      ),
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

    final out = map.values.where((r) => r.costA > 0 || r.costB > 0).toList()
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
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 11, color: colors.textSecondary),
                  ),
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
              Text(yearBLabel, style: TextStyle(fontSize: 10.5, color: colorB)),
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
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 68),
          child: Text(
            amountText,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: textColor,
            ),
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

class _MileagePoint {
  final DateTime date;
  final int km;
  final String label;
  final int priority;

  const _MileagePoint({
    required this.date,
    required this.km,
    required this.label,
    required this.priority,
  });
}

class _MileageGrowthChartPainter extends CustomPainter {
  final List<_MileagePoint> points;
  final List<double> xFractions;
  final double minY;
  final double maxY;
  final Color lineColor;
  final int selectedIdx;

  const _MileageGrowthChartPainter({
    required this.points,
    required this.xFractions,
    required this.minY,
    required this.maxY,
    required this.lineColor,
    required this.selectedIdx,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double hPad = 8.0;
    const double topPad = 8.0;
    const double botPad = 6.0;
    final double plotW = math.max(1.0, size.width - hPad * 2);
    final double plotH = math.max(1.0, size.height - topPad - botPad);
    final double rangeY = math.max(1.0, maxY - minY);

    // เส้นตารางแนวนอน 3 ระดับ
    final Paint gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1.0;
    for (int i = 0; i <= 2; i++) {
      final double y = topPad + (plotH * (i / 2.0));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.length < 2) return;

    final List<Offset> coords = List.generate(points.length, (i) {
      final double fx = i < xFractions.length
          ? xFractions[i]
          : i / (points.length - 1);
      final double x = hPad + plotW * fx;
      final double normY = ((points[i].km - minY) / rangeY).clamp(0.0, 1.0);
      final double y = topPad + plotH * (1.0 - normY);
      return Offset(x, y);
    });

    // เส้นตรงเชื่อมทุกจุดตามลำดับเวลา (ไม่ใช้เส้นโค้งที่ทำให้ค่าคลาดเคลื่อน)
    final Path linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 1; i < coords.length; i++) {
      linePath.lineTo(coords[i].dx, coords[i].dy);
    }

    // วาดพื้นที่ไล่เฉดสีใต้เส้นกราฟ
    final Path areaPath = Path.from(linePath)
      ..lineTo(coords.last.dx, topPad + plotH)
      ..lineTo(coords.first.dx, topPad + plotH)
      ..close();

    final Paint areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.22),
          lineColor.withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, topPad, size.width, plotH));
    canvas.drawPath(areaPath, areaPaint);

    // เส้นไกด์แนวตั้งของจุดที่เลือก
    if (selectedIdx >= 0 && selectedIdx < coords.length) {
      final Offset sel = coords[selectedIdx];
      final Paint guidePaint = Paint()
        ..color = lineColor.withValues(alpha: 0.28)
        ..strokeWidth = 1.2;
      canvas.drawLine(
        Offset(sel.dx, topPad),
        Offset(sel.dx, topPad + plotH),
        guidePaint,
      );
    }

    // เส้นกราฟหลัก
    final Paint strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    // วาดจุดข้อมูล
    final Paint whiteFill = Paint()..color = Colors.white;
    final Paint dotStroke = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    for (int i = 0; i < coords.length; i++) {
      final Offset c = coords[i];
      final bool isSel = i == selectedIdx;
      if (isSel) {
        canvas.drawCircle(
          c,
          7.5,
          Paint()..color = lineColor.withValues(alpha: 0.18),
        );
        canvas.drawCircle(c, 4.5, Paint()..color = lineColor);
        canvas.drawCircle(c, 2.0, whiteFill);
      } else if (coords.length <= 12 || i == 0 || i == coords.length - 1) {
        canvas.drawCircle(c, 3.3, whiteFill);
        canvas.drawCircle(c, 3.3, dotStroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MileageGrowthChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.xFractions != xFractions ||
        oldDelegate.minY != minY ||
        oldDelegate.maxY != maxY ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.selectedIdx != selectedIdx;
  }
}

class _MotoCostComparisonItem {
  final String motoId;
  final String title;
  final String plateText;
  final double serviceCost;
  final double fuelCost;
  final double docCost;
  final int recordCount;
  final int drivenKm;

  const _MotoCostComparisonItem({
    required this.motoId,
    required this.title,
    required this.plateText,
    required this.serviceCost,
    required this.fuelCost,
    required this.docCost,
    required this.recordCount,
    required this.drivenKm,
  });

  double get totalCost => serviceCost + fuelCost + docCost;
}
