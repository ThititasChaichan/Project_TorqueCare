import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../motorcycle_catalog_model.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../theme/app_theme.dart';

const List<String> kDocumentTypes = [
  'พ.ร.บ.',
  'ภาษีประจำปี',
  'ใบขับขี่',
  'ตรวจสภาพรถ',
  'ประกันภัย',
];

const List<String> kServiceTypes = [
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

void showTickBottomSheet(
  BuildContext context, {
  Map<String, dynamic>? data,
  String? initialCategory,
  required int currentMileage,
  String? motoId,
  required VoidCallback onSaved,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => TickBottomSheet(
      data: data,
      initialCategory: initialCategory,
      currentMileage: currentMileage,
      motoId: motoId,
      onSaved: onSaved,
    ),
  );
}

class TickBottomSheet extends StatefulWidget {
  final Map<String, dynamic>? data;
  final String? initialCategory;
  final dynamic currentMileage;
  final String? motoId;
  final VoidCallback onSaved;

  const TickBottomSheet({
    super.key,
    this.data,
    this.initialCategory,
    required this.currentMileage,
    this.motoId,
    required this.onSaved,
  });

  @override
  State<TickBottomSheet> createState() => _TickBottomSheetState();
}

class _TickBottomSheetState extends State<TickBottomSheet>
    with SingleTickerProviderStateMixin {
  static const String _kCustomServiceSentinel = '➕ อื่นๆ (พิมพ์ระบุรายการเอง)';

  final _formKey = GlobalKey<FormState>();
  bool _isSaving = false;
  bool _isDone = false;

  late String _category;
  String? _selectedType;
  DateTime _doneDate = DateTime.now();

  MotoMaintenanceProfile? _profile;
  String? _motoVariant;
  MaintenancePart? _matchedPart;
  PartOption? _selectedOption;
  bool _useCustomPartSpec = false;

  bool _userEditedCost = false;
  bool _userEditedNextKm = false;
  bool _userEditedNextDate = false;
  bool _suppressAutoListeners = false;

  // fields
  final _customServiceCtrl = TextEditingController();
  final _customPartSpecCtrl = TextEditingController();
  final _mileageCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  // service
  bool _setNextRound = false;
  final _nextKmCtrl = TextEditingController();
  DateTime? _nextServiceDate;

  // document
  DateTime? _nextExpiryDate;

  late AnimationController _doneController;
  late Animation<double> _doneScale;
  late Animation<double> _doneOpacity;

  bool get _isFromNotification => widget.data != null;
  bool get _isDoc => _category == 'เอกสาร';
  bool get _isCustomService =>
      !_isDoc && _selectedType == _kCustomServiceSentinel;

  int get _currentMileage {
    final v = widget.currentMileage;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  String get _effectiveMotoId =>
      (widget.data?['motoId'] ?? widget.motoId ?? '').toString();

  String? get _effectiveOptionLabel {
    if (_useCustomPartSpec) {
      final text = _customPartSpecCtrl.text.trim();
      return text.isEmpty ? null : text;
    }
    return _selectedOption?.grade;
  }

  @override
  void initState() {
    super.initState();
    _category =
        (widget.data?['category'] ?? widget.initialCategory ?? 'บริการ')
            .toString();
    _selectedType = widget.data?['type']?.toString();

    if (!_isFromNotification && _selectedType == null) {
      final list = _isDoc ? kDocumentTypes : kServiceTypes;
      if (list.isNotEmpty) {
        _selectedType = list.first;
      }
    }

    if (_isFromNotification && !_isDoc) {
      _setNextRound = true;
    }

    _mileageCtrl.text = _currentMileage.toString();
    if (widget.data?['price'] != null) {
      final savedPrice = (widget.data!['price'] as num?)?.toDouble();
      if (savedPrice != null && savedPrice > 0) {
        _costCtrl.text = savedPrice.toStringAsFixed(0);
      }
    }
    final savedOpt = widget.data?['selected_option']?.toString();
    if (savedOpt != null && savedOpt.isNotEmpty) {
      _customPartSpecCtrl.text = savedOpt;
    }

    _mileageCtrl.addListener(_onMileageChanged);

    _doneController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _doneScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _doneController, curve: Curves.elasticOut),
    );
    _doneOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _doneController,
        curve: const Interval(0.0, 0.4, curve: Curves.easeIn),
      ),
    );

    _loadMotoCatalog();
  }

  Future<void> _loadMotoCatalog() async {
    final mId = _effectiveMotoId;
    if (mId.isEmpty) return;

    try {
      final provider = context.read<MotoProvider>();
      Map<String, dynamic>? motoMap;

      if (provider.selectedMoto?['id'] == mId) {
        motoMap = provider.selectedMoto;
      } else {
        final idx = provider.motoList.indexWhere((m) => m['id'] == mId);
        if (idx != -1) {
          motoMap = provider.motoList[idx];
        } else {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid != null) {
            final snap = await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .collection('motos')
                .doc(mId)
                .get();
            if (snap.exists) {
              motoMap = {...?snap.data(), 'id': snap.id};
            }
          }
        }
      }

      if (motoMap == null) return;
      _motoVariant = motoMap['variant']?.toString();
      final profile = await provider.fetchProfileForMotoMap(motoMap);
      if (!mounted) return;

      setState(() {
        _profile = profile;
      });

      if (!_isFromNotification && !_isDoc) {
        final parts = _catalogParts;
        if (parts.isNotEmpty &&
            (_selectedType == null || _selectedType == kServiceTypes.first)) {
          _selectedType = parts.first.name;
        }
      }

      _syncMatchedPartAndDefaults(
        preferredGrade: widget.data?['selected_option']?.toString(),
      );
    } catch (e) {
      debugPrint('Error loading catalog in TickBottomSheet: $e');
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

  List<String> get _serviceDropdownChoices {
    final seen = <String>{};
    final out = <String>[];
    void addItem(String? s) {
      if (s == null || s.trim().isEmpty) return;
      if (seen.add(s)) out.add(s);
    }

    final parts = _catalogParts;
    if (parts.isNotEmpty) {
      for (final p in parts) {
        addItem(p.name);
      }
      addItem('เช็คระยะ');
    } else {
      for (final s in kServiceTypes) {
        addItem(s);
      }
    }
    if (_selectedType != null && _selectedType != _kCustomServiceSentinel) {
      addItem(_selectedType);
    }
    addItem(_kCustomServiceSentinel);
    return out;
  }

  void _syncMatchedPartAndDefaults({String? preferredGrade}) {
    if (_isDoc || _isCustomService) {
      setState(() {
        _matchedPart = null;
        _selectedOption = null;
        if (_isCustomService) _useCustomPartSpec = true;
      });
      return;
    }

    final String? savedPartId = _isFromNotification
        ? (widget.data?['part_id']?.toString())
        : null;
    final matched = ReminderHelper.findMatchingPart(
      _profile,
      partId: savedPartId,
      typeName: _selectedType,
      variant: _motoVariant,
    );

    PartOption? opt;
    bool isCustomSpec = false;
    if (matched != null && matched.supportedOptions.isNotEmpty) {
      if (preferredGrade != null && preferredGrade.isNotEmpty) {
        final idx = matched.supportedOptions.indexWhere(
          (o) => o.grade == preferredGrade,
        );
        if (idx != -1) {
          opt = matched.supportedOptions[idx];
        } else {
          isCustomSpec = true;
          _customPartSpecCtrl.text = preferredGrade;
        }
      } else {
        opt = matched.supportedOptions.first;
      }
    } else if (preferredGrade != null && preferredGrade.isNotEmpty) {
      isCustomSpec = true;
      _customPartSpecCtrl.text = preferredGrade;
    }

    _suppressAutoListeners = true;
    setState(() {
      _matchedPart = matched;
      _selectedOption = opt;
      _useCustomPartSpec = isCustomSpec;
      if (matched != null) {
        if (!_userEditedCost &&
            (_costCtrl.text.trim().isEmpty || !_isFromNotification)) {
          final price = opt?.estimatedPrice ?? matched.estimatedPrice;
          if (price > 0) {
            _costCtrl.text = price.toStringAsFixed(0);
          }
        }
        _recalculateNextScheduleInternal(matched, opt);
      }
    });
    _suppressAutoListeners = false;
  }

  void _recalculateNextScheduleInternal(
    MaintenancePart part,
    PartOption? opt,
  ) {
    final enteredKm = int.tryParse(_mileageCtrl.text.trim()) ?? _currentMileage;
    final firstServiceKm = _profile?.specs?.firstServiceKm ?? 1000;

    if (!_userEditedNextKm) {
      final nextKm = part.calculateNextKm(
        enteredKm,
        selectedOption: _useCustomPartSpec ? null : opt,
        firstServiceKm: firstServiceKm,
      );
      _nextKmCtrl.text = nextKm != null ? nextKm.toString() : '';
    }
    if (!_userEditedNextDate) {
      _nextServiceDate = part.calculateNextDate(
        _doneDate,
        selectedOption: _useCustomPartSpec ? null : opt,
      );
    }
  }

  void _onMileageChanged() {
    if (_suppressAutoListeners || _isDoc || _matchedPart == null) return;
    if (_userEditedNextKm) return;

    final enteredKm = int.tryParse(_mileageCtrl.text.trim());
    if (enteredKm == null) return;

    final firstServiceKm = _profile?.specs?.firstServiceKm ?? 1000;
    final nextKm = _matchedPart!.calculateNextKm(
      enteredKm,
      selectedOption: _useCustomPartSpec ? null : _selectedOption,
      firstServiceKm: firstServiceKm,
    );
    _suppressAutoListeners = true;
    _nextKmCtrl.text = nextKm != null ? nextKm.toString() : '';
    _suppressAutoListeners = false;
  }

  @override
  void dispose() {
    _mileageCtrl.removeListener(_onMileageChanged);
    _customServiceCtrl.dispose();
    _customPartSpecCtrl.dispose();
    _mileageCtrl.dispose();
    _costCtrl.dispose();
    _noteCtrl.dispose();
    _nextKmCtrl.dispose();
    _doneController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final newMileage = int.tryParse(_mileageCtrl.text.trim()) ?? 0;
    if (newMileage < _currentMileage) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('เลขไมล์ต้องไม่น้อยกว่าเดิม ($_currentMileage กม.)'),
        ),
      );
      return;
    }

    final finalType = _isCustomService
        ? _customServiceCtrl.text.trim()
        : (_selectedType ?? widget.data?['type'] ?? '').toString().trim();

    if (finalType.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาเลือกหรือพิมพ์ชื่อรายการ')),
      );
      return;
    }

    if (_isFromNotification && _isDoc && _nextExpiryDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาเลือกวันหมดอายุรอบถัดไป')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) {
        throw Exception('ไม่พบข้อมูลผู้ใช้');
      }

      final String effectiveMotoId = _effectiveMotoId;

      String historyPath;
      if (widget.data?['historyPath'] != null &&
          (widget.data!['historyPath'] as String).isNotEmpty) {
        historyPath = widget.data!['historyPath'] as String;
      } else if (effectiveMotoId.isNotEmpty) {
        historyPath = 'users/$uid/motos/$effectiveMotoId/history';
      } else {
        historyPath = 'users/$uid/history';
      }

      final optLabel = _effectiveOptionLabel;
      final String combinedNote = _noteCtrl.text.trim();

      // 1. บันทึก history (รวมอะไหล่ทดแทน/เกรดที่เลือก)
      final historyData = <String, dynamic>{
        'type': finalType,
        'category': _category,
        'mileage': newMileage,
        'cost': double.tryParse(_costCtrl.text.trim()) ?? 0.0,
        'note': combinedNote,
        'doneAt': Timestamp.fromDate(_doneDate),
        'date': Timestamp.fromDate(_doneDate),
        'motoId': effectiveMotoId,
        if (!_isDoc && !_isCustomService && _matchedPart != null)
          'part_id': _matchedPart!.partId,
        if (!_isDoc && !_isCustomService && _matchedPart != null)
          'part_category': _matchedPart!.category.name,
        if (!_isDoc && optLabel != null && optLabel.isNotEmpty)
          'selected_option': optLabel,
        'createdAt': Timestamp.now(),
      };
      await FirebaseFirestore.instance.collection(historyPath).add(historyData);

      // 2. อัปเดต mileage ของรถทั้งใน Firestore และใน MotoProvider ทันที
      if (newMileage > _currentMileage && effectiveMotoId.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(effectiveMotoId)
            .update({'distance': newMileage});

        if (mounted) {
          context.read<MotoProvider>().updateSelectedMotoDistance(
            newMileage,
            motoId: effectiveMotoId,
          );
        }
      }

      // 3. จัดการ Notification รอบถัดไป
      if (_isFromNotification) {
        final docPath = widget.data?['docPath'] as String?;
        if (docPath != null && docPath.isNotEmpty) {
          final docRef = FirebaseFirestore.instance.doc(docPath);
          if (_isDoc && _nextExpiryDate != null) {
            await docRef.update({
              'expiry_date': Timestamp.fromDate(_nextExpiryDate!),
              'updatedAt': Timestamp.now(),
            });
            await NotificationService().clearScheduledKeys(docRef.id);
          } else if (!_isDoc && _setNextRound) {
            final updates = <String, dynamic>{
              'updatedAt': Timestamp.now(),
              if (_matchedPart != null) 'part_id': _matchedPart!.partId,
              if (_matchedPart != null)
                'part_category': _matchedPart!.category.name,
              if (optLabel != null && optLabel.isNotEmpty)
                'selected_option': optLabel,
            };
            if (_nextServiceDate != null) {
              updates['expiry_date'] = Timestamp.fromDate(_nextServiceDate!);
            }
            if (_nextKmCtrl.text.trim().isNotEmpty) {
              updates['next_km'] = int.tryParse(_nextKmCtrl.text.trim());
            }
            if (_costCtrl.text.trim().isNotEmpty) {
              final c = double.tryParse(_costCtrl.text.trim());
              if (c != null && c > 0) updates['price'] = c;
            }
            await docRef.set(updates, SetOptions(merge: true));
            await NotificationService().clearScheduledKeys(docRef.id);
          }
        }
      } else {
        if (_isDoc && _nextExpiryDate != null) {
          final notiCol = effectiveMotoId.isNotEmpty
              ? FirebaseFirestore.instance
                    .collection('users')
                    .doc(uid)
                    .collection('motos')
                    .doc(effectiveMotoId)
                    .collection('notifications')
                    .doc('เอกสาร')
                    .collection(finalType)
              : FirebaseFirestore.instance
                    .collection('users')
                    .doc(uid)
                    .collection('notifications')
                    .doc('เอกสาร')
                    .collection(finalType);

          final snap = await notiCol.get();
          if (snap.docs.isNotEmpty) {
            final firstDoc = snap.docs.first;
            await firstDoc.reference.update({
              'expiry_date': Timestamp.fromDate(_nextExpiryDate!),
              'updatedAt': Timestamp.now(),
            });
            await NotificationService().clearScheduledKeys(firstDoc.id);
          } else {
            final newDoc = await notiCol.add({
              'type': finalType,
              'category': 'เอกสาร',
              'expiry_date': Timestamp.fromDate(_nextExpiryDate!),
              'createdAt': Timestamp.now(),
              'updatedAt': Timestamp.now(),
            });
            await NotificationService().clearScheduledKeys(newDoc.id);
          }
        } else if (!_isDoc && _setNextRound) {
          final notiData = <String, dynamic>{
            'type': finalType,
            'category': 'บริการ',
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
          if (_nextServiceDate != null) {
            notiData['expiry_date'] = Timestamp.fromDate(_nextServiceDate!);
          }
          if (_nextKmCtrl.text.trim().isNotEmpty) {
            notiData['next_km'] = int.tryParse(_nextKmCtrl.text.trim());
          }
          final costVal = double.tryParse(_costCtrl.text.trim());
          if (costVal != null && costVal > 0) {
            notiData['price'] = costVal;
          }

          if (effectiveMotoId.isNotEmpty) {
            final existingDoc =
                await ReminderHelper.findExistingServiceReminder(
                  uid: uid,
                  motoId: effectiveMotoId,
                  typeName: finalType,
                  partId: _isCustomService ? null : _matchedPart?.partId,
                );

            if (existingDoc != null && existingDoc.exists) {
              await existingDoc.reference.set(
                notiData,
                SetOptions(merge: true),
              );
              await NotificationService().clearScheduledKeys(existingDoc.id);
            } else {
              final reminderId = ReminderHelper.reminderDocIdFor(
                partId: _isCustomService ? null : _matchedPart?.partId,
                typeName: finalType,
              );
              final remRef = FirebaseFirestore.instance
                  .collection('users')
                  .doc(uid)
                  .collection('motos')
                  .doc(effectiveMotoId)
                  .collection('reminders')
                  .doc(reminderId);
              notiData['createdAt'] = Timestamp.now();
              await remRef.set(notiData, SetOptions(merge: true));
              await NotificationService().clearScheduledKeys(remRef.id);
            }
          } else {
            final notiCol = FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .collection('notifications')
                .doc('บริการ')
                .collection(finalType);
            final snap = await notiCol.get();
            if (snap.docs.isNotEmpty) {
              await snap.docs.first.reference.set(
                notiData,
                SetOptions(merge: true),
              );
              await NotificationService().clearScheduledKeys(
                snap.docs.first.id,
              );
            } else {
              notiData['createdAt'] = Timestamp.now();
              final added = await notiCol.add(notiData);
              await NotificationService().clearScheduledKeys(added.id);
            }
          }
        }
      }

      if (mounted) {
        context.read<MotoProvider>().notifyDataChanged();
      }
      NotificationService().fetchAndScheduleNotifications(force: true);

      // 4. แสดง Animation Done
      setState(() {
        _isSaving = false;
        _isDone = true;
      });
      await _doneController.forward();

      // 5. ปิด Sheet อย่างรวดเร็วไม่หน่วงมือ พร้อมเรียก callback
      await Future.delayed(const Duration(milliseconds: 650));
      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
      }
    } catch (e) {
      setState(() => _isSaving = false);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('เกิดข้อผิดพลาด: $e')));
      }
    }
  }

  Future<void> _pickDoneDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _doneDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() {
        _doneDate = picked;
        if (!_isDoc && _matchedPart != null && !_userEditedNextDate) {
          _nextServiceDate = _matchedPart!.calculateNextDate(
            picked,
            selectedOption: _useCustomPartSpec ? null : _selectedOption,
          );
        }
      });
    }
  }

  Future<void> _pickNextDate({required bool isNextExpiry}) async {
    final initial = isNextExpiry
        ? (widget.data?['expiry_date'] as Timestamp?)?.toDate() ??
              DateTime.now().add(const Duration(days: 365))
        : (_nextServiceDate ?? DateTime.now().add(const Duration(days: 90)));

    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(DateTime.now()) ? initial : DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime(2101),
    );
    if (picked != null && mounted) {
      setState(() {
        if (isNextExpiry) {
          _nextExpiryDate = picked;
        } else {
          _userEditedNextDate = true;
          _nextServiceDate = picked;
        }
      });
    }
  }

  Widget _buildServiceCatalogHint(AppColors colors) {
    if (_isDoc) return const SizedBox.shrink();

    final part = _matchedPart;
    if (part == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        child: TextField(
          controller: _customPartSpecCtrl,
          onChanged: (v) =>
              setState(() => _useCustomPartSpec = v.trim().isNotEmpty),
          decoration: _inputDeco(
            'ระบุยี่ห้อ / รุ่นอะไหล่ที่ใช้ (แท้ศูนย์ / เทียบ / แต่ง - ไม่บังคับ)',
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.primary.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(part.category.icon, size: 16, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'สเปคประจำรุ่น • ${part.category.labelTh}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
          if (part.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              part.note,
              style: TextStyle(fontSize: 12, color: Colors.grey[800]),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'อะไหล่ที่ใช้รอบนี้ (แท้ศูนย์ / อะไหล่ทดแทน / พิมพ์ยี่ห้อเอง):',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ...part.supportedOptions.map((opt) {
                final isSelected =
                    !_useCustomPartSpec && _selectedOption?.grade == opt.grade;
                return ChoiceChip(
                  label: Text(
                    '${opt.grade} (~${opt.estimatedPrice.toStringAsFixed(0)}฿)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: colors.primary.withValues(alpha: 0.18),
                  onSelected: (_) {
                    setState(() {
                      _useCustomPartSpec = false;
                      _selectedOption = opt;
                      if (!_userEditedCost) {
                        _costCtrl.text = opt.estimatedPrice.toStringAsFixed(0);
                      }
                      _userEditedNextKm = false;
                      _userEditedNextDate = false;
                      _recalculateNextScheduleInternal(part, opt);
                    });
                  },
                );
              }),
              ChoiceChip(
                avatar: const Icon(Icons.edit_rounded, size: 14),
                label: Text(
                  'ระบุยี่ห้อ / อะไหล่เทียบเอง',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: _useCustomPartSpec
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                selected: _useCustomPartSpec,
                selectedColor: colors.primary.withValues(alpha: 0.2),
                onSelected: (_) {
                  setState(() => _useCustomPartSpec = true);
                },
              ),
            ],
          ),
          if (_useCustomPartSpec) ...[
            const SizedBox(height: 8),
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

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final categoryColor = _isDoc ? colors.docBadge : colors.serviceBadge;
    final dropdownChoices = _isDoc ? kDocumentTypes : _serviceDropdownChoices;
    final safeSelectedType = dropdownChoices.contains(_selectedType)
        ? _selectedType
        : (dropdownChoices.isNotEmpty ? dropdownChoices.first : null);

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: _isDone
              ? _buildDoneView()
              : Column(
                  children: [
                    // Handle Bar
                    Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 4),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),

                    // Header
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _isDoc
                                ? Icons.description_rounded
                                : Icons.construction_rounded,
                            color: categoryColor,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _isFromNotification
                                  ? 'บันทึกการดำเนินการ'
                                  : 'เพิ่มประวัติทำรายการ',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),

                    // Category & Type Selector / Badge
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _isFromNotification
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: categoryColor.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      (widget.data?['type'] ?? '').toString(),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: categoryColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: categoryColor.withValues(
                                        alpha: 0.15,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      _category,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: categoryColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      setState(() {
                                        _category = 'เอกสาร';
                                        _selectedType = kDocumentTypes.first;
                                        _matchedPart = null;
                                        _selectedOption = null;
                                        _useCustomPartSpec = false;
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _isDoc
                                            ? colors.docBadge
                                            : Colors.grey[100],
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Center(
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.description_outlined,
                                              size: 16,
                                              color: _isDoc
                                                  ? Colors.white
                                                  : Colors.grey[700],
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'เอกสาร',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: _isDoc
                                                    ? Colors.white
                                                    : Colors.grey[700],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      final parts = _catalogParts;
                                      setState(() {
                                        _category = 'บริการ';
                                        _selectedType = parts.isNotEmpty
                                            ? parts.first.name
                                            : kServiceTypes.first;
                                        _userEditedCost = false;
                                        _userEditedNextKm = false;
                                        _userEditedNextDate = false;
                                        _useCustomPartSpec = false;
                                      });
                                      _syncMatchedPartAndDefaults();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: !_isDoc
                                            ? colors.serviceBadge
                                            : Colors.grey[100],
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Center(
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.construction_outlined,
                                              size: 16,
                                              color: !_isDoc
                                                  ? Colors.white
                                                  : Colors.grey[700],
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'งานบริการ',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: !_isDoc
                                                    ? Colors.white
                                                    : Colors.grey[700],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1),

                    // Form Content
                    Expanded(
                      child: SingleChildScrollView(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(20),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!_isFromNotification) ...[
                                _buildLabel('ประเภทรายการ'),
                                DropdownButtonFormField<String>(
                                  key: ValueKey(
                                    'tick_type_${_category}_${dropdownChoices.length}_$safeSelectedType',
                                  ),
                                  isExpanded: true,
                                  itemHeight: null,
                                  initialValue: safeSelectedType,
                                  decoration: _inputDeco('เลือกประเภท'),
                                  items: dropdownChoices.map((t) {
                                    final isCustom =
                                        t == _kCustomServiceSentinel;
                                    return DropdownMenuItem(
                                      value: t,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                        ),
                                        child: Text(
                                          t,
                                          style: isCustom
                                              ? const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.teal,
                                                )
                                              : null,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() {
                                        _selectedType = val;
                                        _userEditedCost = false;
                                        _userEditedNextKm = false;
                                        _userEditedNextDate = false;
                                        _useCustomPartSpec = false;
                                        _customPartSpecCtrl.clear();
                                      });
                                      _syncMatchedPartAndDefaults();
                                    }
                                  },
                                ),
                                if (_isCustomService) ...[
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _customServiceCtrl,
                                    decoration: _inputDeco(
                                      'พิมพ์ชื่อรายการซ่อม / อะไหล่ที่ทำเอง...',
                                    ),
                                    validator: (v) {
                                      if (_isCustomService &&
                                          (v == null || v.trim().isEmpty)) {
                                        return 'กรุณาพิมพ์ชื่อรายการ';
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                                const SizedBox(height: 16),
                              ],

                              _buildServiceCatalogHint(colors),

                              // วันที่ทำรายการ
                              _buildLabel('วันที่ทำรายการ'),
                              GestureDetector(
                                onTap: _pickDoneDate,
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.grey[100],
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Colors.grey[300]!,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.calendar_today_rounded,
                                        size: 18,
                                        color: Colors.grey,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        DateFormat(
                                          'dd/MM/yyyy',
                                        ).format(_doneDate),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      const Spacer(),
                                      const Text(
                                        'เปลี่ยนวัน',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.blue,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),

                              // เลขไมล์
                              _buildLabel('เลขไมล์ที่ทำรายการ (กม.)'),
                              TextFormField(
                                controller: _mileageCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _inputDeco(
                                  'เลขไมล์ (ปัจจุบัน: $_currentMileage)',
                                ),
                                validator: (v) {
                                  if (v == null || v.isEmpty) {
                                    return 'กรุณากรอกเลขไมล์';
                                  }
                                  final n = int.tryParse(v);
                                  if (n == null) return 'ตัวเลขเท่านั้น';
                                  if (n < _currentMileage) {
                                    return 'ต้องไม่น้อยกว่า $_currentMileage';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 16),

                              // ค่าใช้จ่าย
                              _buildLabel('ค่าใช้จ่ายจริง (บาท)'),
                              TextFormField(
                                controller: _costCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: _inputDeco('0.00'),
                                onChanged: (_) {
                                  _userEditedCost = true;
                                },
                              ),
                              const SizedBox(height: 16),

                              // รายละเอียด / บันทึกเพิ่มเติม
                              _buildLabel('รายละเอียด / บันทึกเพิ่มเติม'),
                              TextFormField(
                                controller: _noteCtrl,
                                maxLines: 3,
                                decoration: _inputDeco(
                                  'เช่น เปลี่ยนร้านนอก, อาการก่อนซ่อม, รับประกัน...',
                                ),
                              ),
                              const SizedBox(height: 20),

                              // ===== เอกสาร: วันหมดอายุรอบถัดไป =====
                              if (_isDoc) ...[
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _buildLabel('วันหมดอายุรอบถัดไป'),
                                    if (_isFromNotification)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.red.withValues(
                                            alpha: 0.1,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: const Text(
                                          'บังคับ',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.red,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      )
                                    else
                                      Text(
                                        '(เพื่อตั้งแจ้งเตือนรอบหน้า)',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                GestureDetector(
                                  onTap: () =>
                                      _pickNextDate(isNextExpiry: true),
                                  child: Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: Colors.grey[100],
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _nextExpiryDate == null
                                            ? Colors.grey[300]!
                                            : colors.docBadge,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.calendar_month_rounded,
                                          size: 18,
                                          color: _nextExpiryDate == null
                                              ? Colors.grey
                                              : colors.docBadge,
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          _nextExpiryDate == null
                                              ? 'เลือกวันหมดอายุรอบถัดไป'
                                              : DateFormat(
                                                  'dd/MM/yyyy',
                                                ).format(_nextExpiryDate!),
                                          style: TextStyle(
                                            color: _nextExpiryDate == null
                                                ? Colors.grey
                                                : Colors.black87,
                                            fontWeight: _nextExpiryDate != null
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],

                              // ===== บริการ: ตั้งรอบถัดไป =====
                              if (!_isDoc) ...[
                                Row(
                                  children: [
                                    Checkbox(
                                      value: _setNextRound,
                                      activeColor: colors.primary,
                                      onChanged: (v) => setState(
                                        () => _setNextRound = v ?? false,
                                      ),
                                    ),
                                    const Expanded(
                                      child: Text(
                                        'ตั้งรอบตรวจถัดไป (แก้ไขระยะทาง/วันเองได้อิสระ)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_setNextRound) ...[
                                  const SizedBox(height: 8),
                                  _buildLabel('ระยะกิโลเมตรถัดไป'),
                                  TextFormField(
                                    controller: _nextKmCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: _inputDeco('เช่น 5000'),
                                    onChanged: (_) {
                                      if (!_suppressAutoListeners) {
                                        _userEditedNextKm = true;
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 14),
                                  _buildLabel('วันที่ถัดไป (ไม่บังคับ)'),
                                  GestureDetector(
                                    onTap: () =>
                                        _pickNextDate(isNextExpiry: false),
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: Colors.grey[100],
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: Colors.grey[300]!,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.calendar_month_rounded,
                                            size: 18,
                                            color: Colors.grey,
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            _nextServiceDate == null
                                                ? 'เลือกวันที่ถัดไป'
                                                : DateFormat(
                                                    'dd/MM/yyyy',
                                                  ).format(_nextServiceDate!),
                                            style: TextStyle(
                                              color: _nextServiceDate == null
                                                  ? Colors.grey
                                                  : Colors.black87,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],

                              const SizedBox(height: 28),

                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: _isSaving ? null : _save,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: colors.primary,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 16,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: _isSaving
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text(
                                          'บันทึก',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildDoneView() {
    return Center(
      child: AnimatedBuilder(
        animation: _doneController,
        builder: (_, __) {
          return Opacity(
            opacity: _doneOpacity.value,
            child: Transform.scale(
              scale: _doneScale.value,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: Colors.green,
                      size: 64,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'ทำรายการเสร็จสิ้น',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'รายการนี้จะถูกบันทึกลงประวัติทำรายการของคุณ',
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    );
  }

  InputDecoration _inputDeco(String hint) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Colors.grey[100],
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.grey[300]!),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.grey[300]!),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}
