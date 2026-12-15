import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../bigbike_catalog_data.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';

class AddMotoPage extends StatefulWidget {
  const AddMotoPage({super.key});

  @override
  State<AddMotoPage> createState() => _AddMotoPageState();
}

class _AddMotoPageState extends State<AddMotoPage> {
  final _formKey = GlobalKey<FormState>();

  String? userId = FirebaseAuth.instance.currentUser?.uid;
  String? brand;
  String? model;
  String? year;
  String? variant;
  String? fuelType;
  String? plateProvince;

  List<String> brands = [];
  List<String> models = [];
  List<String> years = [];

  MotoMaintenanceProfile? _profile;
  bool _loadingProfile = false;
  bool _autoSetupReminders = true;
  bool _saving = false;
  int _formVersion = 0;

  final distanceCtrl = TextEditingController();
  final plateCtrl = TextEditingController();

  List<String> get _supportedFuels =>
      _profile?.specs?.thaiSupportedFuels ?? const [];

  @override
  void initState() {
    super.initState();
    _loadBrands();
  }

  Future<void> _loadBrands() async {
    final snap = await FirebaseFirestore.instance.collection('motodata').get();
    final set = <String>{
      ...snap.docs.map((d) => d.id),
      ...BuiltInBigBikeCatalog.brands,
    };
    final list = set.toList()..sort();
    if (!mounted) return;
    setState(() {
      brands = list;
    });
  }

  Future<void> _loadModels(String brandId) async {
    final version = ++_formVersion;
    setState(() {
      models = [];
      model = null;
      years = [];
      year = null;
      variant = null;
      fuelType = null;
      _profile = null;
      _loadingProfile = false;
    });

    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .get();
    if (!mounted || version != _formVersion) return;

    final list = <String>{
      ...snap.docs.map((d) => d.id),
      ...BuiltInBigBikeCatalog.modelsForBrand(brandId),
    }.toList()..sort();
    setState(() => models = list);
  }

  Future<void> _loadYears(String brandId, String modelId) async {
    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .doc(modelId)
        .collection('years')
        .get();
    final set = <String>{
      ...snap.docs.map((d) => d.id),
      ...BuiltInBigBikeCatalog.yearsForModel(brandId, modelId),
    };
    final list = set.toList()..sort();
    if (!mounted) return;
    setState(() {
      years = list;
      year = null;
      variant = null;
      fuelType = null;
      _profile = null;
    });
  }

  Future<void> _loadSelectedProfile(
    String brandId,
    String modelId,
    String yearId,
  ) async {
    setState(() {
      _loadingProfile = true;
      variant = null;
      _profile = null;
    });

    final profile = await context.read<MotoProvider>().fetchProfileFor(
      brand: brandId,
      model: modelId,
      year: yearId,
    );

    if (!mounted) return;
    final variants = profile.specs?.variants ?? const [];
    final thaiFuels = profile.specs?.thaiSupportedFuels ?? const [];

    setState(() {
      _profile = profile;
      _loadingProfile = false;
      variant = variants.isNotEmpty ? variants.first : null;
      fuelType = thaiFuels.isNotEmpty
          ? MotoSpecs.normalizeLegacyFuelSelection(fuelType, thaiFuels)
          : null;
    });
  }

  Future<void> _saveMoto() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    final uid = userId ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      showAppToast(
        context,
        'ไม่พบข้อมูลผู้ใช้ กรุณาเข้าสู่ระบบใหม่',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);

    final int currentDistance = int.tryParse(distanceCtrl.text.trim()) ?? 0;
    final motoData = <String, dynamic>{
      'brand': brand,
      'model': model,
      'year': year,
      if (variant != null && variant!.isNotEmpty) 'variant': variant,
      if (_profile?.specs != null) 'motoType': _profile!.specs!.motoTypeLabelTh,
      if (_profile?.specs != null) 'engineCc': _profile!.specs!.engineCc,
      'fuelType': fuelType,
      'distance': currentDistance,
      'initialDistance': currentDistance,
      'plate': plateCtrl.text.trim(),
      if (plateProvince != null && plateProvince!.isNotEmpty)
        'plateProvince': plateProvince,
      'legacyNotificationsMigrated': true,
      'createdAt': FieldValue.serverTimestamp(),
    };

