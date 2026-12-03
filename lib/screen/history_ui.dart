import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import 'fuel_bottom_sheet.dart';
import 'widget.dart';

// =============================================================================
// history_ui.dart — ส่วนที่เป็น UI ล้วนๆ: ตัวช่วยจัดรูปแบบ + widget + dialog
// =============================================================================


/// ตัวช่วยจัดรูปแบบวันที่ภาษาไทย (ไม่ผูกกับ UI/State)
class ThaiDate {
  static const List<String> monthsShort = [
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

  static const List<String> monthsFull = [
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

  static String format(DateTime? date) {
    if (date == null) return 'ไม่ระบุวันที่';
    final year = (date.year + 543) % 100;
    return '${date.day} ${monthsShort[date.month]} $year';
  }

  static String monthYearFull(DateTime date) =>
      '${monthsFull[date.month]} ${date.year + 543}';

  static String monthYearShort(DateTime date) =>
      '${monthsShort[date.month]} ${(date.year + 543) % 100}';
}

/// ดึงวันที่จากรายการประวัติ
DateTime? extractTimestamp(Map<String, dynamic> item) {
  final dynamic val = item['doneAt'] ?? item['date'] ?? item['createdAt'];
  if (val is Timestamp) return val.toDate();
  if (val is String) return DateTime.tryParse(val);
  return null;
}

/// แปลงค่าใช้จ่ายให้เป็น double เสมอ
double parseCost(dynamic costVal) {
  if (costVal is num) return costVal.toDouble();
  if (costVal != null) return double.tryParse(costVal.toString()) ?? 0.0;
  return 0.0;
}

bool isFuelCategory(String category) =>
    category == 'เชื้อเพลิง' || category == 'fuel';

/// สี + ไอคอนของแต่ละหมวดหมู่ (ใช้ร่วมกันทั้งแถวรายการและหน้ารายละเอียด)
class HistoryCategoryStyle {
  final String category;
  final Color color;
  final IconData icon;
  final bool isFuel;
  final bool isDoc;

  const HistoryCategoryStyle._({
    required this.category,
    required this.color,
    required this.icon,
    required this.isFuel,
    required this.isDoc,
  });

  factory HistoryCategoryStyle.of(
    Map<String, dynamic> item,
    AppColors colors,
  ) {
    final category = (item['category'] ?? 'บริการ').toString();
    final isDoc = category == 'เอกสาร';
    final isFuel = isFuelCategory(category);
    return HistoryCategoryStyle._(
      category: category,
      isDoc: isDoc,
      isFuel: isFuel,
      color: isFuel
          ? kFuelAccentColor
          : (isDoc ? colors.docBadge : colors.serviceBadge),
      icon: isFuel
          ? Icons.local_gas_station_rounded
          : (isDoc ? Icons.description_outlined : Icons.construction_outlined),
    );
  }
}


// =============================================================================
// Dialogs / Bottom sheets
// =============================================================================

/// Dialog ยืนยันการลบ (คืน true เมื่อกดลบ)
Future<bool> showConfirmDeleteDialog(
  BuildContext context,
  Map<String, dynamic> item,
) async {
  final bool? confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('ยืนยันการลบประวัติ'),
      content: Text(
        'ต้องการลบรายการ "${item['type'] ?? 'รายการนี้'}" ออกจากประวัติใช่หรือไม่?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('ยกเลิก'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: const Text('ลบ'),
        ),
      ],
    ),
  );
  return confirm == true;
}

