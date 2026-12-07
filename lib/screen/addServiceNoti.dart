import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../input_hint_helper.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../theme/app_theme.dart';
import 'uiverse_loader.dart';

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
  final _priceCtrl = TextEditingController();

  bool _loading = false;
  bool _loadingCatalog = false;
  bool _checkingExisting = false;

  String? _detectedDocPath;
  String? get _effectiveDocPath => widget.docPath ?? _detectedDocPath;
  bool get _isEditMode => _effectiveDocPath != null;

  MotoMaintenanceProfile? _profile;
  String? _motoBrand;
  String? _motoVariant;
  int _motoDistance = 0;

  String? _selectedServiceType;
  MaintenancePart? _matchedPart;
  PartOption? _selectedOption;
  bool _useCustomPartSpec = false;
  bool _isEnabled = true;

  DateTime? _selectedExpiryDate;
  int? _selectedKm;

  double? get _predictedPrice {
    return InputHintHelper.resolvePredictedPrice(
      isDoc: false,
      rawType: _effectiveServiceName,
      partId: _matchedPart?.partId,
      optionPrice: !_useCustomPartSpec ? _selectedOption?.estimatedPrice : null,
      partPrice: _matchedPart?.estimatedPrice,
    );
  }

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
      if (data['is_custom_price'] == true && data['price'] is num) {
        final p = (data['price'] as num).toDouble();
        _priceCtrl.text = p == p.roundToDouble()
            ? p.toStringAsFixed(0)
            : p.toStringAsFixed(2);
      }
      _selectedKm = (data['next_km'] as num?)?.toInt();
      final Timestamp? ts = data['expiry_date'] as Timestamp?;
      _selectedExpiryDate = ts?.toDate();
      _isEnabled = data['is_enabled'] != false;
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
    _priceCtrl.dispose();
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
        _motoBrand = motoMap['brand']?.toString();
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
          _isEnabled = data['is_enabled'] != false;
          if (data['is_custom_price'] == true && data['price'] is num) {
            final p = (data['price'] as num).toDouble();
            _priceCtrl.text = p == p.roundToDouble()
                ? p.toStringAsFixed(0)
                : p.toStringAsFixed(2);
          } else {
            _priceCtrl.clear();
          }
          _selectedKm = (data['next_km'] as num?)?.toInt();
          _selectedExpiryDate = ts?.toDate();
        });
      } else {
        setState(() {
          _detectedDocPath = null;
          _priceCtrl.clear();
          _selectedKm = null;
          _selectedExpiryDate = null;
          _isEnabled = true;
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

  Future<void> _selectKm() async {
    final controller = TextEditingController(text: _selectedKm?.toString());
    String? errorText;
    final kmHint = InputHintHelper.nextKmHint(
      baseKm: _motoDistance,
      intervalKm: _useCustomPartSpec
          ? _matchedPart?.intervalKm
          : (_selectedOption?.intervalKm ?? _matchedPart?.intervalKm),
    );
    final colors = context.read<ThemeProvider>().colors;

    final int? result = await showDialog<int?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'ระยะที่ต้องดูแลครั้งถัดไป',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.speed_rounded, size: 16, color: colors.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'ไมล์ปัจจุบัน: ${NumberFormat('#,###').format(_motoDistance)} กม.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                inputFormatters: AppInputFormatters.digitsOnly(maxDigits: 6),
                decoration: InputDecoration(
                  hintText: kmHint,
                  suffixText: 'กม.',
                  errorText: errorText,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                autofocus: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('ยกเลิก'),
            ),
            ElevatedButton(
              onPressed: () {
                final raw = controller.text.trim();
                final parsed = int.tryParse(raw);
                if (parsed == null || parsed <= _motoDistance) {
                  setDialogState(
                    () => errorText =
                        'ต้องมากกว่าไมล์ปัจจุบัน (${NumberFormat('#,###').format(_motoDistance)} กม.)',
                  );
                  return;
                }
                if (parsed > _motoDistance + 100000) {
                  setDialogState(
                    () => errorText = 'ระยะรอบถัดไปห่างเกินความเป็นจริง',
                  );
                  return;
                }
                Navigator.of(ctx).pop(parsed);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _selectedKm = result);
    }
  }

  Future<void> _selectExpiryDate() async {
    final now = DateTime.now();
    final minDate = DateTime(now.year - 1, 1, 1);
    final maxDate = DateTime(now.year + 10, 12, 31);
    final rawInit = _selectedExpiryDate ?? now.add(const Duration(days: 90));
    final safeInit = rawInit.isBefore(minDate)
        ? minDate
        : (rawInit.isAfter(maxDate) ? maxDate : rawInit);

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: safeInit,
      firstDate: minDate,
      lastDate: maxDate,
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
      final String rawPriceText = _priceCtrl.text.trim();
      final bool hasCustomPrice = rawPriceText.isNotEmpty;
      final double? resolvedPrice = hasCustomPrice
          ? double.tryParse(rawPriceText)
          : _predictedPrice;

      final notificationData = <String, dynamic>{
        'type': serviceName,
        'category': 'บริการ',
        'price': resolvedPrice,
        'is_custom_price': hasCustomPrice,
        'next_km': _selectedKm,
        'expiry_date': _selectedExpiryDate != null
            ? Timestamp.fromDate(_selectedExpiryDate!)
            : null,
        'is_enabled': _isEnabled,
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

    final confirm = await showAppDeleteConfirmDialog(
      context,
      title: 'ยืนยันการลบการแจ้งเตือน',
      message:
          'ต้องการลบรายการแจ้งเตือน "${serviceName ?? 'บริการนี้'}" ออกจากตารางการดูแลรถใช่หรือไม่?',
      confirmLabel: 'ลบรายการแจ้งเตือน',
    );

    if (!confirm) return;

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
      showAppToast(context, message);
    }
  }

  InputDecoration _modernInputDecoration(
    AppColors colors, {
    String? labelText,
    String? hintText,
    String? suffixText,
    Widget? prefixIcon,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      suffixText: suffixText,
      prefixIcon: prefixIcon,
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
    Widget? trailingBadge,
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
                  color: colors.serviceBadge.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: colors.serviceBadge),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (trailingBadge != null) trailingBadge,
                      ],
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

  Widget _buildMotoBannerCard(AppColors colors) {
    final brand = _motoBrand ?? widget.motoLabel.split(' ').firstOrNull;
    final kmFmt = NumberFormat('#,###').format(_motoDistance);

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
            width: 46,
            height: 46,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(13),
            ),
            child: buildMotoBrandLogo(
              brand,
              size: 28,
              fallbackColor: colors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.motoLabel,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'ไมล์ปัจจุบัน $kmFmt กม.',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    if (_motoVariant != null && _motoVariant!.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _motoVariant!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceDropdown(AppColors colors) {
    final choices = _serviceChoices;
    final safeValue = choices.contains(_selectedServiceType)
        ? _selectedServiceType
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('srv_${choices.length}_$safeValue'),
          isExpanded: true,
          itemHeight: null,
          initialValue: safeValue,
          decoration: _modernInputDecoration(
            colors,
            hintText: 'เลือกรายการอะไหล่หรือบริการ',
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
                      Icon(
                        Icons.edit_note_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                    ] else if (part != null) ...[
                      Icon(
                        part.category.icon,
                        size: 18,
                        color: Colors.grey[700],
                      ),
                      const SizedBox(width: 8),
                    ] else ...[
                      Icon(
                        Icons.build_circle_outlined,
                        size: 18,
                        color: Colors.grey[600],
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        item,
                        style: isCustomItem
                            ? TextStyle(
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                              )
                            : const TextStyle(fontWeight: FontWeight.w600),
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
            inputFormatters: AppInputFormatters.singleLine(maxLength: 60),
            onChanged: (_) => setState(() {}),
            decoration: _modernInputDecoration(
              colors,
              labelText: 'พิมพ์ชื่อรายการอะไหล่ / งานซ่อมเอง',
              hintText:
                  'เช่น เปลี่ยนลูกปืนคอ, เปลี่ยนหลอดไฟ LED, เปลี่ยนชามหน้า',
              prefixIcon: Icon(
                Icons.handyman_outlined,
                color: colors.primary,
                size: 19,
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
    final specHint = InputHintHelper.specHintForType(_effectiveServiceName);
    if (_isCustomService) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: _customPartSpecCtrl,
          inputFormatters: AppInputFormatters.singleLine(maxLength: 80),
          decoration: _modernInputDecoration(
            colors,
            labelText: 'ยี่ห้อ / รุ่นอะไหล่ที่ใช้ (ไม่บังคับ)',
            hintText: specHint,
            prefixIcon: Icon(
              Icons.inventory_2_outlined,
              size: 19,
              color: Colors.grey[600],
            ),
          ),
        ),
      );
    }

    final part = _matchedPart;
    if (part == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: _customPartSpecCtrl,
          inputFormatters: AppInputFormatters.singleLine(maxLength: 80),
          onChanged: (v) =>
              setState(() => _useCustomPartSpec = v.trim().isNotEmpty),
          decoration: _modernInputDecoration(
            colors,
            labelText: 'ยี่ห้อ / รุ่นอะไหล่ที่ใช้ (ไม่บังคับ)',
            hintText: specHint,
            prefixIcon: Icon(
              Icons.inventory_2_outlined,
              size: 19,
              color: Colors.grey[600],
            ),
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
              Icon(part.category.icon, size: 18, color: colors.primary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '${part.category.labelTh} • $intervalLabel',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.8,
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
              style: const TextStyle(
                fontSize: 12.3,
                color: Color(0xFF475569),
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'เลือกเกรดอะไหล่ (แท้ศูนย์ / อะไหล่ทดแทน / หรือระบุเอง):',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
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
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: isSelected
                          ? colors.primary
                          : const Color(0xFF334155),
                    ),
                  ),
                  selected: isSelected,
                  backgroundColor: Colors.white,
                  selectedColor: colors.primary.withValues(alpha: 0.14),
                  side: BorderSide(
                    color: isSelected
                        ? colors.primary
                        : const Color(0xFFCBD5E1),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  onSelected: (_) {
                    _applyRecommendedDefaults(part, option: opt);
                  },
                );
              }),
              ChoiceChip(
                avatar: Icon(
                  Icons.edit_rounded,
                  size: 15,
                  color: _useCustomPartSpec
                      ? colors.primary
                      : const Color(0xFF64748B),
                ),
                label: Text(
                  'ระบุยี่ห้อ / อะไหล่ทดแทนเอง',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: _useCustomPartSpec
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: _useCustomPartSpec
                        ? colors.primary
                        : const Color(0xFF334155),
                  ),
                ),
                selected: _useCustomPartSpec,
                backgroundColor: Colors.white,
                selectedColor: colors.primary.withValues(alpha: 0.14),
                side: BorderSide(
                  color: _useCustomPartSpec
                      ? colors.primary
                      : const Color(0xFFCBD5E1),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                onSelected: (_) {
                  setState(() {
                    _useCustomPartSpec = true;
                  });
                },
              ),
            ],
          ),
          if (_useCustomPartSpec) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _customPartSpecCtrl,
              inputFormatters: AppInputFormatters.singleLine(maxLength: 80),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                labelText: 'พิมพ์ยี่ห้อ / รุ่นอะไหล่ที่ใช้จริง',
                hintText: specHint,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScheduleTile({
    required AppColors colors,
    required IconData icon,
    required String title,
    required String valueText,
    required bool hasValue,
    String? helperBadgeText,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasValue
                ? colors.primary.withValues(alpha: 0.4)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: colors.primary, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    valueText,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: hasValue ? FontWeight.w800 : FontWeight.w500,
                      color: hasValue
                          ? const Color(0xFF1E293B)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                  if (helperBadgeText != null &&
                      helperBadgeText.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      helperBadgeText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (hasValue && onClear != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'ล้างค่า',
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: Color(0xFF94A3B8),
                ),
                onPressed: onClear,
              )
            else
              Icon(
                Icons.edit_calendar_rounded,
                size: 18,
                color: Colors.grey[500],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    String? kmDiffHelper;
    if (_selectedKm != null && _selectedKm! > _motoDistance) {
      kmDiffHelper =
          'อีก ${NumberFormat('#,###').format(_selectedKm! - _motoDistance)} กม. จากไมล์ปัจจุบัน';
    }

    String? dateDiffHelper;
    if (_selectedExpiryDate != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final target = DateTime(
        _selectedExpiryDate!.year,
        _selectedExpiryDate!.month,
        _selectedExpiryDate!.day,
      );
      final diff = target.difference(today).inDays;
      dateDiffHelper = diff >= 0
          ? 'อีก $diff วันจะถึงกำหนด'
          : 'เลยกำหนดมาแล้ว ${diff.abs()} วัน';
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(
          _isEditMode ? 'แก้ไขแจ้งเตือนบริการ' : 'เพิ่มแจ้งเตือนบริการ',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: _loading
          ? Center(child: UiverseLoader())
          : SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.motoLabel.isNotEmpty) ...[
                      _buildMotoBannerCard(colors),
                      const SizedBox(height: 14),
                    ],
                    if (_loadingCatalog) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          backgroundColor: colors.primary.withValues(
                            alpha: 0.1,
                          ),
                          color: colors.primary,
                          minHeight: 3,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    _buildSectionCard(
                      colors: colors,
                      icon: Icons.handyman_rounded,
                      title: 'รายการอะไหล่ / บริการ',
                      subtitle:
                          'เลือกรายการตามตารางคู่มือรถ หรือพิมพ์ระบุงานซ่อมเอง',
                      trailingBadge: _catalogParts.isNotEmpty
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'ตรงรุ่น ${_catalogParts.length} รายการ',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: colors.primary,
                                ),
                              ),
                            )
                          : null,
                      children: [
                        _buildServiceDropdown(colors),
                        if (_checkingExisting) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              backgroundColor: colors.primary.withValues(
                                alpha: 0.1,
                              ),
                              color: colors.primary,
                              minHeight: 3,
                            ),
                          ),
                        ],
                        if (_selectedServiceType != null && _isEditMode) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFFDE68A),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.edit_note_rounded,
                                  color: Color(0xFFB45309),
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'พบข้อมูล "$_selectedServiceType" ในระบบแล้ว ระบบจะอัปเดตทับรายการเดิม',
                                    style: const TextStyle(
                                      color: Color(0xFF92400E),
                                      fontSize: 12.5,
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
                      ],
                    ),
                    if (_selectedServiceType != null) ...[
                      const SizedBox(height: 14),
                      _buildSectionCard(
                        colors: colors,
                        icon: Icons.notifications_active_outlined,
                        title: 'กำหนดรอบดูแลถัดไปและงบประมาณ',
                        subtitle:
                            'ปรับแต่งเลขไมล์ วันครบกำหนด และราคาประเมินได้ตามต้องการ',
                        children: [
                          _buildScheduleTile(
                            colors: colors,
                            icon: Icons.speed_rounded,
                            title: 'ระยะกิโลเมตรครบกำหนดถัดไป',
                            valueText: _selectedKm == null
                                ? 'แตะเพื่อระบุเลขไมล์รอบถัดไป'
                                : '${NumberFormat('#,###').format(_selectedKm)} กม.',
                            hasValue: _selectedKm != null,
                            helperBadgeText: kmDiffHelper,
                            onTap: _selectKm,
                            onClear: _selectedExpiryDate != null
                                ? () => setState(() => _selectedKm = null)
                                : null,
                          ),
                          const SizedBox(height: 12),
                          _buildScheduleTile(
                            colors: colors,
                            icon: Icons.calendar_month_rounded,
                            title: 'วันครบกำหนดถัดไป',
                            valueText: _selectedExpiryDate == null
                                ? 'แตะเพื่อเลือกวันครบกำหนด'
                                : DateFormat(
                                    'dd/MM/yyyy',
                                  ).format(_selectedExpiryDate!),
                            hasValue: _selectedExpiryDate != null,
                            helperBadgeText: dateDiffHelper,
                            onTap: _selectExpiryDate,
                            onClear: _selectedKm != null
                                ? () =>
                                      setState(() => _selectedExpiryDate = null)
                                : null,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: AppInputFormatters.decimal(
                              maxWholeDigits: 6,
                              maxDecimalDigits: 2,
                            ),
                            decoration: _modernInputDecoration(
                              colors,
                              labelText: 'ประเมินราคาอะไหล่ / ค่าบริการ',
                              hintText:
                                  InputHintHelper.predictedPricePlaceholder(
                                    _predictedPrice,
                                  ),
                              suffixText: 'บาท',
                              prefixIcon: Icon(
                                Icons.payments_outlined,
                                color: colors.primary,
                                size: 20,
                              ),
                            ),
                            validator: (v) {
                              final trimmed = (v ?? '').trim();
                              if (trimmed.isEmpty) return null;
                              final parsed = double.tryParse(trimmed);
                              if (parsed == null ||
                                  parsed < 0 ||
                                  parsed > 500000) {
                                return 'กรุณากรอกราคา 0–500,000 บาท';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: SwitchListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 2,
                              ),
                              activeThumbColor: colors.primary,
                              value: _isEnabled,
                              onChanged: (v) => setState(() => _isEnabled = v),
                              title: const Text(
                                'เปิดรับการแจ้งเตือนรายการนี้',
                                style: TextStyle(
                                  fontSize: 13.8,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              subtitle: const Text(
                                'เตือนเมื่อใกล้ถึงระยะกิโลเมตรหรือวันครบกำหนดที่ตั้งไว้',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '* ค่าเริ่มต้นคำนวณจากคู่มือรถรุ่นนี้โดยอัตโนมัติ คุณสามารถปรับแก้ได้อิสระทุกช่อง',
                            style: TextStyle(
                              fontSize: 11.8,
                              color: colors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _saveData,
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            backgroundColor: colors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.check_circle_outline_rounded),
                          label: Text(
                            _isEditMode
                                ? 'บันทึกการแก้ไข'
                                : 'บันทึกการแจ้งเตือน',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      if (_isEditMode) ...[
                        const SizedBox(height: 12),
                        buildAppDestructiveButton(
                          label: 'ลบรายการแจ้งเตือนบริการนี้',
                          onPressed: _deleteData,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
