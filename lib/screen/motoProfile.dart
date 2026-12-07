import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:moto/moto_provider.dart';
import 'package:moto/screen/BaseLayout.dart';
import 'package:moto/screen/home.dart';
import 'package:provider/provider.dart';

import '../motorcycle_catalog_model.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'addMoto.dart';
import 'editMoto.dart';
import 'empty_state_card.dart';
import 'uiverse_loader.dart';

class MotoProfilePage extends StatefulWidget {
  final bool allowBack;

  const MotoProfilePage({super.key, this.allowBack = false});

  @override
  State<MotoProfilePage> createState() => _MotoProfilePageState();
}

class _MotoProfilePageState extends State<MotoProfilePage> {
  final NumberFormat _numFmt = NumberFormat('#,###');

  Future<List<Map<String, dynamic>>> fetchMotoData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return [];

    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('motos')
        .get();

    return snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList();
  }

  Future<void> _openAddMoto() async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const AddMotoPage()),
    );
    if (result != null && mounted) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        await context.read<MotoProvider>().loadMotosFromFirestore(uid: uid);
      }
      if (mounted) setState(() {});
    }
  }

  Future<void> _openEditMoto(Map<String, dynamic> moto) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditMotoPage(motoId: moto['id'], existingData: moto),
      ),
    );
    if (mounted) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        await context.read<MotoProvider>().loadMotosFromFirestore(uid: uid);
      }
      if (mounted) setState(() {});
    }
  }

  void _selectMoto(Map<String, dynamic> moto) {
    context.read<MotoProvider>().setMoto(moto);
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => const BaseLayout(body: HomeScreen(), activeIndex: 0),
      ),
      (route) => false,
    );
  }

  String _formatDistance(dynamic rawDistance) {
    if (rawDistance == null) return '0 กม.';
    final numVal = rawDistance is num
        ? rawDistance.toInt()
        : int.tryParse(rawDistance.toString().replaceAll(',', '').trim());
    if (numVal == null) return '$rawDistance กม.';
    return '${_numFmt.format(numVal)} กม.';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final selectedMotoId = context
        .watch<MotoProvider>()
        .selectedMoto?['id']
        ?.toString();

    return PopScope(
      canPop: widget.allowBack,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text(
            'ข้อมูลจักรยานยนต์ของฉัน',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
          backgroundColor: colors.appBarBg,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: widget.allowBack
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_ios_rounded, size: 20),
                  onPressed: () => Navigator.pop(context),
                )
              : null,
        ),
        body: RefreshIndicator(
          color: colors.primary,
          backgroundColor: colors.surface,
          onRefresh: () async {
            final uid = FirebaseAuth.instance.currentUser?.uid;
            if (uid != null) {
              await context.read<MotoProvider>().loadMotosFromFirestore(
                uid: uid,
              );
            }
            if (mounted) setState(() {});
          },
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: fetchMotoData(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Center(child: UiverseLoader());
              }

              final motos = snapshot.data ?? [];

              if (motos.isEmpty) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 40, 20, 96),
                  children: [
                    AppEmptyStateCard(
                      colors: colors,
                      icon: Icons.two_wheeler_rounded,
                      title: 'ยังไม่มีข้อมูลจักรยานยนต์ของคุณ',
                      subtitle:
                          'เพิ่มรถคันโปรดเพื่อเริ่มใช้งานตารางเช็คระยะเฉพาะรุ่น แจ้งเตือนต่อเอกสาร และสรุปค่าใช้จ่ายการดูแลครบในที่เดียว',
                      actionLabel: 'เพิ่มจักรยานยนต์คันแรก',
                      actionIcon: Icons.add_rounded,
                      onAction: _openAddMoto,
                    ),
                  ],
                );
              }

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                children: [
                  _buildGarageHeaderBanner(motos.length, colors),
                  const SizedBox(height: 14),
                  ...motos.map((moto) {
                    final isSelected =
                        selectedMotoId != null &&
                        selectedMotoId == moto['id']?.toString();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _buildMotoCard(
                        moto: moto,
                        isSelected: isSelected,
                        colors: colors,
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: colors.primary,
          foregroundColor: Colors.white,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          onPressed: _openAddMoto,
          icon: const Icon(Icons.add_rounded, size: 22),
          label: const Text(
            'เพิ่มรถจักรยานยนต์',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
          ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      ),
    );
  }

  Widget _buildGarageHeaderBanner(int count, AppColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.primary.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(Icons.garage_rounded, color: colors.primary, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'โรงรถของฉัน ($count คัน)',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'แตะการ์ดเพื่อสลับรถที่ต้องการใช้งาน หรือกดไอคอนดินสอเพื่อแก้ไข',
                  style: TextStyle(
                    fontSize: 12.2,
                    color: colors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMotoCard({
    required Map<String, dynamic> moto,
    required bool isSelected,
    required AppColors colors,
  }) {
    final brand = (moto['brand'] ?? 'ไม่ระบุยี่ห้อ').toString().trim();
    final model = (moto['model'] ?? '-').toString().trim();
    final variant = (moto['variant'] ?? '').toString().trim();
    final year = (moto['year'] ?? '-').toString().trim();
    final distanceLabel = _formatDistance(moto['distance']);
    final typeLabel = MotoSpecs.inferMotoTypeFromMap(moto);
    final cc = (moto['engineCc'] as num?)?.toDouble();
    final fuelType = (moto['fuelType'] ?? '').toString().trim();

    final subtitleParts = <String>[if (variant.isNotEmpty) variant, 'ปี $year'];

    final specParts = <String>[
      if (typeLabel.isNotEmpty) typeLabel,
      if (cc != null && cc > 0) '${cc.toStringAsFixed(0)} cc',
    ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _selectMoto(moto),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? colors.primary
                  : Colors.grey.withValues(alpha: 0.18),
              width: isSelected ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? colors.primary.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.04),
                blurRadius: isSelected ? 16 : 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colors.primary.withValues(alpha: 0.09)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: isSelected
                            ? colors.primary.withValues(alpha: 0.22)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: buildMotoBrandLogo(
                      brand,
                      size: 32,
                      fallbackColor: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isSelected) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 5),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 13,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'กำลังใช้งานอยู่',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        Text(
                          '$brand $model',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitleParts.join(' • '),
                          style: TextStyle(
                            fontSize: 12.8,
                            fontWeight: FontWeight.w500,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _openEditMoto(moto),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 19,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 112,
                    child: ThaiMotoLicensePlate(
                      plate: moto['plate'],
                      province: moto['plateProvince'],
                      compact: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildInfoPill(
                          icon: Icons.speed_rounded,
                          label: distanceLabel,
                          bgColor: colors.primary.withValues(alpha: 0.07),
                          borderColor: colors.primary.withValues(alpha: 0.16),
                          textColor: colors.primary,
                          iconColor: colors.primary,
                          isBold: true,
                        ),
                        if (specParts.isNotEmpty)
                          _buildInfoPill(
                            icon: Icons.two_wheeler_rounded,
                            label: specParts.join(' • '),
                            bgColor: const Color(0xFFF8FAFC),
                            borderColor: const Color(0xFFE2E8F0),
                            textColor: const Color(0xFF475569),
                            iconColor: const Color(0xFF64748B),
                          ),
                        if (fuelType.isNotEmpty)
                          _buildInfoPill(
                            icon: Icons.local_gas_station_outlined,
                            label: fuelType,
                            bgColor: const Color(0xFFF8FAFC),
                            borderColor: const Color(0xFFE2E8F0),
                            textColor: const Color(0xFF475569),
                            iconColor: const Color(0xFF64748B),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoPill({
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color borderColor,
    required Color textColor,
    required Color iconColor,
    bool isBold = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14.5, color: iconColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.2,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
