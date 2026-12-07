import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:moto/line_notification_service.dart';
import 'package:moto/notification_service.dart';

class TestNotiButton extends StatelessWidget {
  const TestNotiButton({super.key});

  Future<void> _handleTestNoti(BuildContext context) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('กรุณาเข้าสู่ระบบก่อนใช้งาน')),
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('กำลังตรวจสอบรายการและส่งการ์ดแจ้งเตือนเข้า LINE...'),
        ),
      );

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (!userDoc.exists || userDoc.data()?['isLineLinked'] != true) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('ยังไม่ได้ผูกบัญชี LINE กรุณากดผูกบัญชีก่อน'),
            ),
          );
        }
        return;
      }

      final result = await NotificationService().checkAndSendLineNotifications(
        force: true,
      );

      final count = result['count'] as int?;
      if (count != null && count > 0) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'ส่งการ์ดแจ้งเตือน $count รายการเข้า LINE เรียบร้อยแล้ว',
              ),
              backgroundColor: const Color(0xFF06C755),
            ),
          );
        }
      } else {
        final lineUserId = userDoc.data()?['lineUserId']?.toString();
        if (context.mounted && lineUserId != null && lineUserId.isNotEmpty) {
          final sendDemo = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text('ยังไม่มีรายการถึงกำหนดในขณะนี้'),
              content: const Text(
                'ขณะนี้ยังไม่มีเอกสารหรือบริการที่ใกล้ถึงกำหนดใน 7 วัน หรือ 500 กม.\n\nต้องการส่งการ์ดตัวอย่างรูปแบบใหม่เข้า LINE เพื่อตรวจสอบหน้าตาการแจ้งเตือนหรือไม่?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('ยกเลิก'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06C755),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('ส่งการ์ดตัวอย่าง'),
                ),
              ],
            ),
          );

          if (sendDemo == true) {
            await LineNotificationService.sendExpirationSummary(
              lineUserId: lineUserId,
              items: [
                {
                  'type': 'ถ่ายน้ำมันเครื่อง',
                  'motoLabel': 'Honda Giorno+ (1กข 9999)',
                  'detailText': 'รอบกำหนด 4,000 กม.',
                  'statusText': 'เกินระยะ 120 กม.',
                  'isOverdue': true,
                },
                {
                  'type': 'พ.ร.บ.',
                  'motoLabel': 'Honda Giorno+ (1กข 9999)',
                  'detailText': 'ครบกำหนด 5 ธ.ค. 69',
                  'statusText': 'อีก 3 วัน',
                  'isOverdue': false,
                },
                {
                  'type': 'ใบขับขี่',
                  'motoLabel': '',
                  'detailText': 'ครบกำหนด 9 ธ.ค. 69',
                  'statusText': 'อีก 7 วัน',
                  'isOverdue': false,
                },
              ],
            );

            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('ส่งการ์ดตัวอย่างเข้า LINE เรียบร้อยแล้ว'),
                  backgroundColor: Color(0xFF06C755),
                ),
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error in Test Noti: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('เกิดข้อผิดพลาด: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: () => _handleTestNoti(context),
      icon: const Icon(Icons.notifications_active_outlined),
      label: const Text(
        'ทดสอบส่งการ์ดแจ้งเตือนผ่าน LINE',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF06C755),
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