/// Dialog เลือกเดือน/ปี (คืน DateTime วันที่ 1 ของเดือนที่เลือก หรือ null)
Future<DateTime?> showMonthYearPickerDialog(
  BuildContext context, {
  required AppColors colors,
  required DateTime selectedMonth,
  required List<Map<String, dynamic>> historyList,
}) {
  int pickerYear = selectedMonth.year;
  int pickerMonth = selectedMonth.month;

  return showDialog<DateTime>(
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'เลือกเดือนที่ต้องการ',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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

                // ตาราง 12 เดือน
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(12, (index) {
                    final monthNum = index + 1;
                    final isSelected =
                        pickerMonth == monthNum &&
                        pickerYear == selectedMonth.year;

                    final hasData = historyList.any((item) {
                      final d = extractTimestamp(item);
                      return d != null &&
                          d.year == pickerYear &&
                          d.month == monthNum;
                    });

                    return InkWell(
                      onTap: () {
                        setDialogState(() => pickerMonth = monthNum);
                        Navigator.pop(ctx, DateTime(pickerYear, monthNum, 1));
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 64,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colors.primary
                              : (hasData
                                    ? colors.primary.withValues(alpha: 0.12)
                                    : Colors.grey[100]),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? colors.primary
                                : (hasData
                                      ? colors.primary.withValues(alpha: 0.3)
                                      : Colors.transparent),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              ThaiDate.monthsShort[monthNum],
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
                    );
                  }),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// แผ่นรายละเอียดเมื่อแตะการ์ดประวัติ
void showHistoryItemDetailSheet(
  BuildContext context, {
  required Map<String, dynamic> item,
  required AppColors colors,
  required VoidCallback onDelete,
}) {
  final type = item['type'] ?? 'ไม่ระบุรายการ';
  final style = HistoryCategoryStyle.of(item, colors);
  final doneDate = extractTimestamp(item);
  final mileageVal = item['mileage'];
  final litersVal = (item['liters'] as num?)?.toDouble();
  final pplVal = (item['price_per_liter'] as num?)?.toDouble();
  final deltaKmVal = (item['distance_delta'] as num?)?.toInt();
  final selectedOpt = (item['selected_option'] ?? '').toString().trim();
  final note = (item['note'] ?? '').toString().trim();
  final cost = parseCost(item['cost']);

  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      return Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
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

            // Title & Category
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: style.color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(style.icon, color: style.color, size: 24),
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
                          color: style.color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          style.category,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: style.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(height: 1),
            const SizedBox(height: 16),

            DetailRow(
              icon: Icons.calendar_today_rounded,
              label: 'วันที่ทำรายการ',
              value: doneDate != null
                  ? '${ThaiDate.format(doneDate)} (${DateFormat('HH:mm').format(doneDate)} น.)'
                  : 'ไม่ระบุ',
            ),
            const SizedBox(height: 12),

            DetailRow(
              icon: Icons.speed_rounded,
              label: 'เลขไมล์ขณะทำรายการ',
              value: mileageVal != null
                  ? '${NumberFormat('#,###').format(mileageVal)} กม.'
                  : 'ไม่ระบุ',
            ),
            const SizedBox(height: 12),

            DetailRow(
              icon: Icons.payments_outlined,
              label: 'ค่าใช้จ่าย',
              value: cost > 0
                  ? '฿ ${NumberFormat('#,##0.00').format(cost)}'
                  : 'ฟรี (ไม่มีค่าใช้จ่าย)',
              valueColor: cost > 0
                  ? const Color(0xFFD97706)
                  : const Color(0xFF16A34A),
            ),

            if (style.isFuel && (litersVal != null || pplVal != null)) ...[
              const SizedBox(height: 12),
              DetailRow(
                icon: Icons.water_drop_outlined,
                label: 'ปริมาณเชื้อเพลิง',
                value: [
                  if (litersVal != null) '${litersVal.toStringAsFixed(2)} ลิตร',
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
              DetailRow(
                icon: Icons.inventory_2_outlined,
                label: 'สเปค / ยี่ห้ออะไหล่',
                value: selectedOpt,
                valueColor: colors.primary,
              ),
            ],

            if (note.isNotEmpty) ...[
              const SizedBox(height: 12),
              DetailRow(
                icon: Icons.notes_rounded,
                label: 'บันทึกเพิ่มเติม',
                value: note,
              ),
            ],

            const SizedBox(height: 24),
            const Divider(height: 1),
            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  onDelete();
                },
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.red,
                ),
                label: const Text(
                  'ลบรายการนี้ออกจากประวัติ',
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFFECACA)),
                  backgroundColor: const Color(0xFFFEF2F2),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

// =============================================================================
// Widgets
// =============================================================================

class DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  const DetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey[500]),
        const SizedBox(width: 10),
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: Colors.grey[600]),
          ),
        ),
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
}

/// ตัวสลับโหมด: "แยกรายเดือน" vs "ดูข้อมูลรวมทั้งหมด"
class HistoryViewModeSelector extends StatelessWidget {
  final AppColors colors;
  final bool isMonthlyView;
  final ValueChanged<bool> onChanged;

  const HistoryViewModeSelector({
    super.key,
    required this.colors,
    required this.isMonthlyView,
    required this.onChanged,
  });

  Widget _tab({
    required bool selected,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? colors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : Colors.grey[700],
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? Colors.white : Colors.grey[700],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
          _tab(
            selected: isMonthlyView,
            icon: Icons.calendar_month_rounded,
            label: 'แยกรายเดือน',
            onTap: () => onChanged(true),
          ),
          _tab(
            selected: !isMonthlyView,
            icon: Icons.dashboard_rounded,
            label: 'ดูข้อมูลรวมทั้งหมด',
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

/// แถบควบคุมเดือน: `< [ มีนาคม 2569 ] >`
class HistoryMonthNavigationBar extends StatelessWidget {
  final AppColors colors;
  final DateTime selectedMonth;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPick;

  const HistoryMonthNavigationBar({
    super.key,
    required this.colors,
    required this.selectedMonth,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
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
            onPressed: onPrevious,
            tooltip: 'เดือนก่อนหน้า',
          ),
          InkWell(
            onTap: onPick,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                    ThaiDate.monthYearFull(selectedMonth),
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
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded, size: 28),
            onPressed: onNext,
            tooltip: 'เดือนถัดไป',
          ),
        ],
      ),
    );
  }
}

