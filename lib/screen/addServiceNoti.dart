import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../theme/app_theme.dart';

class AddServiceNotificationScreen extends StatefulWidget {
  final String motoId;
  final String motoLabel;
  final Map<String, dynamic>? existingData;
  final String? docPath;

  const AddServiceNotificationScreen({
    super.key,
    required this.motoId,
    required this.motoLabel,
    this.existingData,
    this.docPath,
  });

  @override
  State<AddServiceNotificationScreen> createState() =>
      _AddServiceNotificationScreenState();
}

class _AddServiceNotificationScreenState
    extends State<AddServiceNotificationScreen> {
  static const String _kCustomServiceSentinel = '➕ อื่นๆ (พิมพ์ระบุรายการเอง)';

  final _formKey = GlobalKey<FormState>();
  final _customServiceCtrl = TextEditingController();
  final _customPartSpecCtrl = TextEditingController();

  bool _loading = false;
  bool _loadingCatalog = false;
  bool _checkingExisting = false;

  String? _detectedDocPath;
  String? get _effectiveDocPath => widget.docPath ?? _detectedDocPath;
  bool get _isEditMode => _effectiveDocPath != null;

  MotoMaintenanceProfile? _profile;
  String? _motoVariant;
  int _motoDistance = 0;

  String? _selectedServiceType;
  MaintenancePart? _matchedPart;
  PartOption? _selectedOption;
  bool _useCustomPartSpec = false;

  double? _selectedPrice;
  DateTime? _selectedExpiryDate;
  int? _selectedKm;

  bool get _isCustomService => _selectedServiceType == _kCustomServiceSentinel;

  String? get _effectiveServiceName {
    if (_isCustomService) {
      final custom = _customServiceCtrl.text.trim();
      return custom.isEmpty ? null : custom;
    }
    return _selectedServiceType;
  }

  String? get _effectiveOptionLabel {
    if (_useCustomPartSpec) {
      final text = _customPartSpecCtrl.text.trim();
      return text.isEmpty ? null : text;
    }
    return _selectedOption?.grade;
  }

  static const List<String> _legacyServices = [
    'ถ่ายน้ำมันเครื่อง',
    'เปลี่ยนยาง',
    'เปลี่ยนผ้าเบรก',
    'เช็คระยะ',
    'น้ำมันเบรก',
    'หัวเทียน',
    'เปลี่ยนอะไหล่เครื่อง',
    'ล้อ',
    'โช้คอัพ',
    'เกียร์',
    'แบต',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.existingData != null) {
      final data = widget.existingData!;
      _selectedServiceType = data['type']?.toString();
      _selectedPrice = (data['price'] as num?)?.toDouble();
      _selectedKm = (data['next_km'] as num?)?.toInt();
      final Timestamp? ts = data['expiry_date'] as Timestamp?;
      _selectedExpiryDate = ts?.toDate();
      final savedOpt = data['selected_option']?.toString();
      if (savedOpt != null && savedOpt.isNotEmpty) {
        _customPartSpecCtrl.text = savedOpt;
      }
    }
    _initMotoProfile();
  }

  @override
  void dispose() {
    _customServiceCtrl.dispose();
    _customPartSpecCtrl.dispose();
    super.dispose();
  }

  Future<void> _initMotoProfile() async {
    if (widget.motoId.isEmpty) return;
    setState(() => _loadingCatalog = true);

    try {
      final provider = context.read<MotoProvider>();
      Map<String, dynamic>? motoMap;

      if (provider.selectedMoto?['id'] == widget.motoId) {
        motoMap = provider.selectedMoto;
      } else {
        final foundIdx = provider.motoList.indexWhere(
          (m) => m['id'] == widget.motoId,
        );
        if (foundIdx != -1) {
          motoMap = provider.motoList[foundIdx];
        } else {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid != null) {
            final snap = await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .collection('motos')
                .doc(widget.motoId)
                .get();
            if (snap.exists) {
              motoMap = {...?snap.data(), 'id': snap.id};
            }
          }
        }
      }

      if (motoMap != null) {
        _motoVariant = motoMap['variant']?.toString();
        _motoDistance = (motoMap['distance'] as num?)?.toInt() ?? 0;
        final profile = await provider.fetchProfileForMotoMap(motoMap);
        if (!mounted) return;

        MaintenancePart? matched;
        PartOption? matchedOpt;
        bool isCustomSpec = false;

        if (_selectedServiceType != null && !_isCustomService) {
          matched = ReminderHelper.findMatchingPart(
            profile,
            partId: widget.existingData?['part_id']?.toString(),
            typeName: _selectedServiceType,
            variant: _motoVariant,
          );
          final savedGrade = widget.existingData?['selected_option']
              ?.toString();
          if (matched != null && matched.supportedOptions.isNotEmpty) {
            if (savedGrade != null && savedGrade.isNotEmpty) {
              final idx = matched.supportedOptions.indexWhere(
                (o) => o.grade == savedGrade,
              );
              if (idx != -1) {
                matchedOpt = matched.supportedOptions[idx];
              } else {
                isCustomSpec = true;
                _customPartSpecCtrl.text = savedGrade;
              }
            } else {
              matchedOpt = matched.supportedOptions.first;
            }
          } else if (savedGrade != null && savedGrade.isNotEmpty) {
            isCustomSpec = true;
            _customPartSpecCtrl.text = savedGrade;
          }
        }

        setState(() {
          _profile = profile;
          _matchedPart = matched;
          _selectedOption = matchedOpt;
          _useCustomPartSpec = isCustomSpec;
        });
      }
    } catch (e) {
      debugPrint('Error loading moto profile in AddServiceNoti: $e');
    } finally {
      if (mounted) setState(() => _loadingCatalog = false);
    }
  }

  List<MaintenancePart> get _catalogParts {
    if (_profile == null) return const [];
    final list = List<MaintenancePart>.from(
      _profile!.partsForVariant(_motoVariant),
    );
    list.sort((a, b) => a.priority.index.compareTo(b.priority.index));
    return list;
  }

  List<String> get _serviceChoices {
    final seen = <String>{};
    final result = <String>[];

    void addChoice(String? s) {
      if (s == null || s.trim().isEmpty) return;
      if (seen.add(s)) result.add(s);
    }

    final parts = _catalogParts;
    if (parts.isNotEmpty) {
      for (final p in parts) {
        addChoice(p.name);
      }
      addChoice('เช็คระยะ');
    } else {
      for (final s in _legacyServices) {
        addChoice(s);
      }
    }

    if (_selectedServiceType != null &&
        _selectedServiceType != _kCustomServiceSentinel) {
      addChoice(_selectedServiceType);
    }
    addChoice(_kCustomServiceSentinel);
    return result;
  }

  void _applyRecommendedDefaults(MaintenancePart? part, {PartOption? option}) {
    if (part == null) return;
    final opt =
        option ??
        (part.supportedOptions.isNotEmpty ? part.supportedOptions.first : null);
    final firstServiceKm = _profile?.specs?.firstServiceKm ?? 1000;

    setState(() {
      _useCustomPartSpec = false;
      _selectedOption = opt;
      _selectedPrice = opt?.estimatedPrice ?? part.estimatedPrice;
      _selectedKm = part.calculateNextKm(
        _motoDistance,
        selectedOption: opt,
        firstServiceKm: firstServiceKm,
      );
      _selectedExpiryDate = part.calculateNextDate(
        DateTime.now(),
        selectedOption: opt,
      );
    });
  }

  Future<void> _onServiceTypeSelected(String type) async {
    if (type == _kCustomServiceSentinel) {
      setState(() {
        _selectedServiceType = type;
        _matchedPart = null;
        _selectedOption = null;
        _useCustomPartSpec = true;
        _detectedDocPath = null;
        _checkingExisting = false;
      });
      return;
    }

    final matched = ReminderHelper.findMatchingPart(
      _profile,
      typeName: type,
      variant: _motoVariant,
    );

    setState(() {
      _selectedServiceType = type;
      _matchedPart = matched;
      _useCustomPartSpec = false;
      _customPartSpecCtrl.clear();
      _selectedOption = matched != null && matched.supportedOptions.isNotEmpty
          ? matched.supportedOptions.first
          : null;
      _checkingExisting = true;
    });

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || widget.motoId.isEmpty) {
      setState(() => _checkingExisting = false);
      _applyRecommendedDefaults(matched);
      return;
    }

    try {
      final existingDoc = await ReminderHelper.findExistingServiceReminder(
        uid: uid,
        motoId: widget.motoId,
        typeName: type,
        partId: matched?.partId,
      );

      if (!mounted) return;

      if (existingDoc != null && existingDoc.exists) {
        final data = existingDoc.data() ?? {};
        final Timestamp? ts = data['expiry_date'] as Timestamp?;
        PartOption? savedOpt = _selectedOption;
        bool isCustomSpec = false;
        final savedGrade = data['selected_option']?.toString();

        if (savedGrade != null && savedGrade.isNotEmpty) {
          if (matched != null && matched.supportedOptions.isNotEmpty) {
            final idx = matched.supportedOptions.indexWhere(
              (o) => o.grade == savedGrade,
            );
            if (idx != -1) {
              savedOpt = matched.supportedOptions[idx];
            } else {
              isCustomSpec = true;
              _customPartSpecCtrl.text = savedGrade;
            }
          } else {
            isCustomSpec = true;
            _customPartSpecCtrl.text = savedGrade;
          }
        }

        setState(() {
          _detectedDocPath = existingDoc.reference.path;
          _selectedOption = savedOpt;
          _useCustomPartSpec = isCustomSpec;
          _selectedPrice = (data['price'] as num?)?.toDouble();
          _selectedKm = (data['next_km'] as num?)?.toInt();
          _selectedExpiryDate = ts?.toDate();
        });
      } else {
        setState(() {
          _detectedDocPath = null;
          _selectedPrice = null;
          _selectedKm = null;
          _selectedExpiryDate = null;
        });
        _applyRecommendedDefaults(matched);
      }
    } catch (e) {
      debugPrint('Error checking existing service notification: $e');
      _applyRecommendedDefaults(matched);
    } finally {
      if (mounted) setState(() => _checkingExisting = false);
    }
  }

  Future<void> _selectPrice() async {
    final controller = TextEditingController(
      text: _selectedPrice?.toStringAsFixed(0),
    );
    final double? result = await showDialog<double?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ระบุราคาประเมิน'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            hintText: 'โปรดใส่ราคา',
            suffixText: 'บาท',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () {
              final parsed = double.tryParse(controller.text.trim());
              Navigator.of(ctx).pop(parsed);
            },
            child: const Text('ตกลง'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      setState(() => _selectedPrice = result);
    }
  }

  Future<void> _selectKm() async {
    final controller = TextEditingController(text: _selectedKm?.toString());
    final int? result = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ระยะที่ต้องดูแลครั้งถัดไป'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: 'ไมล์ปัจจุบัน $_motoDistance กม.',
            suffixText: 'กม.',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              Navigator.of(ctx).pop(parsed);
            },
            child: const Text('ตกลง'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      setState(() => _selectedKm = result);
    }
  }

  Future<void> _selectExpiryDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedExpiryDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked != null && mounted) {
      setState(() => _selectedExpiryDate = picked);
    }
  }

  Future<void> _saveData() async {
    if (!_formKey.currentState!.validate()) return;

    final serviceName = _effectiveServiceName;
    if (serviceName == null || serviceName.isEmpty) {
      _showSnackBar('กรุณาเลือกหรือพิมพ์ชื่อรายการบริการ');
      return;
    }
    if (_selectedExpiryDate == null && _selectedKm == null) {
      _showSnackBar('กรุณาใส่วันครบกำหนด หรือระยะกิโลเมตร อย่างน้อย 1 อย่าง');
      return;
    }
    if (widget.motoId.isEmpty) {
      _showSnackBar('ไม่พบข้อมูลรถ กรุณาเลือกรถก่อน');
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final wasEditMode = _isEditMode;
    setState(() => _loading = true);

    try {
      final optLabel = _effectiveOptionLabel;
      final notificationData = <String, dynamic>{
        'type': serviceName,
        'category': 'บริการ',
        'price': _selectedPrice,
        'next_km': _selectedKm,
        'expiry_date': _selectedExpiryDate != null
            ? Timestamp.fromDate(_selectedExpiryDate!)
            : null,
        if (!_isCustomService && _matchedPart != null)
          'part_id': _matchedPart!.partId,
        if (!_isCustomService && _matchedPart != null)
          'part_category': _matchedPart!.category.name,
        if (!_isCustomService && _matchedPart != null)
          'action_required': _matchedPart!.actionRequired,
        if (optLabel != null && optLabel.isNotEmpty)
          'selected_option': optLabel,
        'updatedAt': Timestamp.now(),
      };

      final effectivePath = _effectiveDocPath;
      if (effectivePath != null && effectivePath.isNotEmpty) {
        final docRef = FirebaseFirestore.instance.doc(effectivePath);
        await docRef.set(notificationData, SetOptions(merge: true));
        await NotificationService().clearScheduledKeys(docRef.id);
      } else {
        final reminderId = ReminderHelper.reminderDocIdFor(
          partId: _isCustomService ? null : _matchedPart?.partId,
          typeName: serviceName,
        );
        final docRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId)
            .collection('reminders')
            .doc(reminderId);

        notificationData['createdAt'] = Timestamp.now();
        await docRef.set(notificationData, SetOptions(merge: true));
        await NotificationService().clearScheduledKeys(docRef.id);
      }

      if (mounted) {
        _showSnackBar(
          wasEditMode ? 'แก้ไขข้อมูลสำเร็จ!' : 'บันทึกการแจ้งเตือนสำเร็จ!',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      _showSnackBar('เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteData() async {
    final docPath = _effectiveDocPath;
    final serviceName = _effectiveServiceName;
    if (docPath == null && serviceName == null) return;

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content: Text('ต้องการลบรายการ "${serviceName ?? ''}" นี้ใช่ไหม?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _loading = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (docPath != null && docPath.isNotEmpty) {
        final docId = docPath.split('/').last;
        await NotificationService().clearScheduledKeys(docId);
        await FirebaseFirestore.instance.doc(docPath).delete();
      }

      if (uid != null && serviceName != null && widget.motoId.isNotEmpty) {
        final motoRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId);

        final reminderId = ReminderHelper.reminderDocIdFor(
          partId: _matchedPart?.partId,
          typeName: serviceName,
        );
        final remSnap = await motoRef
            .collection('reminders')
            .doc(reminderId)
            .get();
        if (remSnap.exists) {
          await NotificationService().clearScheduledKeys(remSnap.id);
          await remSnap.reference.delete();
        }

        final legacyCol = motoRef
            .collection('notifications')
            .doc('บริการ')
            .collection(serviceName);
        final legacySnap = await legacyCol.get();
        for (final doc in legacySnap.docs) {
          await NotificationService().clearScheduledKeys(doc.id);
          await doc.reference.delete();
        }
      }

      if (mounted) {
        _showSnackBar('ลบรายการสำเร็จ');
        Navigator.pop(context, true);
      }
    } catch (e) {
      _showSnackBar('เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _buildDropdown() {
    final choices = _serviceChoices;
    final safeValue = choices.contains(_selectedServiceType)
        ? _selectedServiceType
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'รายการอะไหล่ / บริการ',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            if (_catalogParts.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'ตรงรุ่น ${_catalogParts.length} รายการ + พิมพ์เองได้',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.teal,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('srv_${choices.length}_$safeValue'),
          isExpanded: true,
          itemHeight: null,
          initialValue: safeValue,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.grey[200],
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          items: choices.map((item) {
            final isCustomItem = item == _kCustomServiceSentinel;
            final part = isCustomItem
                ? null
                : ReminderHelper.findMatchingPart(
                    _profile,
                    typeName: item,
                    variant: _motoVariant,
                  );
            return DropdownMenuItem<String>(
              value: item,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    if (isCustomItem) ...[
                      const Icon(
                        Icons.edit_note_rounded,
                        size: 18,
                        color: Colors.teal,
                      ),
                      const SizedBox(width: 8),
                    ] else if (part != null) ...[
                      Icon(
                        part.category.icon,
                        size: 18,
                        color: Colors.grey[700],
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        item,
                        style: isCustomItem
                            ? const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.teal,
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
          onChanged: widget.existingData != null
              ? null
              : (val) {
                  if (val != null) {
                    _onServiceTypeSelected(val);
                  }
                },
          validator: (v) => v == null ? 'กรุณาเลือกประเภทบริการ' : null,
        ),
        if (_isCustomService) ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: _customServiceCtrl,
            decoration: InputDecoration(
              labelText: 'พิมพ์ชื่อรายการอะไหล่ / งานซ่อมเอง',
              hintText: 'เช่น เปลี่ยนชามหน้าแต่ง, เปลี่ยนท่อ, เปลี่ยนหลอดไฟ LED...',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            validator: (v) {
              if (_isCustomService && (v == null || v.trim().isEmpty)) {
                return 'กรุณาพิมพ์ชื่อรายการบริการ';
              }
              return null;
            },
          ),
        ],
      ],
    );
  }

  Widget _buildFlexiblePartSpecCard(AppColors colors) {
    if (_isCustomService) {
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.teal.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.teal.withValues(alpha: 0.25)),
        ),
        child: TextField(
          controller: _customPartSpecCtrl,
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'ระบุยี่ห้อ / รุ่นอะไหล่ทดแทนหรืออะไหล่แต่ง (ไม่บังคับ)',
            hintText: 'เช่น โช้ค YSS, ชามแต่ง, หลอดไฟ Osram...',
            border: OutlineInputBorder(),
          ),
        ),
      );
    }

    final part = _matchedPart;
    if (part == null) {
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey[100],
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: TextField(
          controller: _customPartSpecCtrl,
          onChanged: (v) =>
              setState(() => _useCustomPartSpec = v.trim().isNotEmpty),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'ยี่ห้อ / รุ่นอะไหล่ที่ใช้ (ไม่บังคับ)',
            hintText: 'พิมพ์ระบุยี่ห้ออะไหล่แท้ / อะไหล่เทียบ / อะไหล่แต่งได้อิสระ',
            border: OutlineInputBorder(),
          ),
        ),
      );
    }

    final stepKm = _useCustomPartSpec
        ? part.intervalKm
        : (_selectedOption?.intervalKm ?? part.intervalKm);
    final stepMonths = _useCustomPartSpec
        ? part.intervalMonths
        : (_selectedOption?.intervalMonths ?? part.intervalMonths);
    final intervalLabel = stepKm != null
        ? 'มาตรฐานทุก ${NumberFormat('#,###').format(stepKm)} กม. หรือ $stepMonths เดือน'
        : 'มาตรฐานทุก $stepMonths เดือน';

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(part.category.icon, size: 18, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${part.category.labelTh} • $intervalLabel',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
          if (part.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              part.note,
              style: TextStyle(fontSize: 12.5, color: Colors.grey[800]),
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'เลือกเกรดอะไหล่ (แท้ศูนย์ / อะไหล่ทดแทน / หรือพิมพ์ยี่ห้อเอง):',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ...part.supportedOptions.map((opt) {
                final isSelected =
                    !_useCustomPartSpec && _selectedOption?.grade == opt.grade;
                return ChoiceChip(
                  label: Text(
                    '${opt.grade} (~${opt.estimatedPrice.toStringAsFixed(0)}฿)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: colors.primary.withValues(alpha: 0.18),
                  onSelected: (_) {
                    _applyRecommendedDefaults(part, option: opt);
                  },
                );
              }),
              ChoiceChip(
                avatar: const Icon(Icons.edit_rounded, size: 15),
                label: Text(
                  'ระบุยี่ห้อ / อะไหล่ทดแทนเอง',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: _useCustomPartSpec
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                selected: _useCustomPartSpec,
                selectedColor: colors.primary.withValues(alpha: 0.2),
                onSelected: (_) {
                  setState(() {
                    _useCustomPartSpec = true;
                  });
                },
              ),
            ],
          ),
          if (_useCustomPartSpec) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _customPartSpecCtrl,
              decoration: const InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                labelText: 'พิมพ์ยี่ห้อ / รุ่นอะไหล่ทดแทนที่ใช้จริง',
                hintText:
                    'เช่น ผ้าเบรก Bendix, น้ำมันเครื่อง Motul, สายพาน Gates...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTappableField({
    required String label,
    required String value,
    required VoidCallback onTap,
    Widget? suffixIcon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey[200],
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(value),
                suffixIcon ??
                    const Icon(Icons.edit, size: 18, color: Colors.grey),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditMode ? 'แก้ไขการแจ้งเตือน' : 'เพิ่มการแจ้งเตือนบริการ',
        ),
        actions: [
          if (_isEditMode)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              tooltip: 'ลบรายการ',
              onPressed: _deleteData,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.motoLabel.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: colors.primary.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.motorcycle, color: colors.primary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${widget.motoLabel}${_motoVariant != null && _motoVariant!.isNotEmpty ? ' • $_motoVariant' : ''} (ไมล์ $_motoDistance กม.)',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_loadingCatalog) ...[
                      LinearProgressIndicator(
                        backgroundColor: Colors.transparent,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 8),
                    ],
                    _buildDropdown(),
                    if (_checkingExisting) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        backgroundColor: Colors.transparent,
                        color: colors.primary,
                      ),
                    ],
                    if (_selectedServiceType != null && _isEditMode) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade400),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.edit_note,
                              color: Colors.amber.shade800,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'พบข้อมูล "$_selectedServiceType" ในระบบแล้ว (โหมดแก้ไขข้อมูลเดิม)',
                                style: TextStyle(
                                  color: Colors.amber.shade900,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_selectedServiceType != null)
                      _buildFlexiblePartSpecCard(colors),
                    const SizedBox(height: 16),
                    if (_selectedServiceType != null) ...[
                      _buildTappableField(
                        label: 'ราคาประเมิน / ราคาอะไหล่จริง (ไม่บังคับ)',
                        value: _selectedPrice == null
                            ? 'โปรดใส่ราคา'
                            : '${_selectedPrice!.toStringAsFixed(0)} บาท',
                        onTap: _selectPrice,
                      ),
                      const SizedBox(height: 16),
                      _buildTappableField(
                        label: 'ระยะกิโลเมตรถัดไป (ปรับเองได้อิสระ)',
                        value: _selectedKm == null
                            ? 'โปรดใส่ระยะกิโลเมตร'
                            : '${NumberFormat('#,###').format(_selectedKm)} กม.',
                        onTap: _selectKm,
                      ),
                      const SizedBox(height: 16),
                      _buildTappableField(
                        label: 'วันครบกำหนดถัดไป (ปรับเองได้อิสระ)',
                        value: _selectedExpiryDate == null
                            ? 'เลือกวันครบกำหนด'
                            : DateFormat(
                                'dd/MM/yyyy',
                              ).format(_selectedExpiryDate!),
                        onTap: _selectExpiryDate,
                        suffixIcon: const Icon(Icons.calendar_today),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '* ค่าเริ่มต้นเป็นเพียงคำแนะนำตามคู่มือ คุณสามารถใช้อะไหล่ทดแทนและปรับราคา/ระยะทางเองได้ทุกช่อง',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _saveData,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.all(16),
                            backgroundColor: colors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            _isEditMode ? 'บันทึกการแก้ไข' : 'บันทึกข้อมูล',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
