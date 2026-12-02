import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../line_notification_service.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';

enum ReportExportScope {
  month,
  year,
  allTime,
}

class ReportExportForecastItem {
  final String title;
  final String dueLabel;
  final bool isOverdue;
  final double estimatedCost;

  const ReportExportForecastItem({
    required this.title,
    required this.dueLabel,
    required this.isOverdue,
    required this.estimatedCost,
  });
}

Future<void> showReportExportSheet({
  required BuildContext context,
  required AppColors colors,
  required Map<String, dynamic>? moto,
  required List<Map<String, dynamic>> allHistoryItems,
  required DateTime selectedMonth,
  required int selectedYear,
  required ReportExportScope initialScope,
  required List<ReportExportForecastItem> upcomingForecast,
  required bool isLineLinked,
  required String? lineUserId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ReportExportSheet(
      colors: colors,
      moto: moto,
      allHistoryItems: allHistoryItems,
      selectedMonth: selectedMonth,
      selectedYear: selectedYear,
      initialScope: initialScope,
      upcomingForecast: upcomingForecast,
      isLineLinked: isLineLinked,
      lineUserId: lineUserId,
    ),
  );
}

class _ReportExportSheet extends StatefulWidget {
  final AppColors colors;
  final Map<String, dynamic>? moto;
  final List<Map<String, dynamic>> allHistoryItems;
  final DateTime selectedMonth;
  final int selectedYear;
  final ReportExportScope initialScope;
  final List<ReportExportForecastItem> upcomingForecast;
  final bool isLineLinked;
  final String? lineUserId;

  const _ReportExportSheet({
    required this.colors,
    required this.moto,
    required this.allHistoryItems,
    required this.selectedMonth,
    required this.selectedYear,
    required this.initialScope,
    required this.upcomingForecast,
    required this.isLineLinked,
    required this.lineUserId,
  });

  @override
  State<_ReportExportSheet> createState() => _ReportExportSheetState();
}

class _ComputedScopeStats {
  final String periodTitle;
  final String fileSlug;
  final List<Map<String, dynamic>> itemsChronological;
  final double totalCost;
  final double fuelCost;
  final int fuelCount;
  final double fuelLiters;
  final double serviceCost;
  final int serviceCount;
  final double docCost;
  final int docCount;
  final double? avgKmPerLiter;
  final int? mileageSpanKm;
  final String? topExpenseName;
  final double topExpenseCost;

  const _ComputedScopeStats({
    required this.periodTitle,
    required this.fileSlug,
    required this.itemsChronological,
    required this.totalCost,
    required this.fuelCost,
    required this.fuelCount,
    required this.fuelLiters,
    required this.serviceCost,
    required this.serviceCount,
    required this.docCost,
    required this.docCount,
    required this.avgKmPerLiter,
    required this.mileageSpanKm,
    required this.topExpenseName,
    required this.topExpenseCost,
  });
}

class _ReportExportSheetState extends State<_ReportExportSheet> {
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

