import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../input_hint_helper.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../notification_service.dart';
import '../thai_oil_price_service.dart';
import '../theme/app_theme.dart';

const Color kFuelAccentColor = Color(0xFFEA580C);

const List<String> kThaiFuelTypes = [
  'แก๊สโซฮอล์ 95',
  'แก๊สโซฮอล์ 91',
  'E20',
  'เบนซิน 95',
  'พรีเมียม 95',
];

const List<int> kQuickFuelAmounts = [50, 80, 100, 120, 150, 200];

void showFuelBottomSheet(
  BuildContext context, {
  required int currentMileage,
  String? motoId,
  String? motoLabel,
  required VoidCallback onSaved,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FuelBottomSheet(
      currentMileage: currentMileage,
      motoId: motoId,
      motoLabel: motoLabel,
      onSaved: onSaved,
    ),
  );
}

class FuelBottomSheet extends StatefulWidget {
  final int currentMileage;
  final String? motoId;
  final String? motoLabel;
  final VoidCallback onSaved;

  const FuelBottomSheet({
    super.key,
    required this.currentMileage,
    this.motoId,
    this.motoLabel,
    required this.onSaved,
  });

  @override
  State<FuelBottomSheet> createState() => _FuelBottomSheetState();
}

class _FuelBottomSheetState extends State<FuelBottomSheet>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();

  ThaiFuelStation _selectedStation = ThaiFuelStation.ptt;
  String _selectedFuelType = kThaiFuelTypes.first;
  ThaiOilPriceSnapshot? _oilSnapshot;
  bool _isLoadingOilPrices = true;

  bool _isFullTank = true;
  DateTime _doneDate = DateTime.now();
  bool _isSaving = false;
  bool _isDone = false;

  double? get _liveStationPrice =>
      _oilSnapshot?.priceFor(_selectedStation, _selectedFuelType);

  double? get _effectivePricePerLiter {
    final typed = double.tryParse(_pricePerLiterCtrl.text.trim());
    if (typed != null && typed >= 0) return typed;
    final typedCost = double.tryParse(_costCtrl.text.trim());
    final typedLiters = double.tryParse(_litersCtrl.text.trim());
    if (typedCost != null &&
        typedCost > 0 &&
        typedLiters != null &&
        typedLiters > 0) {
      return typedCost / typedLiters;
    }
    return _liveStationPrice;
  }

  double? get _predictedFuelCost {
    final typedLiters = double.tryParse(_litersCtrl.text.trim());
    final ppl =
        _liveStationPrice ?? double.tryParse(_pricePerLiterCtrl.text.trim());
    if (typedLiters != null && typedLiters > 0 && ppl != null && ppl > 0) {
      return typedLiters * ppl;
    }
    return null;
  }

  double? get _predictedLiters {
    final cost = double.tryParse(_costCtrl.text.trim()) ?? _predictedFuelCost;
    final ppl = _effectivePricePerLiter;
    if (cost != null && cost > 0 && ppl != null && ppl > 0) {
      return cost / ppl;
    }
    return null;
  }

  double? get _effectiveLiters {
    final typed = double.tryParse(_litersCtrl.text.trim());
    if (typed != null && typed > 0) return typed;
    return _predictedLiters;
  }

  final TextEditingController _costCtrl = TextEditingController();
  final TextEditingController _mileageCtrl = TextEditingController();
  final TextEditingController _litersCtrl = TextEditingController();
  final TextEditingController _pricePerLiterCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  late AnimationController _doneController;
  late Animation<double> _doneScale;

  @override
  void initState() {
    super.initState();
    if (widget.currentMileage > 0) {
      _mileageCtrl.text = widget.currentMileage.toString();
    }

    _costCtrl.addListener(_refreshFormPreview);
    _pricePerLiterCtrl.addListener(_refreshFormPreview);
    _litersCtrl.addListener(_refreshFormPreview);
    _mileageCtrl.addListener(_refreshFormPreview);

    _doneController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _doneScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _doneController, curve: Curves.elasticOut),
    );

    _initRealtimeFuelPrices();
  }

  List<String> _availableFuelsForMoto(MotoProvider motoProvider) {
    final fromSpec =
        motoProvider.selectedMotoProfile?.specs?.thaiSupportedFuels ?? const [];
    if (fromSpec.isNotEmpty) return fromSpec;
    return kThaiFuelTypes;
  }

  Future<void> _initRealtimeFuelPrices({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() => _isLoadingOilPrices = true);
    }

    final motoProvider = context.read<MotoProvider>();
    final supported = _availableFuelsForMoto(motoProvider);
    final primaryMotoFuel = motoProvider.selectedMoto?['fuelType']?.toString();

    final (savedStation, savedFuel) =
        await ThaiOilPriceService.loadUserPreferences();
    if (!forceRefresh && mounted) {
      _selectedStation = savedStation;
      if (primaryMotoFuel != null && primaryMotoFuel.trim().isNotEmpty) {
        final normalized = MotoSpecs.normalizeLegacyFuelSelection(
          primaryMotoFuel,
          supported,
        );
        if (normalized != null && supported.contains(normalized)) {
          _selectedFuelType = normalized;
        }
      } else if (savedFuel != null && supported.contains(savedFuel)) {
        _selectedFuelType = savedFuel;
      } else if (supported.isNotEmpty &&
          !supported.contains(_selectedFuelType)) {
        _selectedFuelType = supported.first;
      }
    }

    final snap = await ThaiOilPriceService.fetchLatestPrices(
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;

    setState(() {
      _oilSnapshot = snap;
      _isLoadingOilPrices = false;
    });
    _applyLivePriceToField();
  }

  /// อัปเดตราคาพยากรณ์ใน Placeholder ทันทีโดยไม่กรอกตัวเลขทับช่อง Input ของผู้ใช้
  void _applyLivePriceToField() {
    if (mounted) setState(() {});
  }

  void _refreshFormPreview() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _costCtrl.dispose();
    _mileageCtrl.dispose();
    _litersCtrl.dispose();
    _pricePerLiterCtrl.dispose();
    _noteCtrl.dispose();
    _doneController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final safeInitial = _doneDate.isAfter(today) ? today : _doneDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: DateTime(now.year - 5, 1, 1),
      lastDate: today,
    );
    if (picked != null && mounted) {
      final isToday =
          picked.year == now.year &&
          picked.month == now.month &&
          picked.day == now.day;
      setState(() {
        _doneDate = isToday
            ? now
            : DateTime(picked.year, picked.month, picked.day, 12, 0);
      });
    }
  }

  String _formatThaiDate(DateTime d) {
    const months = [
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
    return '${d.day} ${months[d.month]} ${d.year + 543}';
  }

  Future<void> _saveFuelLog() async {
    if (!_formKey.currentState!.validate()) return;

    final String rawCost = _costCtrl.text.trim();
    final double cost = rawCost.isNotEmpty
        ? (double.tryParse(rawCost) ?? 0.0)
        : (_predictedFuelCost ?? 0.0);
    final int newMileage =
        int.tryParse(_mileageCtrl.text.trim()) ?? widget.currentMileage;
    final double? liters = _effectiveLiters;
    final double? pricePerLiter = _effectivePricePerLiter;

    final now = DateTime.now();
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (_doneDate.isAfter(todayEnd)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ไม่สามารถบันทึกประวัติเติมน้ำมันล่วงหน้าได้'),
        ),
      );
      return;
    }

    final bool isToday =
        _doneDate.year == now.year &&
        _doneDate.month == now.month &&
        _doneDate.day == now.day;
    if (isToday && newMileage < widget.currentMileage) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'เติมน้ำมันวันนี้ เลขไมล์ต้องไม่น้อยกว่าไมล์ปัจจุบัน (${NumberFormat('#,###').format(widget.currentMileage)} กม.)',
          ),
        ),
      );
      return;
    }
    if (widget.currentMileage > 0 &&
        newMileage - widget.currentMileage > 5000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'ระยะทางเพิ่มขึ้นเกิน 5,000 กม. ในรอบเดียว กรุณาตรวจสอบเลขไมล์',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw Exception('ไม่พบข้อมูลผู้ใช้');

      final String motoId =
          (widget.motoId ??
                  context.read<MotoProvider>().selectedMoto?['id'] ??
                  '')
              .toString();
      if (motoId.isEmpty) {
        throw Exception('กรุณาเลือกรถจักรยานยนต์ก่อนบันทึก');
      }

      // จำปั๊มและชนิดน้ำมันที่ผู้ใช้เลือกไว้เปิดครั้งถัดไป
      await ThaiOilPriceService.saveUserPreferences(
        station: _selectedStation,
        fuelType: _selectedFuelType,
      );

      final int? distanceDelta =
          (widget.currentMileage > 0 && newMileage > widget.currentMileage)
          ? (newMileage - widget.currentMileage)
          : null;

      final List<String> specParts = [
        _selectedStation.labelTh,
        _selectedFuelType,
      ];
      if (liters != null && liters > 0) {
        specParts.add('${liters.toStringAsFixed(2)} ลิตร');
      }
      if (pricePerLiter != null && pricePerLiter > 0) {
        specParts.add('฿${pricePerLiter.toStringAsFixed(2)}/ลิตร');
      }
      if (_isFullTank) {
        specParts.add('เต็มถัง');
      }

      final historyData = <String, dynamic>{
        'type': 'เติมน้ำมัน ($_selectedFuelType)',
        'category': 'เชื้อเพลิง',
        'station': _selectedStation.labelTh,
        'fuel_type': _selectedFuelType,
        'is_full_tank': _isFullTank,
        if (liters != null && liters > 0) 'liters': liters,
        if (pricePerLiter != null && pricePerLiter > 0)
          'price_per_liter': pricePerLiter,
        if (distanceDelta != null) 'distance_delta': distanceDelta,
        'mileage': newMileage,
        'cost': cost,
        'selected_option': specParts.join(' • '),
        'note': _noteCtrl.text.trim(),
        'doneAt': Timestamp.fromDate(_doneDate),
        'date': Timestamp.fromDate(_doneDate),
        'motoId': motoId,
        'createdAt': Timestamp.now(),
      };

      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(motoId)
          .collection('history')
          .add(historyData);

      // อัปเดตเลขไมล์ปัจจุบันของรถให้อัตโนมัติเมื่อเลขไมล์เพิ่มขึ้น + เช็คแจ้งเตือนระยะทางทันที
      if (newMileage > widget.currentMileage) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(motoId)
            .update({
              'distance': newMileage,
              'updatedAt': FieldValue.serverTimestamp(),
            });

        if (mounted) {
          context.read<MotoProvider>().updateSelectedMotoDistance(
            newMileage,
            motoId: motoId,
          );
        }
        NotificationService().fetchAndScheduleNotifications(force: true);
      } else if (mounted) {
        context.read<MotoProvider>().notifyDataChanged();
      }

      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _isDone = true;
      });
      _doneController.forward();

      await Future.delayed(const Duration(milliseconds: 650));
      if (!mounted) return;
      widget.onSaved();
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showAppToast(context, 'บันทึกไม่สำเร็จ: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final int? enteredKm = int.tryParse(_mileageCtrl.text.trim());
    final int? deltaKm =
        (enteredKm != null &&
            widget.currentMileage > 0 &&
            enteredKm > widget.currentMileage)
        ? (enteredKm - widget.currentMileage)
        : null;
    final double? parsedLiters = _effectiveLiters;
    final double? livePpl = _effectivePricePerLiter;
    final double? predCost = _predictedFuelCost;
    final double? predLiters = _predictedLiters;
    final double? instantKmPerL =
        (deltaKm != null &&
            deltaKm >= 10 &&
            parsedLiters != null &&
            parsedLiters > 0 &&
            _isFullTank)
        ? (deltaKm / parsedLiters)
        : null;
    final double? tomorrowDiff =
        _oilSnapshot?.tomorrowDiffByFuelType[_selectedFuelType];

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: _isDone
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 48,
                  horizontal: 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ScaleTransition(
                      scale: _doneScale,
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF16A34A,
                          ).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.local_gas_station_rounded,
                          color: Color(0xFF16A34A),
                          size: 42,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'บันทึกการเติมน้ำมันเรียบร้อย!',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      deltaKm != null
                          ? 'อัปเดตเลขไมล์รถเพิ่ม +${NumberFormat('#,###').format(deltaKm)} กม. อัตโนมัติแล้ว'
                          : 'บันทึกลงประวัติและรายงานค่าใช้จ่ายของรถคันนี้แล้ว',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            : SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  MediaQuery.of(context).padding.bottom + 20,
                ),
                child: Form(
                  key: _formKey,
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
                      const SizedBox(height: 14),

                      // Header
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: kFuelAccentColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.local_gas_station_rounded,
                              color: kFuelAccentColor,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'บันทึกการเติมน้ำมัน',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                Text(
                                  widget.motoLabel?.isNotEmpty == true
                                      ? widget.motoLabel!
                                      : 'ดึงราคาน้ำมันวันนี้และอัปเดตไมล์อัตโนมัติ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // 0. แถบเลือกสถานีบริการน้ำมัน + สถานะดึงราคา Real-time (แสดงครบไม่ตัดคำ)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'สถานีบริการ (ราคาวันนี้)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (_isLoadingOilPrices)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: kFuelAccentColor,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'กำลังดึงราคา...',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            )
                          else if (_oilSnapshot != null)
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () =>
                                  _initRealtimeFuelPrices(forceRefresh: true),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _oilSnapshot!.isFromCache
                                          ? Icons.history_rounded
                                          : Icons.bolt_rounded,
                                      size: 13,
                                      color: _oilSnapshot!.isFromCache
                                          ? colors.textSecondary
                                          : const Color(0xFF16A34A),
                                    ),
                                    const SizedBox(width: 2),
                                    Flexible(
                                      child: Text(
                                        _oilSnapshot!.isFromCache
                                            ? 'ราคาแคชล่าสุด'
                                            : 'อัปเดต ${_oilSnapshot!.dateLabel}',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: _oilSnapshot!.isFromCache
                                              ? colors.textSecondary
                                              : const Color(0xFF16A34A),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Icon(
                                      Icons.refresh_rounded,
                                      size: 13,
                                      color: colors.textSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: ThaiFuelStation.values.map((st) {
                            final isSelected = _selectedStation == st;
                            return Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  setState(() => _selectedStation = st);
                                  _applyLivePriceToField();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? st.brandColor
                                        : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected
                                          ? st.brandColor
                                          : Colors.grey.shade300,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? Colors.white
                                              : st.brandColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        st.labelTh,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.w600,
                                          color: isSelected
                                              ? Colors.white
                                              : colors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 1. เลือกชนิดน้ำมัน (แสดงเฉพาะเชื้อเพลิงที่รถคันนี้รองรับจริง)
                      Builder(
                        builder: (context) {
                          final motoProvider = context.watch<MotoProvider>();
                          final availableFuels = _availableFuelsForMoto(
                            motoProvider,
                          );
                          final primaryFuel =
                              MotoSpecs.normalizeLegacyFuelSelection(
                                motoProvider.selectedMoto?['fuelType']
                                    ?.toString(),
                                availableFuels,
                              );
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ชนิดน้ำมันเชื้อเพลิง (รองรับเฉพาะรุ่นรถของคุณ)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: availableFuels.map((fuel) {
                                  final selected = _selectedFuelType == fuel;
                                  final isPrimary = primaryFuel == fuel;
                                  final liveP = _oilSnapshot?.priceFor(
                                    _selectedStation,
                                    fuel,
                                  );
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      setState(() => _selectedFuelType = fuel);
                                      _applyLivePriceToField();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? kFuelAccentColor
                                            : Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: selected
                                              ? kFuelAccentColor
                                              : (isPrimary
                                                    ? kFuelAccentColor
                                                          .withValues(
                                                            alpha: 0.45,
                                                          )
                                                    : Colors.grey.shade300),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            isPrimary ? '$fuel (หลัก)' : fuel,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: selected
                                                  ? FontWeight.bold
                                                  : FontWeight.w500,
                                              color: selected
                                                  ? Colors.white
                                                  : colors.textPrimary,
                                            ),
                                          ),
                                          if (liveP != null) ...[
                                            const SizedBox(width: 5),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: selected
                                                    ? Colors.white.withValues(
                                                        alpha: 0.22,
                                                      )
                                                    : kFuelAccentColor
                                                          .withValues(
                                                            alpha: 0.1,
                                                          ),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                liveP.toStringAsFixed(2),
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: selected
                                                      ? Colors.white
                                                      : kFuelAccentColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          );
                        },
                      ),

                      if (tomorrowDiff != null && tomorrowDiff != 0) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: tomorrowDiff < 0
                                ? const Color(
                                    0xFF16A34A,
                                  ).withValues(alpha: 0.09)
                                : const Color(
                                    0xFFD97706,
                                  ).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                tomorrowDiff < 0
                                    ? Icons.trending_down_rounded
                                    : Icons.trending_up_rounded,
                                size: 15,
                                color: tomorrowDiff < 0
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFD97706),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  tomorrowDiff < 0
                                      ? 'ประกาศราคาพรุ่งนี้ตี 5 ปรับลด ${tomorrowDiff.toStringAsFixed(2)} บาท/ลิตร'
                                      : 'ประกาศราคาพรุ่งนี้ตี 5 ปรับขึ้น +${tomorrowDiff.toStringAsFixed(2)} บาท/ลิตร',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: tomorrowDiff < 0
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // 2. ยอดเงินที่เติม + ปุ่มลัดยอดฮิต
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'จำนวนเงินที่เติม (บาท) *',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                setState(() => _isFullTank = !_isFullTank),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isFullTank
                                        ? Icons.check_box_rounded
                                        : Icons.check_box_outline_blank_rounded,
                                    size: 17,
                                    color: _isFullTank
                                        ? kFuelAccentColor
                                        : colors.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'เติมเต็มถัง',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _isFullTank
                                          ? kFuelAccentColor
                                          : colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _costCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: AppInputFormatters.decimal(
                          maxWholeDigits: 4,
                          maxDecimalDigits: 2,
                        ),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                        decoration: _inputDeco(
                          hint: predCost != null
                              ? 'เช่น ${predCost.toStringAsFixed(0)}'
                              : 'เช่น 100',
                          prefixIcon: Icons.payments_outlined,
                          suffixText: 'บาท',
                          colors: colors,
                        ),
                        validator: (val) {
                          final trimmed = (val ?? '').trim();
                          if (trimmed.isEmpty) {
                            if (_predictedFuelCost != null) return null;
                            return 'กรุณากรอกจำนวนเงินที่เติม (หรือกรอก 0)';
                          }
                          final v = double.tryParse(trimmed);
                          if (v == null || v < 0) {
                            return 'กรุณากรอกจำนวนเงินที่ถูกต้อง';
                          }
                          if (v > 3000) {
                            return 'ยอดเงินเติมมอเตอร์ไซค์ไม่ควรเกิน 3,000 บาท';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: kQuickFuelAmounts.map((amt) {
                            final isCurrent =
                                _costCtrl.text.trim() == amt.toString();
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: isCurrent
                                    ? kFuelAccentColor.withValues(alpha: 0.14)
                                    : Colors.grey.shade100,
                                side: BorderSide(
                                  color: isCurrent
                                      ? kFuelAccentColor
                                      : Colors.grey.shade300,
                                ),
                                label: Text(
                                  '฿$amt',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: isCurrent
                                        ? kFuelAccentColor
                                        : colors.textPrimary,
                                  ),
                                ),
                                onPressed: () {
                                  _costCtrl.text = amt.toString();
                                  _costCtrl
                                      .selection = TextSelection.fromPosition(
                                    TextPosition(offset: _costCtrl.text.length),
                                  );
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3. เลขไมล์หน้าปัดปัจจุบัน
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'เลขไมล์หน้าปัดปัจจุบัน (กม.) *',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (deltaKm != null)
                            Text(
                              '+${NumberFormat('#,###').format(deltaKm)} กม.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF16A34A),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _mileageCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: AppInputFormatters.digitsOnly(
                          maxDigits: 6,
                        ),
                        decoration: _inputDeco(
                          hint: widget.currentMileage > 0
                              ? 'เช่น ${NumberFormat('#,###').format(widget.currentMileage + 120)}'
                              : 'เช่น 12500',
                          prefixIcon: Icons.speed_rounded,
                          suffixText: 'กม.',
                          colors: colors,
                        ),
                        validator: (val) {
                          final v = int.tryParse((val ?? '').trim());
                          if (v == null || v < 0) {
                            return 'กรุณากรอกเลขไมล์เป็นตัวเลขจำนวนเต็ม';
                          }
                          if (v > 999999) {
                            return 'เลขไมล์สูงสุดไม่เกิน 999,999 กม.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),

                      // 4. จำนวนลิตร & ราคาต่อลิตร (เติมให้จากราคา Real-time อัตโนมัติ และแก้ไขเองได้)
                      Text(
                        'ปริมาณน้ำมัน & ราคาหน้าตู้ (ดึงราคา กทม. วันนี้ให้อัตโนมัติ แก้ไขได้)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _litersCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: AppInputFormatters.decimal(
                                maxWholeDigits: 2,
                                maxDecimalDigits: 2,
                              ),
                              decoration: _inputDeco(
                                hint: predLiters != null
                                    ? '~${predLiters.toStringAsFixed(2)}'
                                    : 'เช่น 2.80',
                                prefixIcon: Icons.water_drop_outlined,
                                suffixText: 'ลิตร',
                                colors: colors,
                              ),
                              validator: (val) {
                                final t = (val ?? '').trim();
                                if (t.isEmpty) return null;
                                final v = double.tryParse(t);
                                if (v == null || v <= 0 || v > 50) {
                                  return 'ไม่เกิน 50 ลิตร';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _pricePerLiterCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: AppInputFormatters.decimal(
                                maxWholeDigits: 3,
                                maxDecimalDigits: 2,
                              ),
                              decoration: _inputDeco(
                                hint: livePpl != null
                                    ? 'เช่น ${livePpl.toStringAsFixed(2)}'
                                    : 'เช่น 35.85',
                                prefixIcon: Icons.sell_outlined,
                                suffixText: '฿/L',
                                colors: colors,
                              ),
                              validator: (val) {
                                final t = (val ?? '').trim();
                                if (t.isEmpty) return null;
                                final v = double.tryParse(t);
                                if (v == null || v < 0 || v > 150) {
                                  return 'ราคา 0–150 ฿';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),

                      if (instantKmPerL != null &&
                          instantKmPerL >= 8 &&
                          instantKmPerL <= 100) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF16A34A,
                            ).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.eco_rounded,
                                size: 16,
                                color: Color(0xFF16A34A),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'อัตราสิ้นเปลืองรอบนี้: ~${instantKmPerL.toStringAsFixed(1)} กม./ลิตร',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF15803D),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),

                      // 5. วันที่เติม & หมายเหตุสั้นๆ
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final Widget dateTile = InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _pickDate,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.grey.shade300),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.calendar_today_rounded,
                                    size: 15,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _formatThaiDate(_doneDate),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                          final Widget noteField = TextFormField(
                            controller: _noteCtrl,
                            inputFormatters: AppInputFormatters.singleLine(
                              maxLength: 120,
                            ),
                            decoration: _inputDeco(
                              hint: 'เช่น เติมปั๊มหน้าบ้าน, เติมก่อนออกทริป',
                              prefixIcon: Icons.notes_rounded,
                              colors: colors,
                            ),
                          );

                          if (constraints.maxWidth < 310) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                dateTile,
                                const SizedBox(height: 10),
                                noteField,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              dateTile,
                              const SizedBox(width: 10),
                              Expanded(child: noteField),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),

                      // ปุ่มบันทึก
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _isSaving ? null : _saveFuelLog,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.local_gas_station_rounded,
                                  size: 20,
                                ),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _isSaving
                                  ? 'กำลังบันทึก...'
                                  : 'บันทึกเติมน้ำมันและอัปเดตไมล์',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  InputDecoration _inputDeco({
    required String hint,
    required IconData prefixIcon,
    required AppColors colors,
    String? suffixText,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade400),
      prefixIcon: Icon(prefixIcon, size: 17, color: Colors.grey.shade600),
      prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 36),
      suffixText: suffixText,
      suffixStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: colors.textSecondary,
      ),
      filled: true,
      fillColor: Colors.grey.shade100,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
    );
  }
}
