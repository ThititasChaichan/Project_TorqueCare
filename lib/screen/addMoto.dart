import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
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

  final fuelTypes = ['เบนซิน', 'แก๊สโซฮอล์', 'ดีเซล', 'ไฟฟ้า', 'อื่นๆ'];

  @override
  void initState() {
    super.initState();
    _loadBrands();
  }

  Future<void> _loadBrands() async {
    final snap = await FirebaseFirestore.instance.collection('motodata').get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted) return;
    setState(() {
      brands = list;
    });
  }

  /*Future<void> _loadModels(String brandId) async {
    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted) return;
    setState(() {
      models = list;
      model = null;
      years = [];
      year = null;
      variant = null;
      _profile = null;
    });
  }*/

  Future<void> _loadModels(String brandId) async {
    final version = ++_formVersion;
    setState(() {
      model = null;
      models = [];
      years = [];
      year = null;
      variant = null;
      _profile = null;
      _loadingProfile = false;
    });

    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted || version != _formVersion) return;
    setState(() => models = list);
  }

  Future<void> _loadYears(String brandId, String modelId) async {
    final version = ++_formVersion;
    setState(() {
      years = [];
      year = null;
      variant = null;
      _profile = null;
      _loadingProfile = false;
    });

    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .doc(modelId)
        .collection('years')
        .get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted || version != _formVersion) return;
    setState(() => years = list);
  }

  Future<void> _loadSelectedProfile(
    String brandId,
    String modelId,
    String yearId,
  ) async {
    final version = ++_formVersion;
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

    if (!mounted || version != _formVersion) return;
    final variants = profile.specs?.variants ?? const [];
    final supportedFuels = profile.specs?.supportedFuels ?? const [];

    setState(() {
      _profile = profile;
      _loadingProfile = false;
      variant = variants.isNotEmpty ? variants.first : null;
      if (fuelType == null && supportedFuels.isNotEmpty) {
        final joined = supportedFuels.join(' ').toLowerCase();
        if (joined.contains('gasohol') || joined.contains('e20')) {
          fuelType = 'แก๊สโซฮอล์';
        } else if (joined.contains('electric')) {
          fuelType = 'ไฟฟ้า';
        }
      }
    });
  }

  Future<void> _saveMoto() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    final uid = userId ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ไม่พบข้อมูลผู้ใช้ กรุณาเข้าสู่ระบบใหม่')),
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
      'fuelType': fuelType,
      'distance': currentDistance,
      'plate': plateCtrl.text.trim(),
      if (plateProvince != null && plateProvince!.isNotEmpty)
        'plateProvince': plateProvince,
      'createdAt': FieldValue.serverTimestamp(),
    };

    try {
      final motosCol = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos');

      final docRef = await motosCol.add(motoData);

      // สร้างรายการแจ้งเตือนสำคัญเริ่มต้นตามคู่มือรถ (ถ้าผู้ใช้เปิดไว้)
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _autoSetupReminders && autoParts.isNotEmpty
                ? 'บันทึกรถและสร้างตารางเช็คระยะ ${autoParts.length} รายการสำเร็จ!'
                : 'บันทึกสำเร็จ!',
          ),
        ),
      );
      Navigator.pop(context, savedMoto);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('เกิดข้อผิดพลาด: $e')));
      }
    }
  }

  @override
  void dispose() {
    distanceCtrl.dispose();
    plateCtrl.dispose();
    super.dispose();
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
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 6),
              Text(
                'สเปคการดูแลประจำรุ่น (${specs.engineCc.toStringAsFixed(0)} cc)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: colors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _specChip('น้ำมันเครื่อง: $oilText'),
              if (gearOilMl != null) _specChip('เฟืองท้าย: $gearOilMl'),
              if (psi != null)
                _specChip('ลมยาง หน้า ${psi.front} / หลัง ${psi.rearSolo} PSI'),
              _specChip(
                specs.hasCoolant
                    ? 'ระบายความร้อนด้วยน้ำ'
                    : 'ระบายความร้อนด้วยอากาศ',
              ),
            ],
          ),
          if (specs.yearNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'ℹ️ ${specs.yearNote}',
              style: TextStyle(fontSize: 12, color: Colors.grey[800]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _specChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget _buildAutoSetupCard(AppColors colors) {
    final autoParts =
        _profile?.defaultAutoSetupParts(variant: variant) ?? const [];
    if (autoParts.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _autoSetupReminders
              ? colors.primary.withValues(alpha: 0.4)
              : Colors.grey.shade300,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            activeThumbColor: colors.primary,
            title: Text(
              'ตั้งค่าตารางเช็คระยะสำคัญอัตโนมัติ (${autoParts.length} รายการ)',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            subtitle: const Text(
              'คำนวณกิโลเมตรและวันครบกำหนดรอบถัดไปตามคู่มือรถให้อัตโนมัติ',
              style: TextStyle(fontSize: 12),
            ),
            value: _autoSetupReminders,
            onChanged: (v) => setState(() => _autoSetupReminders = v),
          ),
          if (_autoSetupReminders)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: autoParts
                    .map(
                      (p) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.name,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final variants = _profile?.specs?.variants ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('เพิ่มข้อมูลจักรยานยนต์')),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.only(top: 8),
            children: [
              /// Brand
              DropdownButtonFormField<String>(
                key: ValueKey('brand_${brands.length}_$brand'),
                decoration: InputDecoration(
                  labelText: 'ยี่ห้อ',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                initialValue: brand,
                items: brands
                    .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                    .toList(),
                onChanged: (v) {
                  setState(() => brand = v);
                  if (v != null) _loadModels(v);
                },
                validator: (v) => v == null ? 'กรุณาเลือกยี่ห้อ' : null,
              ),

              /// Model
              DropdownButtonFormField<String>(
                //key: ValueKey('model_${models.length}_$model'),
                key: ValueKey('model_${_formVersion}_$brand'),
                decoration: InputDecoration(
                  labelText: 'รุ่น',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                initialValue: model,
                items: models
                    .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                    .toList(),
                onChanged: (v) {
                  setState(() => model = v);
                  if (v != null && brand != null) _loadYears(brand!, v);
                },
                validator: (v) => v == null ? 'กรุณาเลือกรุ่น' : null,
              ),

              /// Year
              DropdownButtonFormField<String>(
                //key: ValueKey('year_${years.length}_$year'),
                key: ValueKey('year_${_formVersion}_$model'),
                decoration: InputDecoration(
                  labelText: 'ปี',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                initialValue: year,
                items: years
                    .map((y) => DropdownMenuItem(value: y, child: Text(y)))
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
                LinearProgressIndicator(
                  backgroundColor: Colors.transparent,
                  color: colors.primary,
                ),
              ],

              /// Variant (แสดงเฉพาะรุ่นที่มีรุ่นย่อยดูแลต่างกัน เช่น ABS/CBS หรือ Standard/Tech MAX)
              if (variants.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  key: ValueKey('variant_${variants.length}_$variant'),
                  decoration: InputDecoration(
                    labelText: 'รุ่นย่อย (ระบบเบรก / ระบบส่งกำลัง)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  initialValue: variants.contains(variant) ? variant : null,
                  items: variants
                      .map((vr) => DropdownMenuItem(value: vr, child: Text(vr)))
                      .toList(),
                  onChanged: (v) => setState(() => variant = v),
                  validator: (v) => v == null ? 'กรุณาเลือกรุ่นย่อย' : null,
                ),
              ],

              if (_profile != null && !_profile!.isEmpty)
                _buildSpecsPreviewCard(colors),

              /// Fuel type
              DropdownButtonFormField<String>(
                key: ValueKey('fuel_$fuelType'),
                decoration: InputDecoration(
                  labelText: 'ชนิดเชื้อเพลิง',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                initialValue: fuelType,
                items: fuelTypes
                    .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                    .toList(),
                onChanged: (v) => setState(() => fuelType = v),
                validator: (v) => v == null ? 'กรุณาเลือกชนิดเชื้อเพลิง' : null,
              ),

              /// Distance
              TextFormField(
                controller: distanceCtrl,
                maxLength: 9,
                onChanged: (_) => setState(() {}), // เพิ่ม
                decoration: InputDecoration(
                  labelText: 'ระยะทางปัจจุบัน (กม.)',
                  counterText: '',
                  suffixText: '${distanceCtrl.text.length}/9',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (v) =>
                    v == null || v.isEmpty ? 'กรุณากรอกระยะทาง' : null,
              ),

              /// Plate
              TextFormField(
                controller: plateCtrl,
                maxLength: 15,
                onChanged: (_) => setState(() {}), // เพิ่ม
                decoration: InputDecoration(
                  labelText: 'เลขป้ายทะเบียน (เช่น 1กข 1234)',
                  counterText: '',
                  suffixText: '${plateCtrl.text.length}/15',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                keyboardType: TextInputType.text,
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'กรุณากรอกป้ายทะเบียน'
                    : null,
              ),

              /// Plate Province (Searchable Dropdown)
              ThaiProvinceDropdownField(
                initialProvince: plateProvince,
                onChanged: (prov) => plateProvince = prov,
              ),

              if (_profile != null && !_profile!.isEmpty)
                _buildAutoSetupCard(colors),

              ElevatedButton(
                onPressed: _saving ? null : _saveMoto,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: colors.primary,
                  foregroundColor: Colors.white,
                ),
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text('บันทึก'),
              ),
            ].withGap(18),
          ),
        ),
      ),
    );
  }
}

extension GapList on List<Widget> {
  List<Widget> withGap(double gap) {
    final result = <Widget>[];
    for (var i = 0; i < length; i++) {
      if (i > 0) result.add(SizedBox(height: gap));
      result.add(this[i]);
    }
    return result;
  }
}
