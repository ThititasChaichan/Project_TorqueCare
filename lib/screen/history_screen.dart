import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'fuel_bottom_sheet.dart';
import 'history_ui.dart';
import 'tick_bottom_sheet.dart';
import 'uiverse_loader.dart';
import 'widget.dart';

// =============================================================================
// history.dart — logic (HistoryController) + หน้าจอหลัก (HistoryScreen)
// ส่วนหน้าตา/widget ทั้งหมดอยู่ที่ history_ui.dart
// =============================================================================


/// ผลลัพธ์ที่กรองแล้วสำหรับให้ UI นำไปแสดง
class HistoryViewData {
  final List<Map<String, dynamic>> periodScoped;
  final List<Map<String, dynamic>> displayed;
  final int docCount;
  final int serviceCount;
  final int fuelCount;

  const HistoryViewData({
    required this.periodScoped,
    required this.displayed,
    required this.docCount,
    required this.serviceCount,
    required this.fuelCount,
  });
}

/// Logic ทั้งหมดของหน้าประวัติ (ดึงข้อมูล, ลบ, กรอง, ค้นหา, เลื่อนเดือน)
/// ไม่มี Widget/BuildContext อยู่ในไฟล์นี้
class HistoryController extends ChangeNotifier {
  List<Map<String, dynamic>> historyList = [];
  bool isLoading = true;

  /// true = ดูแยกรายเดือน, false = ดูข้อมูลรวมทั้งหมด
  bool isMonthlyView = true;

