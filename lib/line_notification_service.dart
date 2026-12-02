import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

class LineNotificationService {
  static String get _channelAccessToken =>
      dotenv.env['LINE_CHANNEL_ACCESS_TOKEN'] ?? '';

  static const String _pushUrl = 'https://api.line.me/v2/bot/message/push';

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

  static String _formatShortDate(DateTime d) {
    final yr = (d.year + 543) % 100;
    return '${d.day} ${_thaiMonthsShort[d.month]} $yr';
  }

  /// ส่งข้อความต้อนรับหลังผูกบัญชี LINE (กระชับ สุภาพ ไม่ใช้สำนวน AI)
  static Future<void> sendWelcomeMessage(String lineUserId) async {
    await sendCustomTextMessage(
      lineUserId: lineUserId,
      text:
          'เชื่อมต่อบัญชี LINE สำเร็จแล้ว\nระบบจะแจ้งเตือนเมื่อใกล้ถึงรอบเช็คระยะ วันต่ออายุเอกสาร และส่งสรุปค่าใช้จ่ายประจำเดือนให้โดยอัตโนมัติ',
    );
  }

  /// ส่งแจ้งเตือนบันทึกซ่อมบำรุงแบบสั้นกระชับ (กรณีเรียกใช้งานเฉพาะจุด)
  static Future<void> sendMaintenanceAlert({
    required String lineUserId,
    required String itemName,
    required double cost,
  }) async {
    final fmt = NumberFormat('#,##0.##');
    await sendCustomTextMessage(
      lineUserId: lineUserId,
      text: 'บันทึกรายการแล้ว: $itemName\nค่าใช้จ่าย: ฿${fmt.format(cost)}',
    );
  }

  /// ส่งการ์ด LINE Flex Message พร้อมข้อความสำรองหากจำเป็น
  static Future<bool> sendFlexOrFallbackMessage({
    required String lineUserId,
    required String altText,
    required Map<String, dynamic> flexContents,
    required String fallbackText,
  }) async {
    if (_channelAccessToken.isEmpty) {
      debugPrint('LINE_CHANNEL_ACCESS_TOKEN is empty');
      return false;
    }

    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $_channelAccessToken',
    };

    try {
      final safeAlt = altText.length > 390
          ? altText.substring(0, 390)
          : altText;
      final flexBody = {
        'to': lineUserId,
        'messages': [
          {
            'type': 'flex',
            'altText': safeAlt,
            'contents': flexContents,
          },
        ],
      };

      final response = await http.post(
        Uri.parse(_pushUrl),
        headers: headers,
        body: jsonEncode(flexBody),
      );

      if (response.statusCode == 200) {
        return true;
      }
      debugPrint(
        'Flex message rejected (${response.statusCode}), falling back to text: ${response.body}',
      );
    } catch (e) {
      debugPrint('Error sending Flex message, falling back to text: $e');
    }

