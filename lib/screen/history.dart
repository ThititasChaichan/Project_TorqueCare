import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../theme/app_theme.dart';
import 'addPaperNoti.dart';
import 'addServiceNoti.dart';
import 'widget.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final moto = context.watch<MotoProvider>().selectedMoto;
    final String motoId = moto?['id'] ?? '';
    final String motoLabel = moto != null
        ? '${moto['brand'] ?? ''} ${moto['model'] ?? ''}'.trim()
        : '';

    final List<Map<String, dynamic>> menuItems = [
      {"icon": Icons.description_rounded, "text": "เอกสาร"},
      {"icon": Icons.build_rounded, "text": "งานบริการ"},
    ];

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          // เนื้อหาหลัก
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 400),
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: colors.primary.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.history_rounded,
                        size: 32,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'ประวัติการบำรุงรักษา',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'บันทึกและประวัติการซ่อมบำรุงย้อนหลังของรถคุณ\n(กำลังพัฒนา)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade600,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Positioned.fill(
            child: ExpandableFab(
              menuItems: menuItems,
              onItemSelected: (index) {
                if (index == 0) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddPaperNotificationScreen(
                        motoId: motoId,
                        motoLabel: motoLabel,
                      ),
                    ),
                  );
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddServiceNotificationScreen(
                        motoId: motoId,
                        motoLabel: motoLabel,
                      ),
                    ),
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