  late ReportExportScope _scope;
  final GlobalKey _previewBoundaryKey = GlobalKey();
  String? _busyAction;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
  }

  DateTime? _extractTimestamp(Map<String, dynamic> item) {
    final dynamic val = item['doneAt'] ?? item['date'] ?? item['createdAt'];
    if (val is Timestamp) return val.toDate();
    if (val is String) return DateTime.tryParse(val);
    return null;
  }

  double _extractCost(Map<String, dynamic> item) {
    final dynamic c = item['cost'] ?? item['price'];
    if (c is num) return c.toDouble();
    if (c is String) return double.tryParse(c.replaceAll(',', '').trim()) ?? 0.0;
    return 0.0;
  }

  int? _extractMileage(Map<String, dynamic> item) {
    final dynamic raw = item['mileage'] ?? item['distance'];
    if (raw is num) {
      final v = raw.toInt();
      return v > 0 ? v : null;
    }
    if (raw is String) {
      final v = int.tryParse(raw.replaceAll(',', '').trim());
      return (v != null && v > 0) ? v : null;
    }
    return null;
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

  double? _extractPricePerLiter(Map<String, dynamic> item) {
    final dynamic raw = item['price_per_liter'] ?? item['pricePerLiter'];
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

  bool _isFuelItem(Map<String, dynamic> item) {
    final cat = (item['category'] ?? '').toString();
    return cat == 'เชื้อเพลิง' || cat == 'fuel';
  }

  bool _isServiceItem(Map<String, dynamic> item) {
    final cat = (item['category'] ?? '').toString();
    return cat == 'บริการ' || cat == 'service';
  }

  String _categoryLabel(Map<String, dynamic> item) {
    if (_isFuelItem(item)) return 'น้ำมันเชื้อเพลิง';
    if (_isServiceItem(item)) return 'งานซ่อมบำรุง';
    return 'งานเอกสาร/ทะเบียน';
  }

  int _currentOdometer() {
    final raw = widget.moto?['distance'];
    if (raw is num) return raw.toInt();
    if (raw is String) {
      return int.tryParse(raw.replaceAll(',', '').trim()) ?? 0;
    }
    return 0;
  }

  String _vehicleTitle() {
    final brand = (widget.moto?['brand'] ?? '').toString().trim();
    final model = (widget.moto?['model'] ?? '').toString().trim();
    final variant = (widget.moto?['variant'] ?? '').toString().trim();
    final base = [brand, model].where((s) => s.isNotEmpty).join(' ');
    if (base.isEmpty) return 'รถจักรยานยนต์';
    return variant.isNotEmpty ? '$base ($variant)' : base;
  }

  String _plateText() {
    return formatPlateWithProvince(
      widget.moto?['plate'],
      widget.moto?['plateProvince'],
    );
  }

  String _plateAndOdoLine() {
    final plate = _plateText();
    final odo = _currentOdometer();
    final fmt = NumberFormat('#,###');
    final parts = <String>[
      if (plate.isNotEmpty && plate != '-') 'ทะเบียน $plate',
      if (odo > 0) 'ไมล์ปัจจุบัน ${fmt.format(odo)} กม.',
    ];
    return parts.join('  •  ');
  }

  double? _computeAvgKmPerLiter(List<Map<String, dynamic>> chronologicalItems) {
    final fuelLogs = chronologicalItems.where(_isFuelItem).toList();
    if (fuelLogs.isEmpty) return null;

    final validLogs = fuelLogs
        .where((it) => _extractMileage(it) != null && _extractLiters(it) != null)
        .toList();
    if (validLogs.length >= 2) {
      final firstKm = _extractMileage(validLogs.first)!;
      final lastKm = _extractMileage(validLogs.last)!;
      double litersAfterFirst = 0.0;
      for (int i = 1; i < validLogs.length; i++) {
        litersAfterFirst += _extractLiters(validLogs[i]) ?? 0.0;
      }
      final dist = lastKm - firstKm;
      if (dist >= 10 && litersAfterFirst > 0) {
        final kml = dist / litersAfterFirst;
        if (kml >= 8.0 && kml <= 100.0) return kml;
      }
    }

    double sumDelta = 0.0;
    double sumLiters = 0.0;
    for (final it in fuelLogs) {
      final delta = (it['distance_delta'] as num?)?.toDouble();
      final liters = _extractLiters(it);
      final full = it['is_full_tank'] != false;
      if (full && delta != null && delta >= 10 && liters != null && liters > 0) {
        sumDelta += delta;
        sumLiters += liters;
      }
    }
    if (sumDelta >= 10 && sumLiters > 0) {
      final kml = sumDelta / sumLiters;
      if (kml >= 8.0 && kml <= 100.0) return kml;
    }
    return null;
  }

  _ComputedScopeStats _computeStats(ReportExportScope scope) {
    List<Map<String, dynamic>> filtered;
    String periodTitle;
    String fileSlug;

    switch (scope) {
      case ReportExportScope.month:
        final m = widget.selectedMonth;
        final thaiYear = m.year + 543;
        periodTitle = 'เดือน${_thaiMonthsFull[m.month]} $thaiYear';
        fileSlug = '${m.year}_${m.month.toString().padLeft(2, '0')}';
        filtered = widget.allHistoryItems.where((it) {
          final d = _extractTimestamp(it);
          return d != null && d.year == m.year && d.month == m.month;
        }).toList();
        break;
      case ReportExportScope.year:
        final y = widget.selectedYear;
        final thaiYear = y + 543;
        periodTitle = 'ประจำปี พ.ศ. $thaiYear';
        fileSlug = 'year_$y';
        filtered = widget.allHistoryItems.where((it) {
          final d = _extractTimestamp(it);
          return d != null && d.year == y;
        }).toList();
        break;
      case ReportExportScope.allTime:
        periodTitle = 'ข้อมูลสะสมทั้งหมด';
        fileSlug = 'all_time';
        filtered = List<Map<String, dynamic>>.from(widget.allHistoryItems);
        break;
    }

    filtered.sort((a, b) {
      final dA = _extractTimestamp(a);
      final dB = _extractTimestamp(b);
      if (dA == null && dB == null) return 0;
      if (dA == null) return -1;
      if (dB == null) return 1;
      return dA.compareTo(dB);
    });

    double totalCost = 0.0;
    double fuelCost = 0.0;
    int fuelCount = 0;
    double fuelLiters = 0.0;
    double serviceCost = 0.0;
    int serviceCount = 0;
    double docCost = 0.0;
    int docCount = 0;
    final List<int> kms = [];
    final Map<String, double> costByItemName = {};

    for (final it in filtered) {
      final cost = _extractCost(it);
      totalCost += cost;

      final km = _extractMileage(it);
      if (km != null) kms.add(km);

      if (_isFuelItem(it)) {
        fuelCost += cost;
        fuelCount++;
        fuelLiters += _extractLiters(it) ?? 0.0;
        costByItemName['น้ำมันเชื้อเพลิง'] =
            (costByItemName['น้ำมันเชื้อเพลิง'] ?? 0.0) + cost;
      } else if (_isServiceItem(it)) {
        serviceCost += cost;
        serviceCount++;
        final name = (it['type'] ?? it['title'] ?? 'งานซ่อมบำรุง')
            .toString()
            .trim();
        costByItemName[name] = (costByItemName[name] ?? 0.0) + cost;
      } else {
        docCost += cost;
        docCount++;
        final name = (it['type'] ?? it['title'] ?? 'งานเอกสาร')
            .toString()
            .trim();
        costByItemName[name] = (costByItemName[name] ?? 0.0) + cost;
      }
    }

    int? mileageSpan;
    if (kms.length >= 2) {
      kms.sort();
      final diff = kms.last - kms.first;
      if (diff > 0) mileageSpan = diff;
    }

    String? topName;
    double topCost = 0.0;
    costByItemName.forEach((name, totalAmount) {
      if (totalAmount > topCost) {
        topCost = totalAmount;
        topName = name;
      }
    });

    return _ComputedScopeStats(
      periodTitle: periodTitle,
      fileSlug: fileSlug,
      itemsChronological: filtered,
      totalCost: totalCost,
      fuelCost: fuelCost,
      fuelCount: fuelCount,
      fuelLiters: fuelLiters,
      serviceCost: serviceCost,
      serviceCount: serviceCount,
      docCost: docCost,
      docCount: docCount,
      avgKmPerLiter: _computeAvgKmPerLiter(filtered),
      mileageSpanKm: mileageSpan,
      topExpenseName: topName,
      topExpenseCost: topCost,
    );
  }

  String _formatShortDate(DateTime d) {
    return '${d.day} ${_thaiMonthsShort[d.month]} ${d.year + 543}';
  }

  String _composeCleanPlainText(_ComputedScopeStats stats) {
    final fmt = NumberFormat('#,##0');
    final sb = StringBuffer();

    sb.writeln('รายงานสรุปค่าใช้จ่ายและการดูแลรถ');
    sb.writeln('ช่วงเวลา: ${stats.periodTitle}');
    sb.writeln('รถ: ${_vehicleTitle()}');
    final plateOdo = _plateAndOdoLine();
    if (plateOdo.isNotEmpty) {
      sb.writeln(plateOdo);
    }
    sb.writeln();
    sb.writeln(
      'ยอดใช้จ่ายรวม: ฿${fmt.format(stats.totalCost)} (${stats.itemsChronological.length} รายการ)',
    );
    sb.writeln(
      '- น้ำมันเชื้อเพลิง: ฿${fmt.format(stats.fuelCost)} (${stats.fuelCount} ครั้ง${stats.fuelLiters > 0 ? ' · ${stats.fuelLiters.toStringAsFixed(1)} ลิตร' : ''})',
    );
    sb.writeln(
      '- งานซ่อมบำรุง: ฿${fmt.format(stats.serviceCost)} (${stats.serviceCount} ครั้ง)',
    );
    sb.writeln(
      '- งานเอกสาร/ทะเบียน: ฿${fmt.format(stats.docCost)} (${stats.docCount} ครั้ง)',
    );

    if (stats.mileageSpanKm != null ||
        stats.avgKmPerLiter != null ||
        stats.topExpenseName != null) {
      sb.writeln();
      if (stats.mileageSpanKm != null) {
        sb.writeln(
          'ระยะทางที่บันทึกในช่วงนี้: ${fmt.format(stats.mileageSpanKm)} กม.',
        );
      }
      if (stats.avgKmPerLiter != null) {
        sb.writeln(
          'อัตราสิ้นเปลืองเฉลี่ย: ${stats.avgKmPerLiter!.toStringAsFixed(1)} กม./ลิตร',
        );
      }
      if (stats.topExpenseName != null && stats.topExpenseCost > 0) {
        sb.writeln(
          'รายการหลัก: ${stats.topExpenseName} (฿${fmt.format(stats.topExpenseCost)})',
        );
      }
    }

    if (widget.upcomingForecast.isNotEmpty) {
      sb.writeln();
      sb.writeln('กำหนดดูแลรอบถัดไป (30 วัน / 1,000 กม.):');
      for (final up in widget.upcomingForecast.take(4)) {
        final est = up.estimatedCost > 0
            ? ' (~฿${fmt.format(up.estimatedCost)})'
            : '';
        sb.writeln('- ${up.title}: ${up.dueLabel}$est');
      }
    }

    return sb.toString().trim();
  }

  String _escapeCsvField(String value) {
    final cleaned = value.replaceAll('\r\n', ' ').replaceAll('\n', ' ').trim();
    if (cleaned.contains(',') || cleaned.contains('"')) {
      return '"${cleaned.replaceAll('"', '""')}"';
    }
    return cleaned;
  }

  String _buildCsvContent(_ComputedScopeStats stats) {
    final sb = StringBuffer();
    // UTF-8 BOM เพื่อให้ Microsoft Excel เปิดภาษาไทยได้ถูกต้องทันที
    sb.write('\uFEFF');

    sb.writeln(
      [
        'ลำดับ',
        'วันที่ (พ.ศ.)',
        'เวลา',
        'หมวดหมู่',
        'รายการ',
        'รถจักรยานยนต์',
        'ป้ายทะเบียน',
        'เลขไมล์ (กม.)',
        'ปริมาณน้ำมัน (ลิตร)',
        'ราคาต่อลิตร (บาท)',
        'รายละเอียดเพิ่มเติม',
        'ค่าใช้จ่าย (บาท)',
      ].map(_escapeCsvField).join(','),
    );

    final vehicle = _vehicleTitle();
    final plate = _plateText();
    int index = 1;

    for (final it in stats.itemsChronological) {
      final dt = _extractTimestamp(it);
      final dateStr = dt != null
          ? '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year + 543}'
          : '-';
      final timeStr = dt != null
          ? '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}'
          : '-';
      final category = _categoryLabel(it);
      final itemName = (it['type'] ?? it['title'] ?? category).toString();
      final km = _extractMileage(it);
      final liters = _extractLiters(it);
      final pricePerLiter = _extractPricePerLiter(it);
      final cost = _extractCost(it);

      final extraParts = <String>[
        if ((it['fuel_type'] ?? '').toString().trim().isNotEmpty)
          'ชนิด: ${it['fuel_type']}',
        if ((it['spec'] ?? '').toString().trim().isNotEmpty)
          '${it['spec']}',
        if ((it['note'] ?? '').toString().trim().isNotEmpty)
          '${it['note']}',
        if ((it['detail'] ?? '').toString().trim().isNotEmpty)
          '${it['detail']}',
      ];

      sb.writeln(
        [
          '$index',
          dateStr,
          timeStr,
          category,
          itemName,
          vehicle,
          plate,
          km != null ? '$km' : '',
          liters != null ? liters.toStringAsFixed(2) : '',
          pricePerLiter != null ? pricePerLiter.toStringAsFixed(2) : '',
          extraParts.join(' | '),
          cost.toStringAsFixed(2),
        ].map(_escapeCsvField).join(','),
      );
      index++;
    }

    sb.writeln(
      [
        '',
        'สรุปยอดรวม (${stats.periodTitle})',
        '',
        '',
        'รวม ${stats.itemsChronological.length} รายการ',
        vehicle,
        plate,
        stats.mileageSpanKm != null ? 'ระยะทาง ${stats.mileageSpanKm} กม.' : '',
        stats.fuelLiters > 0 ? stats.fuelLiters.toStringAsFixed(2) : '',
        '',
        '',
        stats.totalCost.toStringAsFixed(2),
      ].map(_escapeCsvField).join(','),
    );

    return sb.toString();
  }

  Future<Directory> _resolveExportDir() async {
    try {
      return await getTemporaryDirectory();
    } on MissingPluginException {
      return Directory.systemTemp;
    } catch (_) {
      return Directory.systemTemp;
    }
  }

  Future<void> _handleExportCsv(_ComputedScopeStats stats) async {
    if (_busyAction != null) return;
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busyAction = 'csv');
    try {
      final csvContent = _buildCsvContent(stats);
      final dir = await _resolveExportDir();
      final file = File('${dir.path}/moto_report_${stats.fileSlug}.csv');
      await file.writeAsBytes(utf8.encode(csvContent), flush: true);

      try {
        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'text/csv')],
          subject: 'รายงานค่าใช้จ่ายรถ (${stats.periodTitle})',
        );
      } on MissingPluginException {
        if (!mounted) return;
        Navigator.pop(context);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'สร้างไฟล์ CSV แล้ว (${file.path}) — กรุณาปิดแอปแล้วรันใหม่ 1 ครั้งเพื่อเปิดเมนูแชร์ไฟล์ของระบบ',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('ไม่สามารถสร้างไฟล์ CSV ได้: $e'),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _handleExportPng(_ComputedScopeStats stats) async {
    if (_busyAction != null) return;
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busyAction = 'png');
    try {
      await Future<void>.delayed(const Duration(milliseconds: 24));
      final boundary = _previewBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('ไม่พบการ์ดตัวอย่างสำหรับบันทึกรูปภาพ');
      }

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw Exception('แปลงข้อมูลรูปภาพไม่สำเร็จ');
      }

      final pngBytes = byteData.buffer.asUint8List();
      final dir = await _resolveExportDir();
      final file = File('${dir.path}/moto_summary_${stats.fileSlug}.png');
      await file.writeAsBytes(pngBytes, flush: true);

      try {
        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'image/png')],
          subject: 'สรุปค่าใช้จ่ายรถ (${stats.periodTitle})',
        );
      } on MissingPluginException {
        if (!mounted) return;
        Navigator.pop(context);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'บันทึกรูปภาพ PNG แล้ว (${file.path}) — กรุณาปิดแอปแล้วรันใหม่ 1 ครั้งเพื่อเปิดเมนูแชร์รูปภาพ',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('ไม่สามารถส่งออกรูปภาพได้: $e'),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _handleSendLine(_ComputedScopeStats stats) async {
    if (_busyAction != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final plainText = _composeCleanPlainText(stats);

    if (!widget.isLineLinked ||
        widget.lineUserId == null ||
        widget.lineUserId!.isEmpty) {
      await Clipboard.setData(ClipboardData(text: plainText));
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'ยังไม่ได้เชื่อมบัญชี LINE — คัดลอกข้อความสรุปให้แทนแล้ว (เชื่อมต่อได้ที่หน้าตั้งค่า)',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _busyAction = 'line');
    try {
      final fmt = NumberFormat('#,##0');
      final topExpenseText = (stats.topExpenseName != null &&
              stats.topExpenseCost > 0)
          ? '${stats.topExpenseName} (฿${fmt.format(stats.topExpenseCost)})'
          : null;

      final ok = await LineNotificationService.sendReportSummaryCard(
        lineUserId: widget.lineUserId!,
        periodTitle: stats.periodTitle,
        vehicleTitle: _vehicleTitle(),
        plateAndOdoText: _plateAndOdoLine(),
        totalCost: stats.totalCost,
        totalCount: stats.itemsChronological.length,
        fuelCost: stats.fuelCost,
        fuelCount: stats.fuelCount,
        fuelLiters: stats.fuelLiters,
        serviceCost: stats.serviceCost,
        serviceCount: stats.serviceCount,
        docCost: stats.docCost,
        docCount: stats.docCount,
        avgKmPerLiter: stats.avgKmPerLiter,
        topExpenseText: topExpenseText,
        upcomingForecast: widget.upcomingForecast
            .take(4)
            .map(
              (f) => {
                'title': f.title,
                'dueLabel': f.dueLabel,
                'isOverdue': f.isOverdue,
              },
            )
            .toList(),
        fallbackPlainText: plainText,
      );

      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'ส่งการ์ดรายงานสรุปเข้า LINE เรียบร้อยแล้ว'
                : 'ส่งเข้า LINE ไม่สำเร็จ กรุณาลองคัดลอกข้อความแทน',
          ),
          backgroundColor: ok
              ? const Color(0xFF06C755)
              : const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _handleCopyText(_ComputedScopeStats stats) async {
    if (_busyAction != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final plainText = _composeCleanPlainText(stats);
    await Clipboard.setData(ClipboardData(text: plainText));
    if (!mounted) return;
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('คัดลอกรายงานสรุป (${stats.periodTitle}) เรียบร้อยแล้ว'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final stats = _computeStats(_scope);
    final maxHeight = MediaQuery.of(context).size.height * 0.9;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    final monthTabLabel =
        '${_thaiMonthsShort[widget.selectedMonth.month]} ${(widget.selectedMonth.year + 543) % 100}';
    final yearTabLabel = 'ปี ${widget.selectedYear + 543}';

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // แถบจับด้านบน + หัวข้อ
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.ios_share_rounded,
                        color: colors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ส่งออกรายงานผล',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            'เลือกช่วงเวลาและรูปแบบไฟล์สำหรับบันทึกหรือแชร์ต่อ',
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
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // เนื้อหาเลื่อนได้
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. เลือกขอบเขตข้อมูล
                  Text(
                    '1. ขอบเขตข้อมูลที่ต้องการส่งออก',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildScopeSegment(
                            label: 'รายเดือน ($monthTabLabel)',
                            selected: _scope == ReportExportScope.month,
                            onTap: () =>
                                setState(() => _scope = ReportExportScope.month),
                          ),
                        ),
                        Expanded(
                          child: _buildScopeSegment(
                            label: 'รายปี ($yearTabLabel)',
                            selected: _scope == ReportExportScope.year,
                            onTap: () =>
                                setState(() => _scope = ReportExportScope.year),
                          ),
                        ),
                        Expanded(
                          child: _buildScopeSegment(
                            label: 'สะสมทั้งหมด',
                            selected: _scope == ReportExportScope.allTime,
                            onTap: () => setState(
                              () => _scope = ReportExportScope.allTime,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2. ตัวอย่างการ์ดรายงานผล (ใช้จับภาพ PNG โดยตรง)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '2. ตัวอย่างใบสรุปรายงาน',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: colors.textSecondary,
                        ),
                      ),
                      Text(
                        '${stats.itemsChronological.length} รายการ',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  RepaintBoundary(
                    key: _previewBoundaryKey,
                    child: _buildExecutiveSummaryCardPreview(stats),
                  ),
                  const SizedBox(height: 18),

                  // 3. ปุ่มเลือกรูปแบบการส่งออก 2x2
                  Text(
                    '3. เลือกรูปแบบการส่งออก',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isVeryNarrow = constraints.maxWidth < 290;
                      final cards = [
                        _buildExportActionCard(
                          id: 'csv',
                          icon: Icons.table_chart_outlined,
                          accentColor: const Color(0xFF0284C7),
                          title: 'ไฟล์ตาราง CSV',
                          subtitle: 'เปิดใน Excel / Sheets',
                          onTap: () => _handleExportCsv(stats),
                        ),
                        _buildExportActionCard(
                          id: 'png',
                          icon: Icons.image_outlined,
                          accentColor: const Color(0xFF7C3AED),
                          title: 'รูปภาพสรุป PNG',
                          subtitle: 'แชร์หรือบันทึกรูปการ์ด',
                          onTap: () => _handleExportPng(stats),
                        ),
                        _buildExportActionCard(
                          id: 'line',
                          icon: Icons.send_rounded,
                          accentColor: const Color(0xFF06C755),
                          title: 'ส่งการ์ดเข้า LINE',
                          subtitle: widget.isLineLinked
                              ? 'ส่งเข้าแชทส่วนตัวทันที'
                              : 'ยังไม่เชื่อม LINE (คัดลอกแทน)',
                          onTap: () => _handleSendLine(stats),
                        ),
                        _buildExportActionCard(
                          id: 'copy',
                          icon: Icons.copy_rounded,
                          accentColor: const Color(0xFF475569),
                          title: 'คัดลอกข้อความ',
                          subtitle: 'ข้อความสรุปอ่านง่าย',
                          onTap: () => _handleCopyText(stats),
                        ),
                      ];

                      if (isVeryNarrow) {
                        return Column(
                          children: [
                            for (int i = 0; i < cards.length; i++) ...[
                              if (i > 0) const SizedBox(height: 8),
                              cards[i],
                            ],
                          ],
                        );
                      }

                      return Column(
                        children: [
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: cards[0]),
                                const SizedBox(width: 10),
                                Expanded(child: cards[1]),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: cards[2]),
                                const SizedBox(width: 10),
                                Expanded(child: cards[3]),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScopeSegment({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = widget.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              color: selected ? colors.primary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExecutiveSummaryCardPreview(_ComputedScopeStats stats) {
    final fmt = NumberFormat('#,##0');
    final plateOdo = _plateAndOdoLine();
    final exportDateStr = _formatShortDate(DateTime.now());

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ส่วนหัวสีเข้มสุภาพ (โทนเดียวกับ LINE Flex Card)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            color: const Color(0xFF1F3D33),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    const Text(
                      'รายงานสรุปค่าใช้จ่ายรถ',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFA7F3D0),
                      ),
                    ),
                    Text(
                      'ข้อมูล ณ $exportDateStr',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFFCBD5E1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  stats.periodTitle,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),

          // เนื้อหาใบสรุป
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _vehicleTitle(),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                if (plateOdo.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    plateOdo,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // กล่องยอดรวมสุทธิ
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ยอดใช้จ่ายรวมสุทธิ',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '฿${fmt.format(stats.totalCost)}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'รวม ${stats.itemsChronological.length} รายการ${stats.mileageSpanKm != null ? ' • ${fmt.format(stats.mileageSpanKm)} กม.' : ''}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // ตารางแยกตามหมวดหมู่หลัก
                _buildCategoryPreviewRow(
                  label: 'น้ำมันเชื้อเพลิง',
                  meta:
                      '${stats.fuelCount} ครั้ง${stats.fuelLiters > 0 ? ' · ${stats.fuelLiters.toStringAsFixed(1)} ลิตร' : ''}',
                  amount: stats.fuelCost,
                  dotColor: const Color(0xFFEA580C),
                ),
                const SizedBox(height: 7),
                _buildCategoryPreviewRow(
                  label: 'งานซ่อมบำรุง',
                  meta: '${stats.serviceCount} ครั้ง',
                  amount: stats.serviceCost,
                  dotColor: const Color(0xFF0284C7),
                ),
                const SizedBox(height: 7),
                _buildCategoryPreviewRow(
                  label: 'งานเอกสาร/ทะเบียน',
                  meta: '${stats.docCount} ครั้ง',
                  amount: stats.docCost,
                  dotColor: const Color(0xFF1F3D33),
                ),

                if (stats.avgKmPerLiter != null ||
                    (stats.topExpenseName != null &&
                        stats.topExpenseCost > 0)) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                  ),
                  if (stats.avgKmPerLiter != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          const Expanded(
                            flex: 5,
                            child: Text(
                              'อัตราสิ้นเปลืองเฉลี่ย',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 5,
                            child: Text(
                              '${stats.avgKmPerLiter!.toStringAsFixed(1)} กม./ลิตร',
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFEA580C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (stats.topExpenseName != null && stats.topExpenseCost > 0)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Expanded(
                          flex: 4,
                          child: Text(
                            'รายการหลัก',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: Text(
                            '${stats.topExpenseName} (฿${fmt.format(stats.topExpenseCost)})',
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],

                if (widget.upcomingForecast.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                  ),
                  const Text(
                    'กำหนดดูแลรอบถัดไป (30 วัน / 1,000 กม.)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final up in widget.upcomingForecast.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 6,
                            child: Text(
                              up.title,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 4,
                            child: Text(
                              up.dueLabel,
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: up.isOverdue
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFFD97706),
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
        ],
      ),
    );
  }

  Widget _buildCategoryPreviewRow({
    required String label,
    required String meta,
    required double amount,
    required Color dotColor,
  }) {
    final fmt = NumberFormat('#,##0');
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF334155)),
          ),
        ),
        Expanded(
          flex: 4,
          child: Text(
            meta,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              '฿${fmt.format(amount)}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExportActionCard({
    required String id,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final colors = widget.colors;
    final isBusy = _busyAction == id;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _busyAction != null ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accentColor.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: isBusy
                  ? SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accentColor,
                      ),
                    )
                  : Icon(icon, color: accentColor, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