    return sendCustomTextMessage(lineUserId: lineUserId, text: fallbackText);
  }

  /// ส่งการ์ดสรุปรายการใกล้ถึงกำหนด / เลยกำหนด (จัดกลุ่มตามรถ เรียบสะอาด ไม่รกตา)
  static Future<bool> sendExpirationSummary({
    required String lineUserId,
    required List<Map<String, dynamic>> items,
  }) async {
    if (items.isEmpty) return false;

    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final item in items) {
      final rawMoto = (item['motoLabel'] ?? '').toString().trim();
      final groupTitle = rawMoto.isNotEmpty ? rawMoto : 'เอกสารผู้ขับขี่';
      grouped.putIfAbsent(groupTitle, () => []).add(item);
    }

    final dateLabel = _formatShortDate(DateTime.now());
    final List<Map<String, dynamic>> bodyContents = [];
    final textBuffer = StringBuffer()
      ..writeln('แจ้งเตือนกำหนดดูแลรถ ($dateLabel)')
      ..writeln('พบ ${items.length} รายการที่ต้องตรวจสอบ');

    int gIndex = 0;
    grouped.forEach((groupName, itemList) {
      if (gIndex > 0) {
        bodyContents.add({
          'type': 'separator',
          'margin': 'lg',
          'color': '#E2E8F0',
        });
      }

      bodyContents.add({
        'type': 'text',
        'text': groupName,
        'weight': 'bold',
        'size': 'sm',
        'color': '#0F172A',
        'margin': gIndex == 0 ? 'none' : 'lg',
        'wrap': true,
      });

      textBuffer
        ..writeln()
        ..writeln('[$groupName]');

      for (final it in itemList) {
        final type = (it['type'] ?? 'รายการ').toString();
        final status = (it['statusText'] ?? '').toString();
        final detail = (it['detailText'] ?? it['dateStr'] ?? '').toString();
        final isOverdue = it['isOverdue'] == true || status.contains('เลย') || status.contains('เกิน');

        bodyContents.add({
          'type': 'box',
          'layout': 'horizontal',
          'margin': 'md',
          'contents': [
            {
              'type': 'box',
              'layout': 'vertical',
              'flex': 6,
              'contents': [
                {
                  'type': 'text',
                  'text': type,
                  'size': 'sm',
                  'weight': 'bold',
                  'color': '#1E293B',
                  'wrap': true,
                },
                if (detail.isNotEmpty)
                  {
                    'type': 'text',
                    'text': detail,
                    'size': 'xs',
                    'color': '#64748B',
                    'margin': 'xs',
                    'wrap': true,
                  },
              ],
            },
            {
              'type': 'text',
              'text': status,
              'size': 'xs',
              'weight': 'bold',
              'color': isOverdue ? '#DC2626' : '#D97706',
              'align': 'end',
              'flex': 4,
              'wrap': true,
            },
          ],
        });

        textBuffer.writeln(
          detail.isNotEmpty ? '- $type: $status ($detail)' : '- $type: $status',
        );
      }
      gIndex++;
    });

    final flexContents = <String, dynamic>{
      'type': 'bubble',
      'size': 'mega',
      'header': {
        'type': 'box',
        'layout': 'vertical',
        'backgroundColor': '#1E293B',
        'paddingAll': '16px',
        'contents': [
          {
            'type': 'box',
            'layout': 'baseline',
            'contents': [
              {
                'type': 'text',
                'text': 'แจ้งเตือนกำหนดดูแลรถ',
                'color': '#94A3B8',
                'size': 'xs',
                'weight': 'bold',
                'flex': 6,
              },
              {
                'type': 'text',
                'text': dateLabel,
                'color': '#CBD5E1',
                'size': 'xs',
                'align': 'end',
                'flex': 4,
              },
            ],
          },
          {
            'type': 'text',
            'text': '${items.length} รายการที่ต้องตรวจสอบ',
            'color': '#FFFFFF',
            'size': 'md',
            'weight': 'bold',
            'margin': 'xs',
          },
        ],
      },
      'body': {
        'type': 'box',
        'layout': 'vertical',
        'paddingAll': '16px',
        'contents': bodyContents,
      },
    };

    return sendFlexOrFallbackMessage(
      lineUserId: lineUserId,
      altText: 'แจ้งเตือนกำหนดดูแลรถ (${items.length} รายการ)',
      flexContents: flexContents,
      fallbackText: textBuffer.toString().trim(),
    );
  }

  /// ส่งการ์ดสรุปรายงานค่าใช้จ่ายและการดูแลรถ (รองรับทั้งรายเดือน รายปี และสะสมทั้งหมด)
  static Future<bool> sendReportSummaryCard({
    required String lineUserId,
    required String periodTitle,
    required String vehicleTitle,
    required String plateAndOdoText,
    required double totalCost,
    required int totalCount,
    required double fuelCost,
    required int fuelCount,
    required double fuelLiters,
    required double serviceCost,
    required int serviceCount,
    required double docCost,
    required int docCount,
    double? avgKmPerLiter,
    String? topExpenseText,
    List<Map<String, dynamic>> upcomingForecast = const [],
    required String fallbackPlainText,
  }) async {
    final fmt = NumberFormat('#,##0');

    Map<String, dynamic> buildCatRow(String name, String meta, double amount) {
      return {
        'type': 'box',
        'layout': 'baseline',
        'contents': [
          {
            'type': 'text',
            'text': name,
            'size': 'sm',
            'color': '#334155',
            'flex': 5,
          },
          {
            'type': 'text',
            'text': meta,
            'size': 'xs',
            'color': '#94A3B8',
            'align': 'end',
            'flex': 4,
          },
          {
            'type': 'text',
            'text': '฿${fmt.format(amount)}',
            'size': 'sm',
            'weight': 'bold',
            'color': '#0F172A',
            'align': 'end',
            'flex': 3,
          },
        ],
      };
    }

    final List<Map<String, dynamic>> bodyContents = [
      {
        'type': 'text',
        'text': vehicleTitle,
        'size': 'sm',
        'weight': 'bold',
        'color': '#0F172A',
        'wrap': true,
      },
      if (plateAndOdoText.isNotEmpty)
        {
          'type': 'text',
          'text': plateAndOdoText,
          'size': 'xs',
          'color': '#64748B',
          'margin': 'xs',
          'wrap': true,
        },
      {
        'type': 'box',
        'layout': 'vertical',
        'backgroundColor': '#F8FAFC',
        'cornerRadius': '10px',
        'paddingAll': '12px',
        'margin': 'md',
        'contents': [
          {
            'type': 'text',
            'text': 'ยอดใช้จ่ายรวม',
            'size': 'xs',
            'color': '#64748B',
          },
          {
            'type': 'box',
            'layout': 'baseline',
            'margin': 'xs',
            'contents': [
              {
                'type': 'text',
                'text': '฿${fmt.format(totalCost)}',
                'size': 'xl',
                'weight': 'bold',
                'color': '#0F172A',
                'flex': 6,
              },
              {
                'type': 'text',
                'text': '$totalCount รายการ',
                'size': 'xs',
                'color': '#64748B',
                'align': 'end',
                'flex': 4,
              },
            ],
          },
        ],
      },
      {
        'type': 'box',
        'layout': 'vertical',
        'margin': 'lg',
        'spacing': 'sm',
        'contents': [
          buildCatRow(
            'น้ำมันเชื้อเพลิง',
            '$fuelCount ครั้ง${fuelLiters > 0 ? ' · ${fuelLiters.toStringAsFixed(1)} ลิตร' : ''}',
            fuelCost,
          ),
          buildCatRow('งานซ่อมบำรุง', '$serviceCount ครั้ง', serviceCost),
          buildCatRow('งานเอกสาร/ทะเบียน', '$docCount ครั้ง', docCost),
        ],
      },
    ];

    if (avgKmPerLiter != null || (topExpenseText != null && topExpenseText.isNotEmpty)) {
      bodyContents.add({
        'type': 'separator',
        'margin': 'lg',
        'color': '#E2E8F0',
      });
      if (avgKmPerLiter != null) {
        bodyContents.add({
          'type': 'box',
          'layout': 'baseline',
          'margin': 'md',
          'contents': [
            {
              'type': 'text',
              'text': 'อัตราสิ้นเปลืองเฉลี่ย',
              'size': 'xs',
              'color': '#64748B',
              'flex': 5,
            },
            {
              'type': 'text',
              'text': '${avgKmPerLiter.toStringAsFixed(1)} กม./ลิตร',
              'size': 'xs',
              'weight': 'bold',
              'color': '#EA580C',
              'align': 'end',
              'flex': 5,
            },
          ],
        });
      }
      if (topExpenseText != null && topExpenseText.isNotEmpty) {
        bodyContents.add({
          'type': 'box',
          'layout': 'baseline',
          'margin': 'sm',
          'contents': [
            {
              'type': 'text',
              'text': 'รายการหลัก',
              'size': 'xs',
              'color': '#64748B',
              'flex': 4,
            },
            {
              'type': 'text',
              'text': topExpenseText,
              'size': 'xs',
              'weight': 'bold',
              'color': '#1E293B',
              'align': 'end',
              'flex': 6,
              'wrap': true,
            },
          ],
        });
      }
    }

    if (upcomingForecast.isNotEmpty) {
      bodyContents.add({
        'type': 'separator',
        'margin': 'lg',
        'color': '#E2E8F0',
      });
      bodyContents.add({
        'type': 'text',
        'text': 'รายการใกล้ถึงกำหนด (30 วัน / 1,000 กม.)',
        'size': 'xs',
        'weight': 'bold',
        'color': '#64748B',
        'margin': 'lg',
      });
      for (final up in upcomingForecast.take(4)) {
        final isOverdue = up['isOverdue'] == true;
        bodyContents.add({
          'type': 'box',
          'layout': 'baseline',
          'margin': 'sm',
          'contents': [
            {
              'type': 'text',
              'text': (up['title'] ?? '').toString(),
              'size': 'xs',
              'color': '#1E293B',
              'flex': 6,
              'wrap': true,
            },
            {
              'type': 'text',
              'text': (up['dueLabel'] ?? '').toString(),
              'size': 'xs',
              'weight': 'bold',
              'color': isOverdue ? '#DC2626' : '#D97706',
              'align': 'end',
              'flex': 4,
              'wrap': true,
            },
          ],
        });
      }
    }

    final flexContents = <String, dynamic>{
      'type': 'bubble',
      'size': 'mega',
      'header': {
        'type': 'box',
        'layout': 'vertical',
        'backgroundColor': '#1F3D33',
        'paddingAll': '16px',
        'contents': [
          {
            'type': 'text',
            'text': 'รายงานสรุปค่าใช้จ่ายรถ',
            'color': '#A7F3D0',
            'size': 'xs',
            'weight': 'bold',
          },
          {
            'type': 'text',
            'text': periodTitle,
            'color': '#FFFFFF',
            'size': 'lg',
            'weight': 'bold',
            'margin': 'xs',
            'wrap': true,
          },
        ],
      },
      'body': {
        'type': 'box',
        'layout': 'vertical',
        'paddingAll': '16px',
        'contents': bodyContents,
      },
    };

    return sendFlexOrFallbackMessage(
      lineUserId: lineUserId,
      altText: 'รายงานสรุปค่าใช้จ่าย $periodTitle (รวม ฿${fmt.format(totalCost)})',
      flexContents: flexContents,
      fallbackText: fallbackPlainText,
    );
  }

  /// ส่งข้อความ Text แบบกำหนดเองเข้า LINE
  static Future<bool> sendCustomTextMessage({
    required String lineUserId,
    required String text,
  }) async {
    if (_channelAccessToken.isEmpty) {
      debugPrint('LINE_CHANNEL_ACCESS_TOKEN is empty');
      return false;
    }

    final Map<String, dynamic> body = {
      'to': lineUserId,
      'messages': [
        {
          'type': 'text',
          'text': text,
        },
      ],
    };

    try {
      final response = await http.post(
        Uri.parse(_pushUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_channelAccessToken',
        },
        body: jsonEncode(body),
      );

      if (response.statusCode == 200) {
        return true;
      } else {
        debugPrint(
          'LINE push failed (${response.statusCode}): ${response.body}',
        );
        return false;
      }
    } catch (e) {
      debugPrint('Error sending LINE message: $e');
      return false;
    }
  }
}