  /// เดือนที่เลือกสำหรับโหมดรายเดือน
  DateTime selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);

  /// 0 = ทั้งหมด, 1 = เอกสาร, 2 = บริการ, 3 = เชื้อเพลิง
  int selectedCategoryFilter = 0;

  final TextEditingController searchCtrl = TextEditingController();
  String searchQuery = '';
  bool showSearchBar = false;

  int _fetchSeq = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    searchCtrl.dispose();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // ดึงข้อมูล
  // ---------------------------------------------------------------------------
  Future<void> fetchHistory({String? motoId}) async {
    final int seq = ++_fetchSeq;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (seq == _fetchSeq) {
        isLoading = false;
        _notify();
      }
      return;
    }

    isLoading = true;
    historyList = [];
    _notify();

    final List<Map<String, dynamic>> tempList = [];

    try {
      // 1. ประวัติเฉพาะของรถคันที่เลือก
      if (motoId != null && motoId.isNotEmpty) {
        final snap = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(motoId)
            .collection('history')
            .get();

        for (final doc in snap.docs) {
          final data = doc.data();
          data['id'] = doc.id;
          data['docPath'] = doc.reference.path;
          tempList.add(data);
        }
      }

      // 2. ประวัติระดับผู้ใช้ (เฉพาะใบขับขี่ หรือที่ผูกกับ motoId คันนี้)
      final userSnap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('history')
          .get();

      if (_disposed || seq != _fetchSeq) return;

      for (final doc in userSnap.docs) {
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

      // เรียงจากล่าสุดไปอดีต
      tempList.sort((a, b) {
        final tA = extractTimestamp(a);
        final tB = extractTimestamp(b);
        if (tA == null && tB == null) return 0;
        if (tA == null) return 1;
        if (tB == null) return -1;
        return tB.compareTo(tA);
      });

      if (seq == _fetchSeq) {
        historyList = tempList;
        isLoading = false;

        // ถ้าเดือนที่เลือกไม่มีข้อมูล ให้สลับไปเดือนล่าสุดที่มีข้อมูล
        if (tempList.isNotEmpty) {
          final latestDate = extractTimestamp(tempList.first);
          if (latestDate != null) {
            final hasCurrentSelected = tempList.any((item) {
              final d = extractTimestamp(item);
              return d != null &&
                  d.year == selectedMonth.year &&
                  d.month == selectedMonth.month;
            });
            if (!hasCurrentSelected) {
              selectedMonth = DateTime(latestDate.year, latestDate.month, 1);
            }
          }
        }
        _notify();
      }
    } catch (e) {
      debugPrint('Error fetching history: $e');
      isLoading = false;
      _notify();
    }
  }

  // ---------------------------------------------------------------------------
  // ลบ  (คืนค่า null เมื่อสำเร็จ, คืนข้อความ error เมื่อล้มเหลว)
  // ---------------------------------------------------------------------------
  Future<String?> deleteItem(Map<String, dynamic> item, {String? motoId}) async {
    final docPath = item['docPath'] as String?;
    if (docPath == null || docPath.isEmpty) return null;
    try {
      await FirebaseFirestore.instance.doc(docPath).delete();
      fetchHistory(motoId: motoId);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // ---------------------------------------------------------------------------
  // ตัวกรอง / มุมมอง
  // ---------------------------------------------------------------------------
  void setMonthlyView(bool value) {
    if (isMonthlyView == value) return;
    isMonthlyView = value;
    _notify();
  }

  void selectMonth(DateTime month) {
    selectedMonth = DateTime(month.year, month.month, 1);
    isMonthlyView = true;
    _notify();
  }

  void previousMonth() => selectMonth(
    DateTime(
      selectedMonth.month == 1 ? selectedMonth.year - 1 : selectedMonth.year,
      selectedMonth.month == 1 ? 12 : selectedMonth.month - 1,
      1,
    ),
  );

  void nextMonth() => selectMonth(
    DateTime(
      selectedMonth.month == 12 ? selectedMonth.year + 1 : selectedMonth.year,
      selectedMonth.month == 12 ? 1 : selectedMonth.month + 1,
      1,
    ),
  );

  void setCategoryFilter(int value) {
    selectedCategoryFilter = value;
    _notify();
  }

  void setSearchQuery(String value) {
    searchQuery = value;
    _notify();
  }

  void clearSearch() {
    searchCtrl.clear();
    searchQuery = '';
    _notify();
  }

  void toggleSearchBar() {
    showSearchBar = !showSearchBar;
    if (!showSearchBar) {
      searchCtrl.clear();
      searchQuery = '';
    }
    _notify();
  }

  bool get isSearching => searchQuery.trim().isNotEmpty;

  /// เดือนที่มีข้อมูลจริงทั้งหมด (ใหม่ → เก่า)
  List<DateTime> get availableMonths {
    final Map<String, DateTime> map = {};
    for (final item in historyList) {
      final d = extractTimestamp(item);
      if (d != null) {
        map.putIfAbsent('${d.year}-${d.month}', () => DateTime(d.year, d.month, 1));
      }
    }
    return map.values.toList()..sort((a, b) => b.compareTo(a));
  }

  int countInMonth(DateTime m) => historyList.where((item) {
    final d = extractTimestamp(item);
    return d != null && d.year == m.year && d.month == m.month;
  }).length;

  /// คำนวณรายการที่จะแสดงตามเดือน → ค้นหา → หมวดหมู่
  HistoryViewData compute() {
    List<Map<String, dynamic>> scoped;
    if (isMonthlyView) {
      scoped = historyList.where((item) {
        final d = extractTimestamp(item);
        return d != null &&
            d.year == selectedMonth.year &&
            d.month == selectedMonth.month;
      }).toList();
    } else {
      scoped = historyList;
    }

    if (isSearching) {
      final q = searchQuery.trim().toLowerCase();
      scoped = scoped.where((item) {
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

    int doc = 0, service = 0, fuel = 0;
    for (final item in scoped) {
      final category = (item['category'] ?? '').toString();
      if (category == 'เอกสาร') {
        doc++;
      } else if (isFuelCategory(category)) {
        fuel++;
      } else if (category == 'บริการ') {
        service++;
      }
    }

    List<Map<String, dynamic>> displayed = scoped;
    switch (selectedCategoryFilter) {
      case 1:
        displayed = scoped.where((i) => i['category'] == 'เอกสาร').toList();
        break;
      case 2:
        displayed = scoped.where((i) => i['category'] == 'บริการ').toList();
        break;
      case 3:
        displayed = scoped
            .where((i) => isFuelCategory((i['category'] ?? '').toString()))
            .toList();
        break;
    }

    return HistoryViewData(
      periodScoped: scoped,
      displayed: displayed,
      docCount: doc,
      serviceCount: service,
      fuelCount: fuel,
    );
  }
}


/// หน้าประวัติ — history.dart ทำหน้าที่ประกอบ UI + เชื่อม Provider/Controller เท่านั้น
/// Logic อยู่ที่ [HistoryController], ตัวช่วยจัดรูปแบบอยู่ที่ history_formatters.dart,
/// Widget ย่อยอยู่ที่ history_widgets.dart
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final HistoryController _controller = HistoryController();
  String? _lastMotoId;
  bool _initialized = false;

  final List<Map<String, dynamic>> _menuItems = const [
    {
      "icon": Icons.local_gas_station_rounded,
      "text": "บันทึกเติมน้ำมัน",
      "color": kFuelAccentColor,
    },
    {"icon": Icons.description_rounded, "text": "บันทึกประวัติเอกสาร"},
    {"icon": Icons.construction_rounded, "text": "บันทึกประวัติงานบริการ"},
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motoId = context
        .watch<MotoProvider>()
        .selectedMoto?['id']
        ?.toString();
    if (!_initialized || motoId != _lastMotoId) {
      _initialized = true;
      _lastMotoId = motoId;
      _controller.fetchHistory(motoId: motoId);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// รีเฟรชโดยใช้รถคันที่เลือกอยู่ ณ ปัจจุบัน
  Future<void> _refresh() {
    final id = context.read<MotoProvider>().selectedMoto?['id']?.toString();
    return _controller.fetchHistory(motoId: id);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openAddHistorySheet(String category) {
    final moto = context.read<MotoProvider>().selectedMoto;
    final int currentKm = (moto?['distance'] as num?)?.toInt() ?? 0;
    final String motoId = (moto?['id'] ?? '').toString();

    if (category == 'เชื้อเพลิง') {
      if (moto == null || motoId.isEmpty) {
        _showSnack('กรุณาเลือกรถจักรยานยนต์ก่อนบันทึกการเติมน้ำมัน');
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
        onSaved: _refresh,
      );
      return;
    }

    showTickBottomSheet(
      context,
      initialCategory: category,
      currentMileage: currentKm,
      motoId: motoId,
      onSaved: _refresh,
    );
  }

  Future<void> _deleteHistoryItem(Map<String, dynamic> item) async {
    final confirmed = await showConfirmDeleteDialog(context, item);
    if (!confirmed || !mounted) return;

    final motoId = context.read<MotoProvider>().selectedMoto?['id']?.toString();
    final error = await _controller.deleteItem(item, motoId: motoId);
    if (error == null) {
      _showSnack('ลบรายการประวัติสำเร็จ');
    } else {
      _showSnack('เกิดข้อผิดพลาดในการลบ: $error');
    }
  }

  void _showItemDetail(Map<String, dynamic> item, AppColors colors) {
    showHistoryItemDetailSheet(
      context,
      item: item,
      colors: colors,
      onDelete: () => _deleteHistoryItem(item),
    );
  }

  Future<void> _pickMonth(AppColors colors) async {
    final result = await showMonthYearPickerDialog(
      context,
      colors: colors,
      selectedMonth: _controller.selectedMonth,
      historyList: _controller.historyList,
    );
    if (result != null) _controller.selectMonth(result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => _buildBody(colors),
            ),
          ),

          // Expandable FAB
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

  Widget _buildBody(AppColors colors) {
    final c = _controller;
    if (c.isLoading) return Center(child: UiverseLoader());

    final data = c.compute();

    return RefreshIndicator(
      color: colors.primary,
      backgroundColor: colors.surface,
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          HistoryViewModeSelector(
            colors: colors,
            isMonthlyView: c.isMonthlyView,
            onChanged: c.setMonthlyView,
          ),

          // แถบเลือกเดือน (ปิดไว้เหมือนเดิม — เปิดใช้งานโดยเอา comment ออก)
          /*if (c.isMonthlyView) ...[
            HistoryMonthNavigationBar(
              colors: colors,
              selectedMonth: c.selectedMonth,
              onPrevious: c.previousMonth,
              onNext: c.nextMonth,
              onPick: () => _pickMonth(colors),
            ),
            if (c.availableMonths.isNotEmpty)
              HistoryQuickMonthChips(
                colors: colors,
                months: c.availableMonths,
                selectedMonth: c.selectedMonth,
                countOf: c.countInMonth,
                onSelected: c.selectMonth,
              ),
          ],*/

          if (c.showSearchBar)
            HistorySearchBar(
              colors: colors,
              controller: c.searchCtrl,
              query: c.searchQuery,
              onChanged: c.setSearchQuery,
              onClear: c.clearSearch,
            ),

          HistoryFilterRow(
            colors: colors,
            totalCount: data.periodScoped.length,
            fuelCount: data.fuelCount,
            serviceCount: data.serviceCount,
            docCount: data.docCount,
            selectedFilter: c.selectedCategoryFilter,
            showSearchBar: c.showSearchBar,
            onFilterChanged: c.setCategoryFilter,
            onToggleSearch: c.toggleSearchBar,
          ),

          const SizedBox(height: 6),

          if (data.displayed.isEmpty)
            HistoryEmptyState(
              colors: colors,
              isSearching: c.isSearching,
              isMonthlyView: c.isMonthlyView,
              selectedMonth: c.selectedMonth,
              onClearSearch: c.clearSearch,
              onShowAll: () => c.setMonthlyView(false),
              onAddFirst: () => _openAddHistorySheet('บริการ'),
            )
          else if (!c.isMonthlyView)
            HistoryGroupedView(
              list: data.displayed,
              colors: colors,
              onTapItem: (item) => _showItemDetail(item, colors),
              onDeleteItem: _deleteHistoryItem,
            )
          else
            HistoryListCard(
              list: data.displayed,
              colors: colors,
              onTapItem: (item) => _showItemDetail(item, colors),
              onDeleteItem: _deleteHistoryItem,
            ),
        ],
      ),
    );
  }
}