    try {
      final motosCol = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos');

      final docRef = await motosCol.add(motoData);

      final autoParts =
          _profile?.defaultAutoSetupParts(variant: variant) ?? const [];
      if (_autoSetupReminders && autoParts.isNotEmpty) {
        final batch = FirebaseFirestore.instance.batch();
        final now = DateTime.now();
        final firstServiceKm = _profile?.specs?.firstServiceKm ?? 1000;

        for (final part in autoParts) {
          final defaultOption = part.supportedOptions.isNotEmpty
              ? part.supportedOptions.first
              : null;
          final nextKm = part.calculateNextKm(
            currentDistance,
            selectedOption: defaultOption,
            firstServiceKm: firstServiceKm,
          );
          final nextDate = part.calculateNextDate(
            now,
            selectedOption: defaultOption,
          );

          final reminderRef = docRef.collection('reminders').doc(part.partId);
          batch.set(reminderRef, {
            'type': part.name,
            'category': 'บริการ',
            'part_id': part.partId,
            'part_category': part.category.name,
            'action_required': part.actionRequired,
            if (defaultOption != null) 'selected_option': defaultOption.grade,
            'price': defaultOption?.estimatedPrice ?? part.estimatedPrice,
            'next_km': nextKm,
            'expiry_date': Timestamp.fromDate(nextDate),
            'is_enabled': true,
            'auto_generated': true,
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });
        }
        await batch.commit();
      }

      final savedMoto = <String, dynamic>{...motoData, 'id': docRef.id};

      if (mounted) {
        final provider = context.read<MotoProvider>();
        if (provider.selectedMoto == null) {
          provider.setMoto(savedMoto);
        } else {
          await provider.loadMotosFromFirestore(uid: uid);
        }
      }

      if (!mounted) return;
      showAppToast(
        context,
        _autoSetupReminders && autoParts.isNotEmpty
            ? 'บันทึกรถและสร้างตารางเช็คระยะ ${autoParts.length} รายการสำเร็จ!'
            : 'บันทึกข้อมูลรถจักรยานยนต์สำเร็จ!',
      );
      Navigator.pop(context, savedMoto);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showAppToast(context, 'เกิดข้อผิดพลาด: $e', isError: true);
      }
    }
  }

  @override
  void dispose() {
    distanceCtrl.dispose();
    plateCtrl.dispose();
    super.dispose();
  }

  InputDecoration _modernInputDecoration(
    AppColors colors, {
    required String labelText,
    String? hintText,
    String? helperText,
    String? suffixText,
    Widget? prefixIcon,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      helperText: helperText,
      helperMaxLines: 2,
      suffixText: suffixText,
      prefixIcon: prefixIcon,
      counterText: '',
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
    );
  }

  Widget _buildSectionCard({
    required AppColors colors,
    required IconData icon,
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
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
                child: Icon(icon, size: 19, color: colors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildLivePreviewBanner(AppColors colors) {
    final hasSelection = brand != null && brand!.isNotEmpty;
    final titleText = hasSelection
        ? [brand, model].where((e) => e != null && e.isNotEmpty).join(' ')
        : 'เพิ่มรถจักรยานยนต์คันใหม่';
    final subParts = <String>[
      if (variant != null && variant!.isNotEmpty) variant!,
      if (year != null && year!.isNotEmpty) 'ปี $year',
      if (_profile?.specs != null)
        '${_profile!.specs!.engineCc.toStringAsFixed(0)} cc',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.primary.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: buildMotoBrandLogo(
              brand,
              size: 30,
              fallbackColor: colors.primary,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titleText,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subParts.isNotEmpty
                      ? subParts.join(' • ')
                      : 'เลือกรุ่นและปีรถเพื่อดึงสเปคและตารางเช็คระยะตรงรุ่นอัตโนมัติ',
                  style: TextStyle(
                    fontSize: 12,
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

  Widget _buildSpecsPreviewCard(AppColors colors) {
    final specs = _profile?.specs;
    if (specs == null) return const SizedBox.shrink();

    final oilText = specs.oilCapacityWithFilterLiters != null
        ? '${specs.oilCapacityLiters} ลิตร (เปลี่ยนกรอง ${specs.oilCapacityWithFilterLiters} ลิตร)'
        : '${specs.oilCapacityLiters} ลิตร';

    final gearOilMl = specs.gearOilCapacityLiters != null
        ? '${(specs.gearOilCapacityLiters! * 1000).round()} มล.'
        : null;

    final psi = specs.tirePressurePsi;

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'สเปคการดูแลประจำรุ่น (${specs.engineCc.toStringAsFixed(0)} cc)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _specChip('ประเภท: ${specs.motoTypeLabelTh}'),
              _specChip('น้ำมันเครื่อง: $oilText'),
              if (gearOilMl != null) _specChip('เฟืองท้าย: $gearOilMl'),
              if (psi != null)
                _specChip('ลมยาง หน้า ${psi.front} / หลัง ${psi.rearSolo} PSI'),
              _specChip(
                specs.hasCoolant
                    ? 'ระบายความร้อนด้วยน้ำ'
                    : 'ระบายความร้อนด้วยอากาศ',
              ),
              if (specs.thaiSupportedFuels.isNotEmpty)
                _specChip('รองรับ: ${specs.thaiSupportedFuels.join(', ')}'),
            ],
          ),
          if (specs.yearNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'ℹ️ ${specs.yearNote}',
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF475569),
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _specChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color(0xFF334155),
        ),
      ),
    );
  }

  Widget _buildAutoSetupCard(AppColors colors) {
    final autoParts =
        _profile?.defaultAutoSetupParts(variant: variant) ?? const [];
    if (autoParts.isEmpty) return const SizedBox.shrink();

    return _buildSectionCard(
      colors: colors,
      icon: Icons.auto_awesome_rounded,
      title: 'ตารางเช็คระยะอัตโนมัติ',
      subtitle: 'สร้างการแจ้งเตือนอะไหล่สำคัญตามคู่มือรถทันทีหลังบันทึก',
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _autoSetupReminders
                  ? colors.primary.withValues(alpha: 0.35)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                activeThumbColor: colors.primary,
                title: Text(
                  'ตั้งค่าเช็คระยะเริ่มต้น (${autoParts.length} รายการ)',
                  style: const TextStyle(
                    fontSize: 13.8,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
                subtitle: const Text(
                  'คำนวณเลขไมล์และวันครบกำหนดรอบถัดไปตามคู่มือรถให้โดยอัตโนมัติ',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                value: _autoSetupReminders,
                onChanged: (v) => setState(() => _autoSetupReminders = v),
              ),
              if (_autoSetupReminders)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: autoParts
                        .map(
                          (p) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              p.name,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final variants = _profile?.specs?.variants ?? const [];

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text(
          'เพิ่มข้อมูลจักรยานยนต์',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildLivePreviewBanner(colors),
              const SizedBox(height: 14),
              _buildSectionCard(
                colors: colors,
                icon: Icons.two_wheeler_rounded,
                title: 'ข้อมูลรุ่นรถจักรยานยนต์',
                subtitle: 'เลือกยี่ห้อ รุ่น และปีที่ผลิตของรถคุณ',
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey('brand_${brands.length}_$brand'),
                    isExpanded: true,
                    decoration: _modernInputDecoration(
                      colors,
                      labelText: 'ยี่ห้อรถจักรยานยนต์',
                    ),
                    initialValue: brand,
                    items: brands
                        .map(
                          (b) => DropdownMenuItem(
                            value: b,
                            child: Row(
                              children: [
                                buildMotoBrandLogo(
                                  b,
                                  size: 22,
                                  fallbackColor: colors.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    b,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      setState(() => brand = v);
                      if (v != null) _loadModels(v);
                    },
                    validator: (v) => v == null ? 'กรุณาเลือกยี่ห้อ' : null,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('model_${models.length}_$model'),
                    isExpanded: true,
                    decoration: _modernInputDecoration(
                      colors,
                      labelText: 'รุ่นรถ',
                      prefixIcon: Icon(
                        Icons.directions_bike_rounded,
                        color: colors.primary,
                        size: 20,
                      ),
                    ),
                    initialValue: model,
                    items: models
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(
                              m,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      setState(() => model = v);
                      if (v != null && brand != null) _loadYears(brand!, v);
                    },
                    validator: (v) => v == null ? 'กรุณาเลือกรุ่น' : null,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('year_${years.length}_$year'),
                    isExpanded: true,
                    decoration: _modernInputDecoration(
                      colors,
                      labelText: 'ปีที่ผลิต (ค.ศ.)',
                      prefixIcon: Icon(
                        Icons.calendar_today_rounded,
                        color: colors.primary,
                        size: 19,
                      ),
                    ),
                    initialValue: year,
                    items: years
                        .map(
                          (y) => DropdownMenuItem(
                            value: y,
                            child: Text(
                              y,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      setState(() => year = v);
                      if (v != null && brand != null && model != null) {
                        _loadSelectedProfile(brand!, model!, v);
                      }
                    },
                    validator: (v) => v == null ? 'กรุณาเลือกปี' : null,
                  ),
                  if (_loadingProfile) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        backgroundColor: colors.primary.withValues(alpha: 0.1),
                        color: colors.primary,
                        minHeight: 3,
                      ),
                    ),
                  ],
                  if (variants.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey('variant_${variants.length}_$variant'),
                      isExpanded: true,
                      itemHeight: null,
                      decoration: _modernInputDecoration(
                        colors,
                        labelText: 'รุ่นย่อย (ระบบเบรก / ระบบส่งกำลัง)',
                        prefixIcon: Icon(
                          Icons.tune_rounded,
                          color: colors.primary,
                          size: 20,
                        ),
                      ),
                      initialValue: variants.contains(variant) ? variant : null,
                      items: variants
                          .map(
                            (vr) => DropdownMenuItem(
                              value: vr,
                              child: Text(
                                vr,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => variant = v),
                      validator: (v) => v == null ? 'กรุณาเลือกรุ่นย่อย' : null,
                    ),
                  ],
                  if (_profile != null && !_profile!.isEmpty)
                    _buildSpecsPreviewCard(colors),
                ],
              ),
              const SizedBox(height: 14),
              _buildSectionCard(
                colors: colors,
                icon: Icons.speed_rounded,
                title: 'ข้อมูลการใช้งานและป้ายทะเบียน',
                subtitle: 'ระบุเชื้อเพลิงหลัก เลขไมล์ปัจจุบัน และทะเบียนรถ',
                children: [
                  Builder(
                    builder: (context) {
                      final supported = _supportedFuels;
                      final validValue = supported.contains(fuelType)
                          ? fuelType
                          : null;
                      return DropdownButtonFormField<String>(
                        key: ValueKey(
                          'fuel_${year}_${supported.join('|')}_$validValue',
                        ),
                        isExpanded: true,
                        decoration: _modernInputDecoration(
                          colors,
                          labelText: 'เชื้อเพลิงหลัก',
                          helperText: _profile == null
                              ? 'กรุณาเลือกยี่ห้อ รุ่น และปีรถก่อน เพื่อดึงเชื้อเพลิงที่รถรองรับจริง'
                              : 'แสดงเฉพาะเชื้อเพลิงที่รถรุ่นนี้รองรับตามคู่มือ',
                          prefixIcon: Icon(
                            Icons.local_gas_station_outlined,
                            color: colors.primary,
                            size: 20,
                          ),
                        ),
                        hint: Text(
                          _loadingProfile
                              ? 'กำลังดึงข้อมูลเชื้อเพลิงที่รองรับ...'
                              : (supported.isEmpty
                                    ? 'เลือกรุ่นและปีรถก่อน'
                                    : 'เลือกเชื้อเพลิงหลัก'),
                        ),
                        initialValue: validValue,
                        items: supported
                            .map(
                              (f) => DropdownMenuItem<String>(
                                value: f,
                                child: Text(
                                  f,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: supported.isEmpty
                            ? null
                            : (v) => setState(() => fuelType = v),
                        validator: (v) =>
                            v == null ? 'กรุณาเลือกเชื้อเพลิงหลัก' : null,
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: distanceCtrl,
                    maxLength: 6,
                    decoration: _modernInputDecoration(
                      colors,
                      labelText: 'ระยะทางปัจจุบันบนหน้าปัด',
                      hintText: 'เช่น 12500',
                      suffixText: 'กม.',
                      prefixIcon: Icon(
                        Icons.speed_rounded,
                        color: colors.primary,
                        size: 20,
                      ),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'กรุณากรอกระยะทางปัจจุบัน';
                      }
                      final parsed = int.tryParse(v.trim());
                      if (parsed == null || parsed < 0 || parsed > 999999) {
                        return 'กรุณากรอกตัวเลขระยะทาง 0–999,999 กม.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: plateCtrl,
                    maxLength: 15,
                    decoration: _modernInputDecoration(
                      colors,
                      labelText: 'เลขป้ายทะเบียน',
                      hintText: 'เช่น 1กข 1234 หรือ กข 999',
                      prefixIcon: Icon(
                        Icons.badge_outlined,
                        color: colors.primary,
                        size: 20,
                      ),
                    ),
                    keyboardType: TextInputType.text,
                    inputFormatters: [
                      FilteringTextInputFormatter.deny(RegExp(r'[\n\r\t]')),
                      LengthLimitingTextInputFormatter(15),
                    ],
                    validator: (v) {
                      final trimmed = (v ?? '').trim();
                      if (trimmed.isEmpty) return 'กรุณากรอกป้ายทะเบียน';
                      if (trimmed.length < 2 ||
                          !RegExp(r'[0-9ก-ฮA-Za-z]').hasMatch(trimmed)) {
                        return 'รูปแบบป้ายทะเบียนไม่ถูกต้อง (เช่น 1กข 1234)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  ThaiProvinceDropdownField(
                    initialProvince: plateProvince,
                    onChanged: (prov) => plateProvince = prov,
                  ),
                ],
              ),
              if (_profile != null && !_profile!.isEmpty) ...[
                const SizedBox(height: 14),
                _buildAutoSetupCard(colors),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _saveMoto,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: colors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline_rounded),
                  label: Text(
                    _saving ? 'กำลังบันทึก...' : 'บันทึกข้อมูลรถจักรยานยนต์',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
