import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../input_hint_helper.dart';
import '../notification_service.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';

class Addevent extends StatefulWidget {
  final Map<String, dynamic> existingData;
  final Map<String, dynamic>? eventItem;

  const Addevent({super.key, required this.existingData, this.eventItem});

  @override
  State<Addevent> createState() => _AddeventState();
}

class _AddeventState extends State<Addevent> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController titleController = TextEditingController();
  final TextEditingController dateController = TextEditingController();
  final TextEditingController timeController = TextEditingController();
  final TextEditingController detailController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  DateTime? _pickedDate;
  TimeOfDay _pickedTime = TimeOfDay.now();
  File? _selectedImageFile;
  String? _existingImageUrl;
  bool _removeExistingImage = false;

  bool _isUpcomingPlan = false;
  bool _enableReminder = true;
  bool _saving = false;
  String? userId;
  String? motoId;

  bool get _isEditMode =>
      widget.eventItem != null &&
      (widget.eventItem!['id']?.toString().isNotEmpty ?? false);

  String get _motoLabel {
    final brand = (widget.existingData['brand'] ?? '').toString().trim();
    final model = (widget.existingData['model'] ?? '').toString().trim();
    final plate = formatPlateWithProvince(
      widget.existingData['plate'],
      widget.existingData['plateProvince'],
    );
    final base = [brand, model].where((s) => s.isNotEmpty).join(' ');
    return plate.isNotEmpty && plate != '-' ? '$base ($plate)' : base;
  }

  @override
  void initState() {
    super.initState();
    userId = FirebaseAuth.instance.currentUser?.uid;
    motoId = widget.existingData['id']?.toString();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (_isEditMode) {
      final ev = widget.eventItem!;
      titleController.text = (ev['title'] ?? '').toString();
      detailController.text = (ev['detail'] ?? '').toString();
      final rawDate = (ev['date'] ?? '').toString().trim();
      final parsed = DateTime.tryParse(rawDate);
      _pickedDate = parsed != null
          ? DateTime(parsed.year, parsed.month, parsed.day)
          : today;
      _pickedTime =
          _parseTimeOfDay(ev['time']?.toString()) ??
          TimeOfDay(hour: now.hour, minute: now.minute);
      final rawImg = (ev['imageUrl'] ?? '').toString().trim();
      _existingImageUrl = rawImg.isNotEmpty ? rawImg : null;
      _isUpcomingPlan =
          ev['isUpcomingPlan'] == true || _pickedDate!.isAfter(today);
      _enableReminder = ev['notifyEnabled'] != false;
      dateController.text = rawDate.isNotEmpty
          ? rawDate
          : _formatIsoDate(_pickedDate!);
      timeController.text = _formatTime24(_pickedTime);
    } else {
      _pickedDate = today;
      _pickedTime = TimeOfDay(hour: now.hour, minute: now.minute);
      dateController.text = _formatIsoDate(_pickedDate!);
      timeController.text = _formatTime24(_pickedTime);
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    dateController.dispose();
    timeController.dispose();
    detailController.dispose();
    super.dispose();
  }

  TimeOfDay? _parseTimeOfDay(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parts = raw.trim().split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  String _formatTime24(TimeOfDay t) {
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  String _formatIsoDate(DateTime d) {
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  void _switchMode(bool upcoming) {
    if (_isUpcomingPlan == upcoming) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    setState(() {
      _isUpcomingPlan = upcoming;
      if (!upcoming && _pickedDate != null && _pickedDate!.isAfter(today)) {
        _pickedDate = today;
        dateController.text = _formatIsoDate(today);
      } else if (upcoming &&
          _pickedDate != null &&
          _pickedDate!.isBefore(today)) {
        final tomorrow = today.add(const Duration(days: 1));
        _pickedDate = tomorrow;
        dateController.text = _formatIsoDate(tomorrow);
      }
    });
  }

  Future<void> _pickImageSource() async {
    final colors = context.read<ThemeProvider>().colors;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(ctx).padding.bottom + 20,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'แนบรูปภาพประกอบกิจกรรม',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.photo_library_outlined,
                  color: colors.primary,
                  size: 20,
                ),
              ),
              title: const Text(
                'เลือกรูปภาพจากแกลเลอรี',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            const SizedBox(height: 4),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.photo_camera_outlined,
                  color: colors.primary,
                  size: 20,
                ),
              ),
              title: const Text(
                'ถ่ายภาพใหม่ด้วยกล้อง',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );

    if (source == null) return;
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (picked != null && mounted) {
        setState(() {
          _selectedImageFile = File(picked.path);
          _removeExistingImage = false;
        });
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'ไม่สามารถเลือกรูปภาพได้: $e', isError: true);
      }
    }
  }

  Future<void> _saveMoto() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (userId == null || motoId == null || motoId!.isEmpty) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (!_isUpcomingPlan &&
        _pickedDate != null &&
        _pickedDate!.isAfter(today)) {
      showAppToast(
        context,
        'โหมดบันทึกเหตุการณ์ที่ผ่านมาไม่สามารถเลือกวันที่ล่วงหน้าได้ (หากเป็นนัดหมายให้สลับเป็นโหมดนัดหมายล่วงหน้า)',
        isWarning: true,
      );
      return;
    }

    setState(() => _saving = true);

    final eventsCol = FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('motos')
        .doc(motoId)
        .collection('events');

    final bool shouldNotify = _isUpcomingPlan && _enableReminder;
    final payload = <String, dynamic>{
      'title': titleController.text.trim(),
      'date': dateController.text.trim(),
      'time': timeController.text.trim(),
      'detail': detailController.text.trim(),
      'isUpcomingPlan': _isUpcomingPlan,
      'notifyEnabled': shouldNotify,
      'updatedAt': Timestamp.now(),
    };

    try {
      String savedEventId;
      if (_isEditMode) {
        savedEventId = widget.eventItem!['id'].toString();
        await eventsCol.doc(savedEventId).update(payload);
      } else {
        payload['createdAt'] = Timestamp.now();
        final newDoc = await eventsCol.add(payload);
        savedEventId = newDoc.id;
      }

      final storageRef = FirebaseStorage.instance.ref().child(
        'event_images/$userId/$motoId/$savedEventId.jpg',
      );
      if (_selectedImageFile != null) {
        await storageRef.putFile(_selectedImageFile!);
        final downloadUrl = await storageRef.getDownloadURL();
        await eventsCol.doc(savedEventId).update({'imageUrl': downloadUrl});
      } else if (_removeExistingImage && _existingImageUrl != null) {
        try {
          await storageRef.delete();
        } catch (_) {}
        await eventsCol.doc(savedEventId).update({
          'imageUrl': FieldValue.delete(),
        });
      }

      final notiService = NotificationService();
      if (shouldNotify && _pickedDate != null) {
        final combinedDateTime = DateTime(
          _pickedDate!.year,
          _pickedDate!.month,
          _pickedDate!.day,
          _pickedTime.hour,
          _pickedTime.minute,
        );
        await notiService.scheduleEventReminder(
          eventId: savedEventId,
          title: titleController.text.trim(),
          eventDate: combinedDateTime,
          motoLabel: _motoLabel,
          detail:
              'เวลา ${timeController.text.trim()} น. • ${detailController.text.trim()}',
        );
      } else {
        await notiService.cancelEventReminder(savedEventId);
      }

      if (mounted) {
        Navigator.pop(context, true);
        showAppToast(
          context,
          _isEditMode
              ? 'แก้ไขกิจกรรมสำเร็จ'
              : (shouldNotify
                    ? 'บันทึกนัดหมายและตั้งเวลาแจ้งเตือนสำเร็จ'
                    : 'บันทึกเหตุการณ์สำเร็จ'),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showAppToast(context, 'เกิดข้อผิดพลาด: $e', isError: true);
      }
    }
  }

  Future<void> _deleteCurrentEvent() async {
    if (!_isEditMode || _saving) return;
    if (userId == null || motoId == null || motoId!.isEmpty) return;

    final confirm = await showAppDeleteConfirmDialog(
      context,
      title: 'ยืนยันการลบกิจกรรม',
      message:
          'ต้องการลบ "${titleController.text.trim()}" ออกจากรายการบันทึกกิจกรรมใช่หรือไม่?',
      confirmLabel: 'ลบกิจกรรม',
    );

    if (!confirm || !mounted) return;

    setState(() => _saving = true);
    try {
      final eventId = widget.eventItem!['id'].toString();
      await NotificationService().cancelEventReminder(eventId);
      if (_existingImageUrl != null && _existingImageUrl!.isNotEmpty) {
        try {
          await FirebaseStorage.instance
              .ref()
              .child('event_images/$userId/$motoId/$eventId.jpg')
              .delete();
        } catch (_) {}
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection('motos')
          .doc(motoId)
          .collection('events')
          .doc(eventId)
          .delete();

      if (mounted) {
        Navigator.pop(context, true);
        showAppToast(context, 'ลบกิจกรรมสำเร็จ');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showAppToast(context, 'ลบไม่สำเร็จ: $e', isError: true);
      }
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final DateTime firstDate = _isUpcomingPlan
        ? today
        : DateTime(now.year - 10, 1, 1);
    final DateTime lastDate = _isUpcomingPlan
        ? DateTime(now.year + 5, 12, 31)
        : today;

    DateTime initDate = _pickedDate ?? today;
    if (initDate.isBefore(firstDate)) initDate = firstDate;
    if (initDate.isAfter(lastDate)) initDate = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null && mounted) {
      setState(() {
        _pickedDate = picked;
        dateController.text = _formatIsoDate(picked);
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _pickedTime,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _pickedTime = picked;
        timeController.text = _formatTime24(picked);
      });
    }
  }

  InputDecoration _modernInputDecoration(
    AppColors colors, {
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      alignLabelWithHint: true,
      counterText: '',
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

  Widget _buildMotoBannerCard(AppColors colors) {
    final brand = widget.existingData['brand']?.toString();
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
                  'บันทึกกิจกรรมสำหรับรถคันนี้',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _motoLabel.isNotEmpty ? _motoLabel : 'รถจักรยานยนต์ของคุณ',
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

  Widget _buildModeSelector(AppColors colors) {
    Widget buildChip({
      required bool selected,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
            decoration: BoxDecoration(
              color: selected ? colors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: colors.primary.withValues(alpha: 0.22),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? Colors.white : const Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Colors.white
                            : const Color(0xFF475569),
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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          buildChip(
            selected: !_isUpcomingPlan,
            icon: Icons.history_edu_rounded,
            label: 'เหตุการณ์ที่ผ่านมา',
            onTap: () => _switchMode(false),
          ),
          buildChip(
            selected: _isUpcomingPlan,
            icon: Icons.event_available_rounded,
            label: 'นัดหมาย / ทริปล่วงหน้า',
            onTap: () => _switchMode(true),
          ),
        ],
      ),
    );
  }

  Widget _buildImageAttachmentSection(AppColors colors) {
    final bool hasNewFile = _selectedImageFile != null;
    final bool hasExistingUrl =
        !_removeExistingImage &&
        _existingImageUrl != null &&
        _existingImageUrl!.isNotEmpty;

    if (!hasNewFile && !hasExistingUrl) {
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _pickImageSource,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.add_a_photo_outlined,
                  color: colors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'แนบรูปภาพประกอบกิจกรรม',
                style: TextStyle(
                  fontSize: 13.8,
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'ถ่ายภาพใหม่ หรือเลือกรูปจากแกลเลอรี (ไม่บังคับ)',
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 190,
            child: hasNewFile
                ? Image.file(_selectedImageFile!, fit: BoxFit.cover)
                : Image.network(
                    _existingImageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        size: 36,
                        color: Colors.grey[400],
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Wrap(
              spacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: _pickImageSource,
                  icon: const Icon(Icons.photo_camera_back_outlined, size: 18),
                  label: const Text('เปลี่ยนรูปภาพ'),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _selectedImageFile = null;
                      _removeExistingImage = true;
                    });
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: kDestructiveText,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text(
                    'ลบรูปออก',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFF334155),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(
          _isEditMode ? 'แก้ไขกิจกรรม / นัดหมาย' : 'บันทึกกิจกรรม / นัดหมาย',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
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
              _buildMotoBannerCard(colors),
              const SizedBox(height: 14),
              _buildSectionCard(
                colors: colors,
                icon: _isUpcomingPlan
                    ? Icons.event_available_rounded
                    : Icons.bookmark_added_outlined,
                title: 'ข้อมูลหลักของกิจกรรม',
                subtitle: _isUpcomingPlan
                    ? 'วางแผนนัดหมายล่วงหน้า พร้อมตั้งเตือนก่อนถึงวันจริง'
                    : 'จดบันทึกเรื่องราว การแต่งรถ หรือทริปที่ผ่านมา',
                children: [
                  _buildModeSelector(colors),
                  const SizedBox(height: 16),
                  _fieldLabel(
                    _isUpcomingPlan ? 'หัวข้อนัดหมาย / ทริป' : 'หัวข้อกิจกรรม',
                  ),
                  TextFormField(
                    controller: titleController,
                    inputFormatters: AppInputFormatters.singleLine(
                      maxLength: 80,
                    ),
                    decoration: _modernInputDecoration(
                      colors,
                      hintText: _isUpcomingPlan
                          ? 'เช่น นัดเช็คระยะศูนย์, ออกทริปเขาใหญ่เสาร์หน้า'
                          : 'เช่น เปลี่ยนท่อไอเสีย, ล้างโซ่เคลือบเงา, ออกทริปน่าน',
                      prefixIcon: Icon(
                        Icons.title_rounded,
                        size: 19,
                        color: colors.primary,
                      ),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'กรุณากรอกหัวข้อกิจกรรม'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel(
                              _isUpcomingPlan
                                  ? 'วันที่นัดหมาย'
                                  : 'วันที่เกิดเหตุการณ์',
                            ),
                            TextFormField(
                              controller: dateController,
                              readOnly: true,
                              onTap: _pickDate,
                              decoration: _modernInputDecoration(
                                colors,
                                hintText: 'เลือกวันที่',
                                suffixIcon: Icon(
                                  Icons.calendar_month_rounded,
                                  size: 19,
                                  color: colors.primary,
                                ),
                              ),
                              validator: (v) => v == null || v.trim().isEmpty
                                  ? 'กรุณาเลือกวันที่'
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('เวลา'),
                            TextFormField(
                              controller: timeController,
                              readOnly: true,
                              onTap: _pickTime,
                              decoration: _modernInputDecoration(
                                colors,
                                hintText: 'เลือกเวลา',
                                suffixIcon: Icon(
                                  Icons.schedule_rounded,
                                  size: 19,
                                  color: colors.primary,
                                ),
                              ),
                              validator: (v) => v == null || v.trim().isEmpty
                                  ? 'เลือกเวลา'
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_isUpcomingPlan) ...[
                    const SizedBox(height: 14),
                    Container(
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.22),
                        ),
                      ),
                      child: SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 2,
                        ),
                        activeThumbColor: colors.primary,
                        value: _enableReminder,
                        onChanged: (v) => setState(() => _enableReminder = v),
                        title: const Text(
                          'แจ้งเตือนล่วงหน้าบนเครื่อง',
                          style: TextStyle(
                            fontSize: 13.8,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        subtitle: const Text(
                          'เตือนล่วงหน้า 1 วัน (09:00 น.) และเช้าวันนัดหมาย (08:00 น.)',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              _buildSectionCard(
                colors: colors,
                icon: Icons.notes_rounded,
                title: 'รายละเอียดและรูปภาพประกอบ',
                subtitle: 'บันทึกรายละเอียดเพิ่มเติมและแนบภาพถ่ายเก็บไว้ย้อนดู',
                children: [
                  _fieldLabel('รายละเอียดกิจกรรม'),
                  TextFormField(
                    controller: detailController,
                    maxLines: 4,
                    maxLength: 500,
                    decoration: _modernInputDecoration(
                      colors,
                      hintText: _isUpcomingPlan
                          ? 'เช่น จุดนัดพบ ปตท.วิภาวดี เวลา 06:30 น. เตรียมเช็คลมยางก่อนเดินทาง'
                          : 'เช่น ระยะทางไป-กลับ 380 กม. รถวิ่งสมูทดี หรือบันทึกรายละเอียดไว้ย้อนดู',
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'กรุณากรอกรายละเอียด'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  _fieldLabel('รูปภาพประกอบ (ไม่บังคับ)'),
                  _buildImageAttachmentSection(colors),
                ],
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _saveMoto,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(52),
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
                    _saving
                        ? 'กำลังบันทึก...'
                        : (_isEditMode
                              ? 'บันทึกการแก้ไข'
                              : (_isUpcomingPlan
                                    ? 'บันทึกนัดหมาย'
                                    : 'บันทึกเหตุการณ์')),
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
                  label: 'ลบกิจกรรมนี้ออก',
                  onPressed: _saving ? null : _deleteCurrentEvent,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
