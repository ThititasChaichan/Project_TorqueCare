import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../input_hint_helper.dart';
import '../moto_provider.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'fuel_bottom_sheet.dart';
import 'tick_bottom_sheet.dart';
import 'uiverse_loader.dart';
import 'widget.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> _historyList = [];
  bool _isLoading = true;
  String? _lastMotoId;
  int _lastDataVersion = -1;
  bool _initialized = false;
  int _fetchSeq = 0;

  // โหมดตัวกรอง: true = ดูแยกรายเดือน, false = ดูข้อมูลรวมทั้งหมด
  bool _isMonthlyView = true;

  // เดือนที่เลือกสำหรับโหมดรายเดือน (ปี ค.ศ., เดือน 1-12)
  DateTime _selectedMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    1,
  );

  // กรองหมวดหมู่: 0 = ทั้งหมด, 1 = เอกสาร, 2 = บริการ, 3 = เชื้อเพลิง
  int _selectedCategoryFilter = 0;

  // ค้นหา
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _showSearchBar = false;

  final List<Map<String, dynamic>> _menuItems = const [
    {
      "icon": Icons.local_gas_station_rounded,
      "text": "บันทึกเติมน้ำมัน",
      "color": kFuelAccentColor,
    },
    {"icon": Icons.description_rounded, "text": "บันทึกประวัติเอกสาร"},
    {"icon": Icons.construction_rounded, "text": "บันทึกประวัติงานบริการ"},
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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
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
      _fetchHistory(targetMotoId: motoId);
    } else if (dataVer != _lastDataVersion) {
      _lastDataVersion = dataVer;
      _fetchHistory(targetMotoId: motoId, silent: true);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchHistory({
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
      });
    }

    final moto = context.read<MotoProvider>().selectedMoto;
    final String? motoId = targetMotoId ?? moto?['id']?.toString();

    List<Map<String, dynamic>> tempList = [];

    try {
      // 1. ดึงประวัติเฉพาะของรถคันที่เลือก
      if (motoId != null && motoId.isNotEmpty) {
        final motoHistorySnap = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(motoId)
            .collection('history')
            .get();

        for (var doc in motoHistorySnap.docs) {
          final data = doc.data();
          data['id'] = doc.id;
          data['docPath'] = doc.reference.path;
          tempList.add(data);
        }
      }

      // 2. ดึงประวัติระดับผู้ใช้ (เฉพาะใบขับขี่ หรือรายการที่ผูกกับ motoId คันนี้เท่านั้น ไม่ให้ปนข้ามคัน)
      final userHistorySnap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('history')
          .get();

      if (!mounted || seq != _fetchSeq) return;

      for (var doc in userHistorySnap.docs) {
        final data = doc.data();
        final itemMotoId = (data['motoId'] ?? '').toString();
        final itemType = (data['type'] ?? '').toString();
        final belongsToSelected =
            (motoId != null && motoId.isNotEmpty && itemMotoId == motoId) ||
            (itemMotoId.isEmpty && itemType == 'ใบขับขี่');
        if (!belongsToSelected) continue;

        data['id'] = doc.id;
        data['docPath'] = doc.reference.path;
        tempList.add(data);
      }

      // เรียงลำดับจากวันที่ล่าสุดไปยังอดีต (descending)
      tempList.sort((a, b) {
        final tA = _extractTimestamp(a);
        final tB = _extractTimestamp(b);
        if (tA == null && tB == null) return 0;
        if (tA == null) return 1;
        if (tB == null) return -1;
        return tB.compareTo(tA);
      });

      if (mounted && seq == _fetchSeq) {
        setState(() {
          _historyList = tempList;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching history: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  DateTime? _extractTimestamp(Map<String, dynamic> item) {
    final dynamic val = item['doneAt'] ?? item['date'] ?? item['createdAt'];
    if (val is Timestamp) return val.toDate();
    if (val is String) return DateTime.tryParse(val);
    return null;
  }

  void _openAddHistorySheet(String category) {
    final moto = context.read<MotoProvider>().selectedMoto;
    final int currentKm = (moto?['distance'] as num?)?.toInt() ?? 0;
    final String motoId = (moto?['id'] ?? '').toString();

    if (category == 'เชื้อเพลิง') {
      if (moto == null || motoId.isEmpty) {
        showAppToast(
          context,
          'กรุณาเลือกรถจักรยานยนต์ก่อนบันทึกการเติมน้ำมัน',
          isWarning: true,
        );
        return;
      }
      final brand = (moto['brand'] ?? '').toString().trim();
      final model = (moto['model'] ?? '').toString().trim();
      final plate = formatPlateWithProvince(
        moto['plate'],
        moto['plateProvince'],
      );
      showFuelBottomSheet(
        context,
        currentMileage: currentKm,
        motoId: motoId,
        motoLabel: '$brand $model ($plate)'.trim(),
        onSaved: _fetchHistory,
      );
      return;
    }

    showTickBottomSheet(
      context,
      initialCategory: category,
      currentMileage: currentKm,
      motoId: motoId,
      onSaved: _fetchHistory,
    );
  }

  Future<void> _deleteHistoryItem(Map<String, dynamic> item) async {
    final bool confirm = await showAppDeleteConfirmDialog(
      context,
      title: 'ยืนยันการลบประวัติ',
      message:
          'ต้องการลบรายการ "${item['type'] ?? 'รายการนี้'}" ออกจากบันทึกประวัติใช่หรือไม่?\n\nหมายเหตุ: ใช้ในกรณีที่บันทึกข้อมูลผิดพลาดเท่านั้น เมื่อลบแล้วตัวเลขในหน้ารายงานและสถิติจะถูกคำนวณใหม่ตามทันที',
      confirmLabel: 'ลบประวัติ',
    );

    if (confirm) {
      final docPath = item['docPath'] as String?;
      if (docPath != null && docPath.isNotEmpty) {
        try {
          await FirebaseFirestore.instance.doc(docPath).delete();
          if (mounted) {
            context.read<MotoProvider>().notifyDataChanged();
            showAppToast(context, 'ลบรายการประวัติสำเร็จ');
          }
        } catch (e) {
          if (mounted) {
            showAppToast(context, 'เกิดข้อผิดพลาดในการลบ: $e', isError: true);
          }
        }
      }
    }
  }

  /// แก้ไขประวัติ (ซ่อนไว้ในเมนูจัดการข้อมูลผิดพลาด)
  Future<void> _showEditHistorySheet(
    Map<String, dynamic> item,
    AppColors colors,
  ) async {
    final docPath = item['docPath'] as String?;
    if (docPath == null || docPath.isEmpty) return;

    final formKey = GlobalKey<FormState>();
    final category = (item['category'] ?? 'บริการ').toString();
    final isFuel = category == 'เชื้อเพลิง' || category == 'fuel';
    final isPersonalLicense =
        category == 'เอกสาร' && (item['type'] ?? '').toString() == 'ใบขับขี่';

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime editedDate = _extractTimestamp(item) ?? now;
    if (editedDate.isAfter(now)) editedDate = now;

    final int? initKm = (item['mileage'] as num?)?.toInt();
    final double initCost = (item['cost'] as num?)?.toDouble() ?? 0.0;
    final double? initLiters = (item['liters'] as num?)?.toDouble();

    final mileageCtrl = TextEditingController(
      text: initKm != null && initKm > 0 ? initKm.toString() : '',
    );
    final costCtrl = TextEditingController(
      text: initCost == initCost.roundToDouble()
          ? initCost.toStringAsFixed(0)
          : initCost.toStringAsFixed(2),
    );
    final litersCtrl = TextEditingController(
      text: initLiters != null && initLiters > 0
          ? initLiters.toStringAsFixed(2)
          : '',
    );
    final specCtrl = TextEditingController(
      text: (item['selected_option'] ?? '').toString(),
    );
    final noteCtrl = TextEditingController(
      text: (item['note'] ?? '').toString(),
    );

    bool saving = false;

    void disposeControllers() {
      mileageCtrl.dispose();
      costCtrl.dispose();
      litersCtrl.dispose();
      specCtrl.dispose();
      noteCtrl.dispose();
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // คืนหน่วยความจำ Controller เมื่อ Sheet ถูกถอดออกจากหน้าจอจริงๆ (หลังอนิเมชันปิดและคีย์บอร์ดหุบเสร็จ)
      builder: (ctx) => _DisposeOnUnmount(
        onDispose: disposeControllers,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            return Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.9,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.of(ctx).padding.bottom + 24,
                  ),
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey[300],
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Icon(
                              Icons.edit_note_rounded,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'แก้ไขประวัติ: ${item['type'] ?? ''}',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const Divider(height: 16),

                        const Text(
                          'วันที่ทำรายการ (ไม่เกินวันนี้)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: editedDate.isAfter(today)
                                  ? today
                                  : editedDate,
                              firstDate: DateTime(now.year - 10, 1, 1),
                              lastDate: today,
                            );
                            if (picked != null) {
                              setSheetState(() {
                                editedDate = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  editedDate.hour,
                                  editedDate.minute,
                                );
                              });
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey[100],
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.grey[300]!),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  DateFormat('dd/MM/yyyy').format(editedDate),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 17,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        const Text(
                          'เลขไมล์ขณะทำรายการ (กม.)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: mileageCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: AppInputFormatters.digitsOnly(
                            maxDigits: 6,
                          ),
                          decoration: InputDecoration(
                            hintText: 'เช่น 12500',
                            suffixText: 'กม.',
                            filled: true,
                            fillColor: Colors.grey[100],
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          validator: (v) {
                            final trimmed = (v ?? '').trim();
                            if (trimmed.isEmpty) {
                              return isPersonalLicense
                                  ? null
                                  : 'กรุณากรอกเลขไมล์';
                            }
                            final n = int.tryParse(trimmed);
                            if (n == null || n < 0 || n > 999999) {
                              return 'กรอกตัวเลข 0–999,999 กม.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),

                        const Text(
                          'ค่าใช้จ่าย (บาท)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: costCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: AppInputFormatters.decimal(
                            maxWholeDigits: 6,
                            maxDecimalDigits: 2,
                          ),
                          decoration: InputDecoration(
                            hintText: 'กรอก 0 ได้หากไม่มีค่าใช้จ่าย',
                            suffixText: 'บาท',
                            filled: true,
                            fillColor: Colors.grey[100],
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          validator: (v) {
                            final trimmed = (v ?? '').trim();
                            if (trimmed.isEmpty) {
                              return 'กรุณากรอกค่าใช้จ่าย (กรอก 0 ได้)';
                            }
                            final n = double.tryParse(trimmed);
                            if (n == null || n < 0 || n > 500000) {
                              return 'กรอกจำนวนเงิน 0–500,000 บาท';
                            }
                            return null;
                          },
                        ),

                        if (isFuel) ...[
                          const SizedBox(height: 14),
                          const Text(
                            'ปริมาณน้ำมัน (ลิตร)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: litersCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: AppInputFormatters.decimal(
                              maxWholeDigits: 2,
                              maxDecimalDigits: 2,
                            ),
                            decoration: InputDecoration(
                              hintText: 'เช่น 2.80',
                              suffixText: 'ลิตร',
                              filled: true,
                              fillColor: Colors.grey[100],
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 14),
                          const Text(
                            'สเปค / ยี่ห้ออะไหล่ (ไม่บังคับ)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: specCtrl,
                            inputFormatters: AppInputFormatters.singleLine(
                              maxLength: 80,
                            ),
                            decoration: InputDecoration(
                              hintText: InputHintHelper.specHintForType(
                                item['type']?.toString(),
                              ),
                              filled: true,
                              fillColor: Colors.grey[100],
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),

                        const Text(
                          'บันทึกเพิ่มเติม (ไม่บังคับ)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: noteCtrl,
                          maxLines: 3,
                          maxLength: 300,
                          decoration: InputDecoration(
                            hintText: InputHintHelper.noteHintForType(
                              isDoc: category == 'เอกสาร',
                              rawType: item['type']?.toString(),
                            ),
                            counterText: '',
                            filled: true,
                            fillColor: Colors.grey[100],
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: saving
                                ? null
                                : () async {
                                    if (!formKey.currentState!.validate()) {
                                      return;
                                    }
                                    setSheetState(() => saving = true);
                                    try {
                                      final parsedKm = int.tryParse(
                                        mileageCtrl.text.trim(),
                                      );
                                      final parsedCost =
                                          double.tryParse(
                                            costCtrl.text.trim(),
                                          ) ??
                                          0.0;
                                      final updates = <String, dynamic>{
                                        'doneAt': Timestamp.fromDate(
                                          editedDate,
                                        ),
                                        'date': Timestamp.fromDate(editedDate),
                                        'mileage': parsedKm ?? 0,
                                        'cost': parsedCost,
                                        'note': noteCtrl.text.trim(),
                                        'updatedAt': Timestamp.now(),
                                      };
                                      if (isFuel) {
                                        final l = double.tryParse(
                                          litersCtrl.text.trim(),
                                        );
                                        if (l != null && l > 0) {
                                          updates['liters'] = l;
                                        }
                                      } else {
                                        updates['selected_option'] = specCtrl
                                            .text
                                            .trim();
                                      }

                                      await FirebaseFirestore.instance
                                          .doc(docPath)
                                          .update(updates);

                                      if (mounted) {
                                        context
                                            .read<MotoProvider>()
                                            .notifyDataChanged();
                                        showAppToast(
                                          context,
                                          'แก้ไขข้อมูลประวัติเรียบร้อยแล้ว',
                                        );
                                      }
                                      if (ctx.mounted) Navigator.pop(ctx);
                                    } catch (e) {
                                      setSheetState(() => saving = false);
                                      if (mounted) {
                                        showAppToast(
                                          context,
                                          'แก้ไขไม่สำเร็จ: $e',
                                          isError: true,
                                        );
                                      }
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: saving
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'บันทึกการแก้ไขประวัติ',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.bold,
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
          },
        ),
      ),
    );
  }

  String _formatThaiDate(DateTime? date) {
    if (date == null) return 'ไม่ระบุวันที่';
    final year = (date.year + 543) % 100;
    return '${date.day} ${_thaiMonthsShort[date.month]} $year';
  }

  String _formatMonthYearFull(DateTime date) {
    final year = date.year + 543;
    return '${_thaiMonthsFull[date.month]} $year';
  }

  /// เปิด Dialog เลือกเดือน/ปี แบบสวยงาม
  Future<void> _showMonthYearPickerDialog(AppColors colors) async {
    int pickerYear = _selectedMonth.year;
    int pickerMonth = _selectedMonth.month;

    final result = await showDialog<DateTime>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final thaiYear = pickerYear + 543;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'เลือกเดือนที่ต้องการ',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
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
                        // แถบเปลี่ยนปี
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
                                onPressed: () {
                                  setDialogState(() => pickerYear--);
                                },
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
                                    : () {
                                        setDialogState(() => pickerYear++);
                                      },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        // ตาราง 12 เดือน
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: List.generate(12, (index) {
                            final monthNum = index + 1;
                            final now = DateTime.now();
                            final isFutureMonth =
                                pickerYear > now.year ||
                                (pickerYear == now.year &&
                                    monthNum > now.month);
                            final isSelected =
                                pickerMonth == monthNum &&
                                pickerYear == _selectedMonth.year;

                            // ตรวจสอบว่าเดือนนี้มีรายการข้อมูลอยู่จริงหรือไม่
                            final hasData =
                                !isFutureMonth &&
                                _historyList.any((item) {
                                  final d = _extractTimestamp(item);
                                  return d != null &&
                                      d.year == pickerYear &&
                                      d.month == monthNum;
                                });

                            return InkWell(
                              onTap: isFutureMonth
                                  ? null
                                  : () {
                                      setDialogState(
                                        () => pickerMonth = monthNum,
                                      );
                                      Navigator.pop(
                                        ctx,
                                        DateTime(pickerYear, monthNum, 1),
                                      );
                                    },
                              borderRadius: BorderRadius.circular(10),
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
                                        : (hasData
                                              ? colors.primary.withValues(
                                                  alpha: 0.12,
                                                )
                                              : Colors.grey[100]),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected
                                          ? colors.primary
                                          : (hasData
                                                ? colors.primary.withValues(
                                                    alpha: 0.3,
                                                  )
                                                : Colors.transparent),
                                      width: 1,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _thaiMonthsShort[monthNum],
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          color: isSelected
                                              ? Colors.white
                                              : (hasData
                                                    ? colors.primary
                                                    : Colors.grey[700]),
                                        ),
                                      ),
                                      if (hasData) ...[
                                        const SizedBox(height: 2),
                                        Container(
                                          width: 4,
                                          height: 4,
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
        );
      },
    );

    if (result != null) {
      setState(() {
        _selectedMonth = result;
        _isMonthlyView = true;
      });
    }
  }

  void _previousMonth() {
    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.month == 1
            ? _selectedMonth.year - 1
            : _selectedMonth.year,
        _selectedMonth.month == 1 ? 12 : _selectedMonth.month - 1,
        1,
      );
      _isMonthlyView = true;
    });
  }

  bool get _isCurrentOrFutureMonth {
    final now = DateTime.now();
    return _selectedMonth.year > now.year ||
        (_selectedMonth.year == now.year && _selectedMonth.month >= now.month);
  }

  void _nextMonth() {
    if (_isCurrentOrFutureMonth) return;
    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.month == 12
            ? _selectedMonth.year + 1
            : _selectedMonth.year,
        _selectedMonth.month == 12 ? 1 : _selectedMonth.month + 1,
        1,
      );
      _isMonthlyView = true;
    });
  }

  /// แสดงแผ่นรายละเอียดเมื่อแตะการ์ดประวัติ
  void _showItemDetailSheet(Map<String, dynamic> item, AppColors colors) {
    final type = item['type'] ?? 'ไม่ระบุรายการ';
    final category = (item['category'] ?? 'บริการ').toString();
    final isDoc = category == 'เอกสาร';
    final isFuel = category == 'เชื้อเพลิง' || category == 'fuel';
    final categoryColor = isFuel
        ? kFuelAccentColor
        : (isDoc ? colors.docBadge : colors.serviceBadge);
    final IconData categoryIcon = isFuel
        ? Icons.local_gas_station_rounded
        : (isDoc ? Icons.description_outlined : Icons.construction_outlined);
    final doneDate = _extractTimestamp(item);
    final mileageVal = item['mileage'];
    final costVal = item['cost'];
    final litersVal = (item['liters'] as num?)?.toDouble();
    final pplVal = (item['price_per_liter'] as num?)?.toDouble();
    final deltaKmVal = (item['distance_delta'] as num?)?.toInt();
    final selectedOpt = (item['selected_option'] ?? '').toString().trim();
    final note = (item['note'] ?? '').toString().trim();

    final cost = costVal is num
        ? costVal.toDouble()
        : (costVal != null ? double.tryParse(costVal.toString()) ?? 0.0 : 0.0);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.88,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(ctx).padding.bottom + 24,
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
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Title & Category + เมนูจัดการข้อมูลผิดพลาดแบบซ่อนลึก (⋯)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: categoryColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(categoryIcon, color: categoryColor, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            type,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1E232A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: categoryColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              category,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: categoryColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'จัดการกรณีบันทึกผิดพลาด',
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: Colors.grey[500],
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      onSelected: (action) {
                        Navigator.pop(ctx);
                        if (action == 'edit') {
                          _showEditHistorySheet(item, colors);
                        } else if (action == 'delete') {
                          _deleteHistoryItem(item);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem<String>(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(
                                Icons.edit_note_rounded,
                                size: 19,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'แก้ไขข้อมูลที่บันทึกผิด',
                                  style: TextStyle(fontSize: 13.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem<String>(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                                color: kDestructiveText,
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'ลบประวัติที่บันทึกผิดพลาด',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: kDestructiveText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // ข้อมูลจำเพาะ
                _buildDetailRow(
                  icon: Icons.calendar_today_rounded,
                  label: 'วันที่ทำรายการ',
                  value: doneDate != null
                      ? '${_formatThaiDate(doneDate)} (${DateFormat('HH:mm').format(doneDate)} น.)'
                      : 'ไม่ระบุ',
                ),
                const SizedBox(height: 12),

                _buildDetailRow(
                  icon: Icons.speed_rounded,
                  label: 'เลขไมล์ขณะทำรายการ',
                  value: mileageVal != null
                      ? '${NumberFormat('#,###').format(mileageVal)} กม.'
                      : 'ไม่ระบุ',
                ),
                const SizedBox(height: 12),

                _buildDetailRow(
                  icon: Icons.payments_outlined,
                  label: 'ค่าใช้จ่าย',
                  value: cost > 0
                      ? '฿ ${NumberFormat('#,##0.00').format(cost)}'
                      : 'ฟรี (ไม่มีค่าใช้จ่าย)',
                  valueColor: cost > 0
                      ? const Color(0xFFD97706)
                      : const Color(0xFF16A34A),
                ),

                if (item['parts_cost'] != null ||
                    item['labor_cost'] != null ||
                    item['inspection_cost'] != null) ...[
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.receipt_long_outlined,
                    label: 'แยกประเภทค่าใช้จ่าย',
                    value: [
                      if ((item['parts_cost'] as num?) != null &&
                          (item['parts_cost'] as num) > 0)
                        'ค่าอะไหล่ ฿${NumberFormat('#,##0.##').format(item['parts_cost'])}',
                      if ((item['labor_cost'] as num?) != null &&
                          (item['labor_cost'] as num) > 0)
                        'ค่าแรงช่าง ฿${NumberFormat('#,##0.##').format(item['labor_cost'])}',
                      if ((item['inspection_cost'] as num?) != null &&
                          (item['inspection_cost'] as num) > 0)
                        'ค่าตรวจเช็ค ฿${NumberFormat('#,##0.##').format(item['inspection_cost'])}',
                    ].join(' • '),
                  ),
                ],

                if (isFuel && (litersVal != null || pplVal != null)) ...[
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.water_drop_outlined,
                    label: 'ปริมาณเชื้อเพลิง',
                    value: [
                      if (litersVal != null)
                        '${litersVal.toStringAsFixed(2)} ลิตร',
                      if (pplVal != null) '฿${pplVal.toStringAsFixed(2)}/ลิตร',
                      if (deltaKmVal != null &&
                          litersVal != null &&
                          litersVal > 0 &&
                          deltaKmVal >= 10)
                        '~${(deltaKmVal / litersVal).toStringAsFixed(1)} กม./ลิตร',
                    ].join(' • '),
                    valueColor: kFuelAccentColor,
                  ),
                ] else if (selectedOpt.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.inventory_2_outlined,
                    label: 'สเปค / ยี่ห้ออะไหล่',
                    value: selectedOpt,
                    valueColor: colors.primary,
                  ),
                ],

                if (note.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.notes_rounded,
                    label: 'บันทึกเพิ่มเติม',
                    value: note,
                  ),
                ],

                const SizedBox(height: 24),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // ปุ่มปิดหน้าต่างรายละเอียด (ธีมเดียวกับทั้งแอป)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'ปิด',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 18, color: Colors.grey[500]),
        ),
        const SizedBox(width: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 96, maxWidth: 125),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: Colors.grey[600]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: valueColor ?? const Color(0xFF1E293B),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    // 1. กรองตามเดือน หรือ โหมดข้อมูลรวมก่อน เพื่อให้ตัวเลขบนปุ่มกรองสะท้อนช่วงเวลาที่เลือกอย่างถูกต้อง
    List<Map<String, dynamic>> periodScopedList;
    if (_isMonthlyView) {
      periodScopedList = _historyList.where((item) {
        final d = _extractTimestamp(item);
        if (d == null) return false;
        return d.year == _selectedMonth.year && d.month == _selectedMonth.month;
      }).toList();
    } else {
      periodScopedList = _historyList;
    }

    // 2. กรองตามการค้นหา (ถ้ามี)
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      periodScopedList = periodScopedList.where((item) {
        final type = (item['type'] ?? '').toString().toLowerCase();
        final note = (item['note'] ?? '').toString().toLowerCase();
        final spec = (item['selected_option'] ?? '').toString().toLowerCase();
        final cost = (item['cost'] ?? '').toString();
        return type.contains(q) ||
            note.contains(q) ||
            spec.contains(q) ||
            cost.contains(q);
      }).toList();
    }

    // คำนวณจำนวนรายการตามหมวดของช่วงเวลาที่เลือก
    int docCount = 0;
    int serviceCount = 0;
    int fuelCount = 0;

    for (final item in periodScopedList) {
      final category = (item['category'] ?? '').toString();
      if (category == 'เอกสาร') {
        docCount++;
      } else if (category == 'เชื้อเพลิง' || category == 'fuel') {
        fuelCount++;
      } else if (category == 'บริการ') {
        serviceCount++;
      }
    }

    // 3. กรองตามหมวดที่กดเลือก
    List<Map<String, dynamic>> displayedList = periodScopedList;
    if (_selectedCategoryFilter == 1) {
      displayedList = periodScopedList
          .where((item) => item['category'] == 'เอกสาร')
          .toList();
    } else if (_selectedCategoryFilter == 2) {
      displayedList = periodScopedList
          .where((item) => item['category'] == 'บริการ')
          .toList();
    } else if (_selectedCategoryFilter == 3) {
      displayedList = periodScopedList.where((item) {
        final c = (item['category'] ?? '').toString();
        return c == 'เชื้อเพลิง' || c == 'fuel';
      }).toList();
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
                      onRefresh: _fetchHistory,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                        children: [
                          // 1. ตัวควบคุมสลับมุมมอง: "รายเดือน" vs "ข้อมูลรวมทั้งหมด"
                          _buildViewModeSelector(colors),

                          // 3. แถบเลื่อน/เลือกเดือน (แสดงเฉพาะโหมดรายเดือน)
                          if (_isMonthlyView) _buildMonthNavigationBar(colors),

                          // 4. แถบค้นหา (ถ้ากดเปิด)
                          if (_showSearchBar) _buildSearchBarWidget(colors),

                          // 5. แถบกรองประเภท (ทั้งหมด / น้ำมัน / บริการ / เอกสาร) + ปุ่มค้นหา
                          _buildFilterRow(
                            colors,
                            periodScopedList.length,
                            fuelCount,
                            serviceCount,
                            docCount,
                          ),

                          const SizedBox(height: 6),

                          // 6. รายการประวัติ
                          if (displayedList.isEmpty)
                            _buildEmptyState(colors)
                          else if (!_isMonthlyView)
                            // โหมดข้อมูลรวม: จัดกลุ่มเป็นรายเดือนให้อ่านง่าย
                            _buildGroupedHistoryView(displayedList, colors)
                          else
                            // โหมดรายเดือน: แสดงเรียงตามลำดับเวลาในเดือนนั้น
                            _buildHistoryContainer(displayedList, colors),
                        ],
                      ),
                    ),
            ),
          ),

          // ปุ่ม Floating Action Button (Expandable FAB)
          Positioned.fill(
            child: ExpandableFab(
              menuItems: _menuItems,
              onItemSelected: (index) {
                if (index == 0) {
                  _openAddHistorySheet('เชื้อเพลิง');
                } else if (index == 1) {
                  _openAddHistorySheet('เอกสาร');
                } else {
                  _openAddHistorySheet('บริการ');
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  /// ตัวสลับโหมด: "ดูรายเดือน" vs "ดูข้อมูลรวม"
  Widget _buildViewModeSelector(AppColors colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          // แท็บ: แยกรายเดือน
          Expanded(
            child: InkWell(
              onTap: () {
                if (!_isMonthlyView) {
                  setState(() => _isMonthlyView = true);
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                decoration: BoxDecoration(
                  color: _isMonthlyView ? colors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _isMonthlyView
                      ? [
                          BoxShadow(
                            color: colors.primary.withValues(alpha: 0.25),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.calendar_month_rounded,
                        size: 16,
                        color: _isMonthlyView ? Colors.white : Colors.grey[700],
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'แยกรายเดือน',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _isMonthlyView
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: _isMonthlyView
                              ? Colors.white
                              : Colors.grey[700],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // แท็บ: ดูข้อมูลรวม
          Expanded(
            child: InkWell(
              onTap: () {
                if (_isMonthlyView) {
                  setState(() => _isMonthlyView = false);
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                decoration: BoxDecoration(
                  color: !_isMonthlyView ? colors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: !_isMonthlyView
                      ? [
                          BoxShadow(
                            color: colors.primary.withValues(alpha: 0.25),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.dashboard_rounded,
                        size: 16,
                        color: !_isMonthlyView
                            ? Colors.white
                            : Colors.grey[700],
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'ดูข้อมูลรวมทั้งหมด',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: !_isMonthlyView
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: !_isMonthlyView
                              ? Colors.white
                              : Colors.grey[700],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// แถบควบคุมเดือน: `< [ มีนาคม 2569 ] >`
  Widget _buildMonthNavigationBar(AppColors colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded, size: 28),
            onPressed: _previousMonth,
            tooltip: 'เดือนก่อนหน้า',
          ),
          Flexible(
            child: InkWell(
              onTap: () => _showMonthYearPickerDialog(colors),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 16,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatMonthYearFull(_selectedMonth),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 20,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded, size: 28),
            onPressed: _isCurrentOrFutureMonth ? null : _nextMonth,
            tooltip: 'เดือนถัดไป',
          ),
        ],
      ),
    );
  }

  /// แถบค้นหาข้อความ
  Widget _buildSearchBarWidget(AppColors colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: _searchCtrl,
        autofocus: true,
        decoration: InputDecoration(
          hintText: 'ค้นหาชื่อรายการ, อะไหล่, รายละเอียด...',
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
        onChanged: (val) {
          setState(() => _searchQuery = val);
        },
      ),
    );
  }

  /// แถวตัวกรองประเภทรายการ + ปุ่มเปิด/ปิดการค้นหา
  Widget _buildFilterRow(
    AppColors colors,
    int totalCount,
    int fuelCount,
    int serviceCount,
    int docCount,
  ) {
    final filters = [
      {'title': 'ทั้งหมด', 'count': totalCount, 'filter': 0},
      {'title': 'น้ำมัน', 'count': fuelCount, 'filter': 3},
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
                padding: const EdgeInsets.only(right: 5),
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
                            fontSize: 11.5,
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

          // ปุ่มไอคอนค้นหา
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

  /// แสดงผลแบบจัดกลุ่มรายเดือน (เมื่อเลือกโหมด "ดูข้อมูลรวมทั้งหมด")
  Widget _buildGroupedHistoryView(
    List<Map<String, dynamic>> list,
    AppColors colors,
  ) {
    // จัดกลุ่มตามเดือน
    final Map<String, List<Map<String, dynamic>>> groups = {};
    for (var item in list) {
      final d = _extractTimestamp(item);
      final key = d != null ? '${d.year}-${d.month}' : 'unknown';
      groups.putIfAbsent(key, () => []).add(item);
    }

    return Column(
      children: groups.entries.map((entry) {
        final groupItems = entry.value;
        final firstDate = _extractTimestamp(groupItems.first);

        // คำนวณยอดเงินของเดือนนั้น
        double monthSum = 0;
        for (var it in groupItems) {
          final c = it['cost'];
          if (c is num) monthSum += c.toDouble();
        }

        final groupTitle = firstDate != null
            ? _formatMonthYearFull(firstDate)
            : 'รายการไม่ระบุวันที่';

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // หัวข้อกลุ่มเดือน
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_open_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      groupTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD97706).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'รวม ฿${NumberFormat('#,##0').format(monthSum)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFD97706),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // การ์ดรวมของเดือนนั้น
              _buildHistoryContainer(groupItems, colors),
            ],
          ),
        );
      }).toList(),
    );
  }

  /// คอนเทนเนอร์รวมการ์ดประวัติ
  Widget _buildHistoryContainer(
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
          final isLast = (i == list.length - 1);
          return _buildHistoryRow(list[i], colors, isLast: isLast);
        }),
      ),
    );
  }

  Widget _buildHistoryRow(
    Map<String, dynamic> item,
    AppColors colors, {
    required bool isLast,
  }) {
    final type = item['type'] ?? 'ไม่ระบุรายการ';
    final category = (item['category'] ?? 'บริการ').toString();
    final isDoc = category == 'เอกสาร';
    final isFuel = category == 'เชื้อเพลิง' || category == 'fuel';
    final categoryColor = isFuel
        ? kFuelAccentColor
        : (isDoc ? colors.docBadge : colors.serviceBadge);
    final IconData categoryIcon = isFuel
        ? Icons.local_gas_station_rounded
        : (isDoc ? Icons.description_outlined : Icons.construction_outlined);

    final DateTime? doneDate = _extractTimestamp(item);
    final dynamic mileageVal = item['mileage'];
    final dynamic costVal = item['cost'];
    final String selectedOpt = (item['selected_option'] ?? '')
        .toString()
        .trim();
    final String note = (item['note'] ?? '').toString().trim();

    final cost = costVal is num
        ? costVal.toDouble()
        : (costVal != null ? double.tryParse(costVal.toString()) ?? 0.0 : 0.0);

    return InkWell(
      onTap: () => _showItemDetailSheet(item, colors),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Icon Badge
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

                // Title & Category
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
                      const SizedBox(height: 4),

                      // วันที่ & เลขไมล์ (แสดงครบทุกตัวอักษร)
                      Wrap(
                        spacing: 8,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 12,
                                color: Colors.grey[600],
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _formatThaiDate(doneDate),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                          if (mileageVal != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.speed_rounded,
                                  size: 12,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${NumberFormat('#,###').format(mileageVal)} กม.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                // Cost (ตัดปุ่มถังขยะออกจากแถวรายการประวัติ เพื่อป้องกันการเผลอกดลบ Log)
                Text(
                  cost > 0
                      ? '฿ ${NumberFormat('#,##0.00').format(cost)}'
                      : 'ฟรี',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: cost > 0
                        ? const Color(0xFF1E293B)
                        : const Color(0xFF16A34A),
                  ),
                ),
              ],
            ),

            // สเปค / ยี่ห้ออะไหล่ที่ใช้ (แสดงครบทั้งหมดโดยไม่ตัดคำ)
            if (selectedOpt.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: (isFuel ? kFuelAccentColor : colors.primary)
                      .withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: (isFuel ? kFuelAccentColor : colors.primary)
                        .withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(
                        isFuel
                            ? Icons.local_gas_station_outlined
                            : Icons.inventory_2_outlined,
                        size: 13,
                        color: isFuel ? kFuelAccentColor : colors.primary,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        selectedOpt,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isFuel ? kFuelAccentColor : colors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // รายละเอียด / โน้ต (แสดงครบทั้งหมด)
            if (note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(
                        Icons.notes_rounded,
                        size: 14,
                        color: Colors.grey[600],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        note,
                        style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// สถานะไม่มีข้อมูล (Empty State) ที่ปรับแต่งตามเงื่อนไขที่เลือก
  Widget _buildEmptyState(AppColors colors) {
    final bool isSearching = _searchQuery.trim().isNotEmpty;
    final String currentMonthText = _formatMonthYearFull(_selectedMonth);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 36),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // วงแหวนคู่สองชั้นไล่เฉดสีรอบโลโก้เหมือนหน้าอื่นๆ (AppEmptyStateCard)
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.primary.withValues(alpha: 0.06),
            ),
            alignment: Alignment.center,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    colors.primary.withValues(alpha: 0.18),
                    colors.primary.withValues(alpha: 0.08),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Icon(
                isSearching ? Icons.search_off_rounded : Icons.history_rounded,
                size: 34,
                color: colors.primary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            isSearching
                ? 'ไม่พบข้อมูลที่ตรงกับคำค้น'
                : (_isMonthlyView
                      ? 'ไม่มีประวัติในเดือน $currentMonthText'
                      : 'ยังไม่มีประวัติการทำรายการ'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E232A),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isSearching
                ? 'ลองตรวจสอบคำสะกด หรือล้างคำค้นหาเพื่อดูข้อมูลทั้งหมด'
                : (_isMonthlyView
                      ? 'คุณสามารถสลับไปดู "ข้อมูลรวมทั้งหมด" หรือเลือกเดือนอื่นที่มีรายการได้'
                      : 'เมื่อคุณกดเครื่องหมายถูก (✓) จากรายการในหน้าแรก หรือกดปุ่ม + ด้านล่าง ข้อมูลจะปรากฏที่นี่'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey[600],
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          if (isSearching)
            OutlinedButton.icon(
              onPressed: () {
                _searchCtrl.clear();
                setState(() => _searchQuery = '');
              },
              icon: const Icon(Icons.clear_rounded, size: 18),
              label: const Text('ล้างการค้นหา'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.primary,
                side: BorderSide(color: colors.primary.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
          else if (_isMonthlyView)
            OutlinedButton.icon(
              onPressed: () {
                setState(() => _isMonthlyView = false);
              },
              icon: const Icon(Icons.dashboard_rounded, size: 18),
              label: const Text('ดูข้อมูลรวมทั้งหมด'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.primary,
                side: BorderSide(color: colors.primary.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
          else
            ElevatedButton.icon(
              onPressed: () => _openAddHistorySheet('บริการ'),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('บันทึกประวัติแรก'),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// เรียก [onDispose] เมื่อ Widget ถูกถอดออกจาก Tree จริง (หลังอนิเมชันปิด Bottom Sheet จบ)
/// ป้องกันการใช้ TextEditingController หลังถูก dispose ระหว่างอนิเมชันปิด/คีย์บอร์ดหุบ
class _DisposeOnUnmount extends StatefulWidget {
  final VoidCallback onDispose;
  final Widget child;

  const _DisposeOnUnmount({required this.onDispose, required this.child});

  @override
  State<_DisposeOnUnmount> createState() => _DisposeOnUnmountState();
}

class _DisposeOnUnmountState extends State<_DisposeOnUnmount> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