/// Quick Month Chips สำหรับกระโดดไปเดือนที่มีข้อมูล
class HistoryQuickMonthChips extends StatelessWidget {
  final AppColors colors;
  final List<DateTime> months;
  final DateTime selectedMonth;
  final int Function(DateTime month) countOf;
  final ValueChanged<DateTime> onSelected;

  const HistoryQuickMonthChips({
    super.key,
    required this.colors,
    required this.months,
    required this.selectedMonth,
    required this.countOf,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: months.length,
        itemBuilder: (context, index) {
          final m = months[index];
          final isSelected =
              m.year == selectedMonth.year && m.month == selectedMonth.month;

          return Padding(
            padding: EdgeInsets.only(
              left: index == 0 ? 0 : 6,
              right: index == months.length - 1 ? 0 : 6,
            ),
            child: InkWell(
              onTap: () => onSelected(m),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? colors.primary : colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected
                        ? colors.primary
                        : Colors.grey.withValues(alpha: 0.2),
                  ),
                ),
                child: Center(
                  child: Text(
                    '${ThaiDate.monthYearShort(m)} (${countOf(m)})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected ? Colors.white : Colors.grey[700],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// แถบค้นหาข้อความ
class HistorySearchBar extends StatelessWidget {
  final AppColors colors;
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const HistorySearchBar({
    super.key,
    required this.colors,
    required this.controller,
    required this.query,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: 'ค้นหาชื่อรายการ, อะไหล่, รายละเอียด...',
          hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 18),
                  onPressed: onClear,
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
        onChanged: onChanged,
      ),
    );
  }
}

/// แถวตัวกรองประเภทรายการ + ปุ่มเปิด/ปิดการค้นหา
class HistoryFilterRow extends StatelessWidget {
  final AppColors colors;
  final int totalCount;
  final int fuelCount;
  final int serviceCount;
  final int docCount;
  final int selectedFilter;
  final bool showSearchBar;
  final ValueChanged<int> onFilterChanged;
  final VoidCallback onToggleSearch;

  const HistoryFilterRow({
    super.key,
    required this.colors,
    required this.totalCount,
    required this.fuelCount,
    required this.serviceCount,
    required this.docCount,
    required this.selectedFilter,
    required this.showSearchBar,
    required this.onFilterChanged,
    required this.onToggleSearch,
  });

  @override
  Widget build(BuildContext context) {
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
            final isSelected = selectedFilter == filterVal;

            return Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onFilterChanged(filterVal),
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
            onTap: onToggleSearch,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: showSearchBar ? colors.primary : colors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: showSearchBar
                      ? colors.primary
                      : Colors.grey.withValues(alpha: 0.2),
                ),
              ),
              child: Icon(
                showSearchBar ? Icons.close_rounded : Icons.search_rounded,
                size: 18,
                color: showSearchBar ? Colors.white : Colors.grey[700],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// แสดงผลแบบจัดกลุ่มรายเดือน (โหมด "ดูข้อมูลรวมทั้งหมด")
class HistoryGroupedView extends StatelessWidget {
  final List<Map<String, dynamic>> list;
  final AppColors colors;
  final ValueChanged<Map<String, dynamic>> onTapItem;
  final ValueChanged<Map<String, dynamic>> onDeleteItem;

  const HistoryGroupedView({
    super.key,
    required this.list,
    required this.colors,
    required this.onTapItem,
    required this.onDeleteItem,
  });

  @override
  Widget build(BuildContext context) {
    final Map<String, List<Map<String, dynamic>>> groups = {};
    for (final item in list) {
      final d = extractTimestamp(item);
      final key = d != null ? '${d.year}-${d.month}' : 'unknown';
      groups.putIfAbsent(key, () => []).add(item);
    }

    return Column(
      children: groups.entries.map((entry) {
        final groupItems = entry.value;
        final firstDate = extractTimestamp(groupItems.first);

        double monthSum = 0;
        for (final it in groupItems) {
          final c = it['cost'];
          if (c is num) monthSum += c.toDouble();
        }

        final groupTitle = firstDate != null
            ? ThaiDate.monthYearFull(firstDate)
            : 'รายการไม่ระบุวันที่';

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              HistoryListCard(
                list: groupItems,
                colors: colors,
                onTapItem: onTapItem,
                onDeleteItem: onDeleteItem,
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

/// คอนเทนเนอร์รวมการ์ดประวัติ
class HistoryListCard extends StatelessWidget {
  final List<Map<String, dynamic>> list;
  final AppColors colors;
  final ValueChanged<Map<String, dynamic>> onTapItem;
  final ValueChanged<Map<String, dynamic>> onDeleteItem;

  const HistoryListCard({
    super.key,
    required this.list,
    required this.colors,
    required this.onTapItem,
    required this.onDeleteItem,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.15), width: 1),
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
          return HistoryRow(
            item: list[i],
            colors: colors,
            isLast: i == list.length - 1,
            onTap: () => onTapItem(list[i]),
            onDelete: () => onDeleteItem(list[i]),
          );
        }),
      ),
    );
  }
}

class HistoryRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final AppColors colors;
  final bool isLast;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const HistoryRow({
    super.key,
    required this.item,
    required this.colors,
    required this.isLast,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final type = item['type'] ?? 'ไม่ระบุรายการ';
    final style = HistoryCategoryStyle.of(item, colors);

    final DateTime? doneDate = extractTimestamp(item);
    final dynamic mileageVal = item['mileage'];
    final String selectedOpt = (item['selected_option'] ?? '')
        .toString()
        .trim();
    final String note = (item['note'] ?? '').toString().trim();
    final cost = parseCost(item['cost']);

    return InkWell(
      onTap: onTap,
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
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Icon Badge
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: style.color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(style.icon, color: style.color, size: 22),
                ),
                const SizedBox(width: 12),

                // Title & Category
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              type,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E293B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: style.color.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: style.color.withValues(alpha: 0.2),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              style.category,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: style.color,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),

                      // วันที่ & เลขไมล์
                      Row(
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 12,
                            color: Colors.grey[600],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            ThaiDate.format(doneDate),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                          ),
                          if (mileageVal != null) ...[
                            const SizedBox(width: 8),
                            Icon(
                              Icons.speed_rounded,
                              size: 12,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                '${NumberFormat('#,###').format(mileageVal)} กม.',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.primary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                // Cost & Delete
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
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
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: Colors.grey[400],
                      ),
                      onPressed: onDelete,
                      tooltip: 'ลบรายการ',
                    ),
                  ],
                ),
              ],
            ),

            // สเปค / ยี่ห้ออะไหล่ที่ใช้
            if (selectedOpt.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      style.isFuel
                          ? Icons.local_gas_station_outlined
                          : Icons.inventory_2_outlined,
                      size: 13,
                      color: style.isFuel ? kFuelAccentColor : colors.primary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        selectedOpt,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: style.isFuel
                              ? kFuelAccentColor
                              : colors.primary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // รายละเอียด / โน้ต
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
                  children: [
                    Icon(
                      Icons.notes_rounded,
                      size: 14,
                      color: Colors.grey[600],
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        note,
                        style: TextStyle(fontSize: 12, color: Colors.grey[700]),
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
    );
  }
}

/// สถานะไม่มีข้อมูล (Empty State)
class HistoryEmptyState extends StatelessWidget {
  final AppColors colors;
  final bool isSearching;
  final bool isMonthlyView;
  final DateTime selectedMonth;
  final VoidCallback onClearSearch;
  final VoidCallback onShowAll;
  final VoidCallback onAddFirst;

  const HistoryEmptyState({
    super.key,
    required this.colors,
    required this.isSearching,
    required this.isMonthlyView,
    required this.selectedMonth,
    required this.onClearSearch,
    required this.onShowAll,
    required this.onAddFirst,
  });

  @override
  Widget build(BuildContext context) {
    final String currentMonthText = ThaiDate.monthYearFull(selectedMonth);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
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
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isSearching ? Icons.search_off_rounded : Icons.history_rounded,
              size: 38,
              color: colors.primary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isSearching
                ? 'ไม่พบข้อมูลที่ตรงกับคำค้น'
                : (isMonthlyView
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
                : (isMonthlyView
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
              onPressed: onClearSearch,
              icon: const Icon(Icons.clear_rounded, size: 18),
              label: const Text('ล้างการค้นหา'),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            )
          else if (isMonthlyView)
            OutlinedButton.icon(
              onPressed: onShowAll,
              icon: const Icon(Icons.dashboard_rounded, size: 18),
              label: const Text('ดูข้อมูลรวมทั้งหมด'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.primary,
                side: BorderSide(color: colors.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            )
          else
            ElevatedButton.icon(
              onPressed: onAddFirst,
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
