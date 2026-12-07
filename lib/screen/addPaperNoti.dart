import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../moto_provider.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../theme/app_theme.dart';
import 'uiverse_loader.dart';

class AddPaperNotificationScreen extends StatefulWidget {
  final String motoId;
  final String motoLabel;
  final Map<String, dynamic>? existingData; // ถ้ามี = mode แก้ไข
  final String? docPath; // path ใน Firestore สำหรับแก้ไข/ลบ

  const AddPaperNotificationScreen({
    super.key,
    required this.motoId,
    required this.motoLabel,
    this.existingData,
    this.docPath,
  });

  @override
  State<AddPaperNotificationScreen> createState() =>
      _AddPaperNotificationScreenState();
}

class _AddPaperNotificationScreenState
    extends State<AddPaperNotificationScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _checkingExisting = false;

  String? _detectedDocPath;
  String? get _effectiveDocPath => widget.docPath ?? _detectedDocPath;
  bool get _isEditMode => _effectiveDocPath != null;

  String? _selectedPaperType;
  DateTime? _selectedExpiryDate;
  bool _isEnabled = true;

  final List<String> _papers = [
    'พ.ร.บ.',
    'ภาษีประจำปี',
    'ใบขับขี่',
    'ตรวจสภาพรถ',
    'ประกันภัย',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.existingData != null) {
      final data = widget.existingData!;
      _selectedPaperType = data['type']?.toString();
      final Timestamp? ts = data['expiry_date'] as Timestamp?;
      _selectedExpiryDate = ts?.toDate();
      _isEnabled = data['is_enabled'] != false;
    }
  }

  IconData _iconForPaper(String? type) {
    switch (type) {
      case 'พ.ร.บ.':
        return Icons.verified_user_outlined;
      case 'ภาษีประจำปี':
        return Icons.receipt_long_rounded;
      case 'ใบขับขี่':
        return Icons.badge_outlined;
      case 'ตรวจสภาพรถ':
        return Icons.fact_check_outlined;
      case 'ประกันภัย':
        return Icons.health_and_safety_outlined;
      default:
        return Icons.description_outlined;
    }
  }

  Future<void> _checkExistingNotification(String type) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final bool requiresMoto = type != 'ใบขับขี่';
    if (requiresMoto && widget.motoId.isEmpty) return;

    setState(() => _checkingExisting = true);
    try {
      if (requiresMoto) {
        await ReminderHelper.migrateLegacyMotoNotificationsIfNeeded(
          uid: uid,
          motoId: widget.motoId,
        );
        final docId = ReminderHelper.paperReminderDocIdFor(type);
        final docSnap = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId)
            .collection('reminders')
            .doc(docId)
            .get();
        if (mounted) {
          if (docSnap.exists) {
            final data = docSnap.data() ?? const <String, dynamic>{};
            final Timestamp? ts = data['expiry_date'] as Timestamp?;
            setState(() {
              _detectedDocPath = docSnap.reference.path;
              _selectedExpiryDate = ts?.toDate();
              _isEnabled = data['is_enabled'] != false;
            });
          } else {
            setState(() {
              _detectedDocPath = null;
              _selectedExpiryDate = null;
              _isEnabled = true;
            });
          }
        }
      } else {
        final colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('notifications')
            .doc('เอกสาร')
            .collection(type);
        final snapshot = await colRef.get();
        if (snapshot.docs.isNotEmpty) {
          final doc = snapshot.docs.first;
          final data = doc.data();
          final Timestamp? ts = data['expiry_date'] as Timestamp?;
          if (mounted) {
            setState(() {
              _detectedDocPath = doc.reference.path;
              _selectedExpiryDate = ts?.toDate();
              _isEnabled = data['is_enabled'] != false;
            });
          }
        } else if (mounted) {
          setState(() {
            _detectedDocPath = null;
            _selectedExpiryDate = null;
            _isEnabled = true;
          });
        }
      }
    } catch (e) {
      debugPrint('Error checking existing notification: $e');
    } finally {
      if (mounted) setState(() => _checkingExisting = false);
    }
  }

  Future<void> _selectExpiryDate() async {
    final now = DateTime.now();
    final minDate = DateTime(now.year - 2, 1, 1);
    final maxDate = DateTime(now.year + 10, 12, 31);
    final rawInit = _selectedExpiryDate ?? now.add(const Duration(days: 365));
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

  String _expiryHintForPaper(String? type) {
    switch (type) {
      case 'พ.ร.บ.':
        return 'วันสิ้นสุดความคุ้มครองในตารางกรมธรรม์ พ.ร.บ.';
      case 'ภาษีประจำปี':
        return 'วันสิ้นอายุที่ระบุบนป้ายวงกลมภาษีประจำปี';
      case 'ใบขับขี่':
        return 'วันสิ้นอายุที่ระบุบนบัตรใบอนุญาตขับรถ';
      case 'ตรวจสภาพรถ':
        return 'วันครบกำหนดตรวจ ตรอ. ล่วงหน้าก่อนยื่นต่อภาษี';
      case 'ประกันภัย':
        return 'วันสิ้นสุดความคุ้มครองตามกรมธรรม์ประกันภัย';
      default:
        return 'แตะเพื่อเลือกวันหมดอายุของเอกสาร';
    }
  }

  Future<void> _saveData() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedPaperType == null || _selectedExpiryDate == null) {
      _showSnackBar('กรุณาเลือกประเภทเอกสารและวันหมดอายุ');
      return;
    }

    final bool requiresMoto = _selectedPaperType != 'ใบขับขี่';
    if (requiresMoto && widget.motoId.isEmpty) {
      _showSnackBar('ไม่พบข้อมูลรถ กรุณาเลือกรถก่อน');
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    setState(() => _loading = true);

    try {
      const category = 'เอกสาร';
      final type = _selectedPaperType!;
      final notificationData = <String, dynamic>{
        'expiry_date': Timestamp.fromDate(_selectedExpiryDate!),
        'type': type,
        'category': category,
        'is_enabled': _isEnabled,
        'updatedAt': Timestamp.now(),
      };

      if (requiresMoto) {
        await ReminderHelper.migrateLegacyMotoNotificationsIfNeeded(
          uid: uid,
          motoId: widget.motoId,
        );
        final docId = ReminderHelper.paperReminderDocIdFor(type);
        final docRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId)
            .collection('reminders')
            .doc(docId);
        final existing = await docRef.get();
        if (!existing.exists) {
          notificationData['createdAt'] = Timestamp.now();
        }
        await docRef.set(notificationData, SetOptions(merge: true));
        await NotificationService().clearScheduledKeys(docId);
      } else {
        final colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('notifications')
            .doc(category)
            .collection(type);
        final querySnap = await colRef.get();
        if (querySnap.docs.isNotEmpty) {
          final firstDoc = querySnap.docs.first;
          await firstDoc.reference.set(
            notificationData,
            SetOptions(merge: true),
          );
          await NotificationService().clearScheduledKeys(firstDoc.id);
          for (int i = 1; i < querySnap.docs.length; i++) {
            final dupDoc = querySnap.docs[i];
            await NotificationService().clearScheduledKeys(dupDoc.id);
            await dupDoc.reference.delete();
          }
        } else {
          notificationData['createdAt'] = Timestamp.now();
          final newDoc = await colRef.add(notificationData);
          await NotificationService().clearScheduledKeys(newDoc.id);
        }
      }

      if (mounted) {
        Navigator.pop(context, true);
        _showSnackBar(
          _isEditMode ? 'แก้ไขข้อมูลสำเร็จ!' : 'บันทึกการแจ้งเตือนสำเร็จ!',
        );
      }
    } catch (e) {
      _showSnackBar('เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteData() async {
    final docPath = _effectiveDocPath;
    if (docPath == null && _selectedPaperType == null) return;

    final confirm = await showAppDeleteConfirmDialog(
      context,
      title: 'ยืนยันการลบการแจ้งเตือน',
      message:
          'ต้องการลบรายการแจ้งเตือน "${_selectedPaperType ?? 'เอกสารนี้'}" ออกจากระบบใช่หรือไม่?',
      confirmLabel: 'ลบรายการแจ้งเตือน',
    );

    if (!confirm) return;

    setState(() => _loading = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && _selectedPaperType != null) {
        final bool requiresMoto = _selectedPaperType != 'ใบขับขี่';
        if (requiresMoto) {
          final docId = ReminderHelper.paperReminderDocIdFor(
            _selectedPaperType!,
          );
          await NotificationService().clearScheduledKeys(docId);
          await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('motos')
              .doc(widget.motoId)
              .collection('reminders')
              .doc(docId)
              .delete();
          final legacyCol = FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('motos')
              .doc(widget.motoId)
              .collection('notifications')
              .doc('เอกสาร')
              .collection(_selectedPaperType!);
          final legacySnap = await legacyCol.get();
          for (final doc in legacySnap.docs) {
            await NotificationService().clearScheduledKeys(doc.id);
            await doc.reference.delete();
          }
        } else {
          final colRef = FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('notifications')
              .doc('เอกสาร')
              .collection(_selectedPaperType!);
          final snap = await colRef.get();
          for (final doc in snap.docs) {
            await NotificationService().clearScheduledKeys(doc.id);
            await doc.reference.delete();
          }
        }
      } else if (docPath != null) {
        final docId = docPath.split('/').last;
        await NotificationService().clearScheduledKeys(docId);
        await FirebaseFirestore.instance.doc(docPath).delete();
      }

      if (mounted) {
        Navigator.pop(context, true);
        _showSnackBar('ลบรายการสำเร็จ');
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
    String? hintText,
    Widget? prefixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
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
                  color: colors.docBadge.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: colors.docBadge),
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

  Widget _buildMotoBannerCard(AppColors colors) {
    final isDriverLicense = _selectedPaperType == 'ใบขับขี่';
    final selectedMoto = context.watch<MotoProvider>().selectedMoto;
    final brand = (selectedMoto?['id']?.toString() == widget.motoId)
        ? (selectedMoto?['brand']?.toString())
        : widget.motoLabel.split(' ').firstOrNull;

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
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: isDriverLicense
                ? Icon(Icons.badge_outlined, color: colors.primary, size: 24)
                : buildMotoBrandLogo(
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
                  isDriverLicense
                      ? 'ข้อมูลส่วนบุคคลของผู้ขับขี่'
                      : 'รถจักรยานยนต์ที่ผูกแจ้งเตือน',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isDriverLicense
                      ? 'ใบอนุญาตขับรถ (แจ้งเตือนร่วมกันทั้งบัญชี)'
                      : (widget.motoLabel.isNotEmpty
                            ? widget.motoLabel
                            : 'ไม่ได้ระบุรถ'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRemainingDaysBadge() {
    if (_selectedExpiryDate == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exp = DateTime(
      _selectedExpiryDate!.year,
      _selectedExpiryDate!.month,
      _selectedExpiryDate!.day,
    );
    final diffDays = exp.difference(today).inDays;

    final Color bg;
    final Color fg;
    final String label;
    if (diffDays < 0) {
      bg = kDestructiveBg;
      fg = kDestructiveText;
      label = 'หมดอายุมาแล้ว ${diffDays.abs()} วัน';
    } else if (diffDays == 0) {
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFB45309);
      label = 'ครบกำหนดวันนี้';
    } else if (diffDays <= 30) {
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFB45309);
      label = 'เหลืออีก $diffDays วัน';
    } else {
      bg = const Color(0xFFECFDF5);
      fg = const Color(0xFF047857);
      label = 'เหลืออีก $diffDays วัน';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final bool lockedPaperType = widget.existingData != null;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(
          _isEditMode ? 'แก้ไขแจ้งเตือนเอกสาร' : 'เพิ่มแจ้งเตือนเอกสาร',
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
                    if (widget.motoLabel.isNotEmpty ||
                        _selectedPaperType == 'ใบขับขี่') ...[
                      _buildMotoBannerCard(colors),
                      const SizedBox(height: 14),
                    ],
                    _buildSectionCard(
                      colors: colors,
                      icon: Icons.folder_copy_outlined,
                      title: 'ประเภทเอกสารสำคัญ',
                      subtitle:
                          'เลือกเอกสารที่ต้องการให้ระบบแจ้งเตือนก่อนหมดอายุ',
                      children: [
                        if (!lockedPaperType) ...[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _papers.map((paper) {
                              final selected = _selectedPaperType == paper;
                              return InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  setState(() => _selectedPaperType = paper);
                                  _checkExistingNotification(paper);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? colors.primary.withValues(alpha: 0.1)
                                        : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: selected
                                          ? colors.primary
                                          : const Color(0xFFE2E8F0),
                                      width: selected ? 1.4 : 1.0,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _iconForPaper(paper),
                                        size: 16,
                                        color: selected
                                            ? colors.primary
                                            : const Color(0xFF64748B),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        paper,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: selected
                                              ? colors.primary
                                              : const Color(0xFF334155),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                        ],
                        DropdownButtonFormField<String>(
                          key: ValueKey('paper_$_selectedPaperType'),
                          isExpanded: true,
                          initialValue: _selectedPaperType,
                          decoration: _modernInputDecoration(
                            colors,
                            hintText: 'เลือกประเภทเอกสาร',
                            prefixIcon: Icon(
                              _iconForPaper(_selectedPaperType),
                              color: colors.primary,
                              size: 20,
                            ),
                          ),
                          items: _papers
                              .map(
                                (item) => DropdownMenuItem(
                                  value: item,
                                  child: Text(
                                    item,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: lockedPaperType
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setState(() => _selectedPaperType = val);
                                    _checkExistingNotification(val);
                                  }
                                },
                          validator: (v) =>
                              v == null ? 'กรุณาเลือกประเภทเอกสาร' : null,
                        ),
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
                        if (_selectedPaperType != null && _isEditMode) ...[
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
                                    'พบข้อมูล "$_selectedPaperType" ในระบบแล้ว ระบบจะอัปเดตทับรายการเดิม',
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
                      ],
                    ),
                    if (_selectedPaperType != null) ...[
                      const SizedBox(height: 14),
                      _buildSectionCard(
                        colors: colors,
                        icon: Icons.event_available_rounded,
                        title: 'กำหนดวันหมดอายุและการแจ้งเตือน',
                        subtitle: _expiryHintForPaper(_selectedPaperType),
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _selectExpiryDate,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _selectedExpiryDate != null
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
                                      color: colors.primary.withValues(
                                        alpha: 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      Icons.calendar_month_rounded,
                                      color: colors.primary,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'วันที่หมดอายุ',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _selectedExpiryDate == null
                                              ? 'แตะเพื่อเลือกวันที่หมดอายุ'
                                              : DateFormat(
                                                  'dd/MM/yyyy',
                                                ).format(_selectedExpiryDate!),
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight:
                                                _selectedExpiryDate == null
                                                ? FontWeight.w500
                                                : FontWeight.w800,
                                            color: _selectedExpiryDate == null
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF1E293B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _buildRemainingDaysBadge(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ActionChip(
                                avatar: Icon(
                                  Icons.update_rounded,
                                  size: 16,
                                  color: colors.primary,
                                ),
                                label: const Text(
                                  'ตั้งเป็นอีก 1 ปีข้างหน้า',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                backgroundColor: const Color(0xFFF8FAFC),
                                side: const BorderSide(
                                  color: Color(0xFFE2E8F0),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                onPressed: () {
                                  final base = DateTime.now();
                                  setState(() {
                                    _selectedExpiryDate = DateTime(
                                      base.year + 1,
                                      base.month,
                                      base.day,
                                    );
                                  });
                                },
                              ),
                              if (_selectedExpiryDate != null)
                                ActionChip(
                                  avatar: Icon(
                                    Icons.add_circle_outline_rounded,
                                    size: 16,
                                    color: colors.primary,
                                  ),
                                  label: const Text(
                                    'บวกเพิ่ม 1 ปีจากวันที่เลือก',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  backgroundColor: const Color(0xFFF8FAFC),
                                  side: const BorderSide(
                                    color: Color(0xFFE2E8F0),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  onPressed: () {
                                    final cur = _selectedExpiryDate!;
                                    setState(() {
                                      _selectedExpiryDate = DateTime(
                                        cur.year + 1,
                                        cur.month,
                                        cur.day,
                                      );
                                    });
                                  },
                                ),
                            ],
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
                                'แจ้งเตือนอัตโนมัติบนเครื่องและ LINE ก่อนถึงวันหมดอายุ',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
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
                          label: 'ลบรายการแจ้งเตือนเอกสารนี้',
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
