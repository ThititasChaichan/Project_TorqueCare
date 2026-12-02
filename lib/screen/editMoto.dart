import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'package:moto/moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';

class EditMotoPage extends StatefulWidget {
  final String motoId;
  final Map<String, dynamic>? existingData;

  const EditMotoPage({super.key, required this.motoId, this.existingData});

  @override
  State<EditMotoPage> createState() => _EditMotoPageState();
}

class _EditMotoPageState extends State<EditMotoPage> {
  Map<String, dynamic>? existingData;

  final _formKey = GlobalKey<FormState>();

  String? brand;
  String? model;
  String? year;
  String? variant;
  String? fuelType;
  String? plateProvince;

  List<String> brands = [];
  List<String> models = [];
  List<String> years = [];
  final fuelTypes = ['เบนซิน', 'แก๊สโซฮอล์', 'ดีเซล', 'ไฟฟ้า', 'อื่นๆ'];

  MotoMaintenanceProfile? _profile;
  bool _loadingProfile = false;

  late TextEditingController distanceCtrl;
  late TextEditingController plateController;

  bool _loading = false;

  @override
  void initState() {
    super.initState();
    distanceCtrl = TextEditingController();
    plateController = TextEditingController();
    _loadBrands();

    if (widget.existingData != null) {
      existingData = Map<String, dynamic>.from(widget.existingData!);
      _applyExisting();
    } else {
      fetchExistingData();
    }
  }

  void _applyExisting() {
    brand = existingData?['brand'];
    model = existingData?['model'];
    year = existingData?['year']?.toString();
    variant = existingData?['variant']?.toString();
    fuelType = existingData?['fuelType'];
    distanceCtrl.text = (existingData?['distance'] ?? '').toString();
    plateController.text = existingData?['plate'] ?? '';
    plateProvince = existingData?['plateProvince']?.toString();

    if (brand != null) {
      _loadModels(brand!).then((_) async {
        if (model != null && models.contains(model)) {
          await _loadYears(brand!, model!);
          if (year != null && !years.contains(year)) {
            year = null;
          } else if (year != null) {
            await _loadSelectedProfile(
              brand!,
              model!,
              year!,
              preserveVariant: variant,
            );
          }
        }
        if (mounted) setState(() {});
      });
    } else {
      if (mounted) setState(() {});
    }
  }

  Future<void> _loadBrands() async {
    final snap = await FirebaseFirestore.instance.collection('motodata').get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted) return;
    setState(() {
      brands = list;
    });
  }

  Future<void> _loadModels(String brandId) async {
    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted) return;
    setState(() {
      models = list;
      if (model != null && !models.contains(model)) model = null;
    });
  }

  Future<void> _loadYears(String brandId, String modelId) async {
    final snap = await FirebaseFirestore.instance
        .collection('motodata')
        .doc(brandId)
        .collection('models')
        .doc(modelId)
        .collection('years')
        .get();
    final list = snap.docs.map((d) => d.id).toList()..sort();
    if (!mounted) return;
    setState(() {
      years = list;
      if (year != null && !years.contains(year)) year = null;
    });
  }

  Future<void> _loadSelectedProfile(
    String brandId,
    String modelId,
    String yearId, {
    String? preserveVariant,
  }) async {
    if (!mounted) return;
    setState(() => _loadingProfile = true);

    final profile = await context.read<MotoProvider>().fetchProfileFor(
      brand: brandId,
      model: modelId,
      year: yearId,
    );

    if (!mounted) return;
    final variants = profile.specs?.variants ?? const [];
    setState(() {
      _profile = profile;
      _loadingProfile = false;
      if (variants.isEmpty) {
        variant = null;
      } else if (preserveVariant != null && variants.contains(preserveVariant)) {
        variant = preserveVariant;
      } else if (variant == null || !variants.contains(variant)) {
        variant = variants.first;
      }
    });
  }

  Future<void> fetchExistingData() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() => _loading = true);
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(widget.motoId)
          .get();

      if (doc.exists) {
        existingData = Map<String, dynamic>.from(doc.data() ?? {});
        existingData!['id'] = doc.id;
        _applyExisting();
      }
    } catch (_) {
      // ignore
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate()) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    setState(() => _loading = true);

    final firestoreUpdate = <String, dynamic>{
      'brand': brand,
      'model': model,
      'year': year,
      'variant': (variant != null && variant!.isNotEmpty)
          ? variant
          : FieldValue.delete(),
      'fuelType': fuelType,
      'distance': int.tryParse(distanceCtrl.text.trim()) ?? 0,
      'plate': plateController.text.trim(),
      'plateProvince': (plateProvince != null && plateProvince!.isNotEmpty)
          ? plateProvince
          : FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(widget.motoId)
          .update(firestoreUpdate);

      final updatedMoto = <String, dynamic>{
        ...?existingData,
        'brand': brand,
        'model': model,
        'year': year,
        'fuelType': fuelType,
        'distance': int.tryParse(distanceCtrl.text.trim()) ?? 0,
        'plate': plateController.text.trim(),
        'id': widget.motoId,
      };
      if (plateProvince != null && plateProvince!.isNotEmpty) {
        updatedMoto['plateProvince'] = plateProvince;
      } else {
        updatedMoto.remove('plateProvince');
      }
      if (variant != null && variant!.isNotEmpty) {
        updatedMoto['variant'] = variant;
      } else {
        updatedMoto.remove('variant');
      }

      if (mounted) {
        try {
          final provider = context.read<MotoProvider>();
          if (provider.selectedMoto == null ||
              provider.selectedMoto?['id'] == widget.motoId) {
            provider.setMoto(updatedMoto);
          } else {
            await provider.loadMotosFromFirestore(uid: uid);
          }
        } catch (_) {}

        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('บันทึกเรียบร้อย')));
        Navigator.pop(context, updatedMoto);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('บันทึกไม่สำเร็จ: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteMoto() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content: const Text(
          'คุณต้องการลบรถคันนี้จริงหรือไม่? การกระทำนี้ไม่สามารถย้อนกลับได้',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('ลบ', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _loading = true);
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(widget.motoId)
          .delete();

      if (mounted) {
        try {
          final provider = context.read<MotoProvider>();
          if (provider.selectedMoto?['id'] == widget.motoId) {
            provider.setMoto(null);
          }
          await provider.loadMotosFromFirestore(uid: uid);
        } catch (_) {}
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('ลบข้อมูลรถเรียบร้อย')));
        Navigator.of(context).pop({'deleted': true, 'id': widget.motoId});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('ลบไม่สำเร็จ: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    distanceCtrl.dispose();
    plateController.dispose();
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
              Expanded(
                child: Text(
                  'สเปคการดูแลประจำรุ่น (${specs.engineCc.toStringAsFixed(0)} cc)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: colors.primary,
                  ),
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
                specs.hasCoolant ? 'ระบายความร้อนด้วยน้ำ' : 'ระบายความร้อนด้วยอากาศ',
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

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final variants = _profile?.specs?.variants ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('แก้ไขข้อมูลจักรยานยนต์'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'ลบรถ',
            icon: const Icon(Icons.delete),
            onPressed: _deleteMoto,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(24.0),
              child: Form(
                key: _formKey,
                child: ListView(
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey('brand_${brands.length}_$brand'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'ยี่ห้อ',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      initialValue: brands.contains(brand) ? brand : null,
                      items: brands
                          .map(
                            (b) => DropdownMenuItem(value: b, child: Text(b)),
                          )
                          .toList(),
                      onChanged: (v) {
                        setState(() {
                          brand = v;
                          model = null;
                          year = null;
                          variant = null;
                          _profile = null;
                          years = [];
                        });
                        if (v != null) _loadModels(v);
                      },
                      validator: (v) => v == null ? 'กรุณาเลือกยี่ห้อ' : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      key: ValueKey('model_${models.length}_$model'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'รุ่น',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      initialValue: models.contains(model) ? model : null,
                      items: models
                          .map(
                            (m) => DropdownMenuItem(value: m, child: Text(m)),
                          )
                          .toList(),
                      onChanged: (v) {
                        setState(() {
                          model = v;
                          year = null;
                          variant = null;
                          _profile = null;
                        });
                        if (v != null && brand != null) _loadYears(brand!, v);
                      },
                      validator: (v) => v == null ? 'กรุณาเลือกรุ่น' : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      key: ValueKey('year_${years.length}_$year'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'ปี',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      initialValue: years.contains(year) ? year : null,
                      items: years
                          .map(
                            (y) => DropdownMenuItem(value: y, child: Text(y)),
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
                    const SizedBox(height: 16),

                    if (_loadingProfile) ...[
                      LinearProgressIndicator(
                        backgroundColor: Colors.transparent,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (variants.isNotEmpty) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey('variant_${variants.length}_$variant'),
                        isExpanded: true,
                        itemHeight: null,
                        decoration: InputDecoration(
                          labelText: 'รุ่นย่อย (ระบบเบรก / ระบบส่งกำลัง)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        initialValue: variants.contains(variant)
                            ? variant
                            : null,
                        items: variants
                            .map(
                              (vr) =>
                                  DropdownMenuItem(value: vr, child: Text(vr)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => variant = v),
                        validator: (v) =>
                            v == null ? 'กรุณาเลือกรุ่นย่อย' : null,
                      ),
                      const SizedBox(height: 16),
                    ],

                    if (_profile != null && !_profile!.isEmpty)
                      _buildSpecsPreviewCard(colors),

                    DropdownButtonFormField<String>(
                      key: ValueKey('fuel_$fuelType'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'ชนิดเชื้อเพลิง',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      initialValue: fuelTypes.contains(fuelType)
                          ? fuelType
                          : null,
                      items: fuelTypes
                          .map(
                            (f) => DropdownMenuItem(value: f, child: Text(f)),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => fuelType = v),
                      validator: (v) =>
                          v == null ? 'กรุณาเลือกชนิดเชื้อเพลิง' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: distanceCtrl,
                      maxLength: 9,
                      decoration: InputDecoration(
                        labelText: 'ระยะทาง (กม.)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      validator: (v) =>
                          v == null || v.isEmpty ? 'กรุณากรอกระยะทาง' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: plateController,
                      maxLength: 15,
                      decoration: InputDecoration(
                        labelText: 'เลขป้ายทะเบียน (เช่น 1กข 1234)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      keyboardType: TextInputType.text,
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'กรุณากรอกป้ายทะเบียน'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    ThaiProvinceDropdownField(
                      initialProvince: plateProvince,
                      isRequired: false,
                      onChanged: (prov) => plateProvince = prov,
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _saveChanges,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('บันทึก'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
