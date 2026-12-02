import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../notification_service.dart';
import '../theme/app_theme.dart';
import 'package:provider/provider.dart';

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
    // ถ้าเป็น mode แก้ไข ให้ pre-fill ข้อมูลเดิม
    if (widget.existingData != null) {
      final data = widget.existingData!;
      _selectedPaperType = data['type'];
      final Timestamp? ts = data['expiry_date'] as Timestamp?;
      _selectedExpiryDate = ts?.toDate();
    }
  }

  Future<void> _checkExistingNotification(String type) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final bool requiresMoto = type != 'ใบขับขี่';
    if (requiresMoto && widget.motoId.isEmpty) return;

    setState(() => _checkingExisting = true);
    try {
      CollectionReference colRef;
      if (requiresMoto) {
        colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId)
            .collection('notifications')
            .doc('เอกสาร')
            .collection(type);
      } else {
        colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('notifications')
            .doc('เอกสาร')
            .collection(type);
      }

      final snapshot = await colRef.get();
      if (snapshot.docs.isNotEmpty) {
        final doc = snapshot.docs.first;
        final data = doc.data() as Map<String, dynamic>;
        final Timestamp? ts = data['expiry_date'] as Timestamp?;
        if (mounted) {
          setState(() {
            _detectedDocPath = doc.reference.path;
            _selectedExpiryDate = ts?.toDate();
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _detectedDocPath = null;
            // ยังไม่มีข้อมูลในระบบ ให้ผู้ใช้เลือกวันที่ใหม่
            _selectedExpiryDate = null;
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

    if (_selectedPaperType == null || _selectedExpiryDate == null) {
      _showSnackBar('กรุณาเลือกประเภทและวันหมดอายุ');
      return;
    }

    // ใบขับขี่ไม่ต้องผูกกับรถ แต่ประเภทอื่นต้องมี motoId
    final bool requiresMoto = _selectedPaperType != 'ใบขับขี่';
    if (requiresMoto && widget.motoId.isEmpty) {
      _showSnackBar('ไม่พบข้อมูลรถ กรุณาเลือกรถก่อน');
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    setState(() => _loading = true);

    try {
      final notificationData = <String, dynamic>{
        'expiry_date': Timestamp.fromDate(_selectedExpiryDate!),
        'type': _selectedPaperType,
        'updatedAt': Timestamp.now(),
      };

      final category = 'เอกสาร';
      final type = _selectedPaperType!;

      CollectionReference colRef;
      if (requiresMoto) {
        colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId)
            .collection('notifications')
            .doc(category)
            .collection(type);
      } else {
        colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('notifications')
            .doc(category)
            .collection(type);
      }

      // ตรวจสอบเอกสารที่มีอยู่ทั้งหมดใน collection นี้
      final querySnap = await colRef.get();

      if (querySnap.docs.isNotEmpty) {
        // อัปเดตเอกสารแรกที่พบ
        final firstDoc = querySnap.docs.first;
        await firstDoc.reference.set(notificationData, SetOptions(merge: true));
        await NotificationService().clearScheduledKeys(firstDoc.id);

        // หากมีเอกสารซ้ำซ้อนในอดีต (duplicates) ลบทิ้งให้สะอาด
        for (int i = 1; i < querySnap.docs.length; i++) {
          final dupDoc = querySnap.docs[i];
          await NotificationService().clearScheduledKeys(dupDoc.id);
          await dupDoc.reference.delete();
        }
      } else {
        // ยังไม่เคยมี -> สร้างใหม่ 1 รายการ
        notificationData['createdAt'] = Timestamp.now();
        final newDoc = await colRef.add(notificationData);
        await NotificationService().clearScheduledKeys(newDoc.id);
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

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content: Text(
          'ต้องการลบรายการ "${_selectedPaperType ?? ''}" นี้ใช่ไหม?',
        ),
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
      if (uid != null && _selectedPaperType != null) {
        final bool requiresMoto = _selectedPaperType != 'ใบขับขี่';
        CollectionReference colRef;
        if (requiresMoto) {
          colRef = FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('motos')
              .doc(widget.motoId)
              .collection('notifications')
              .doc('เอกสาร')
              .collection(_selectedPaperType!);
        } else {
          colRef = FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('notifications')
              .doc('เอกสาร')
              .collection(_selectedPaperType!);
        }

        // ลบเอกสารทั้งหมดใน collection นี้ (รวมถึงอันซ้ำซ้อนถ้ามี)
        final snap = await colRef.get();
        for (final doc in snap.docs) {
          await NotificationService().clearScheduledKeys(doc.id);
          await doc.reference.delete();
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _buildDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'ประเภทการดำเนินการ',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _selectedPaperType,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.grey[200],
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          items: _papers
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: widget.existingData != null
              ? null // หากเข้ามาจากการกดแก้ไขการ์ดเจาะจง จะไม่ให้เปลี่ยนประเภท
              : (val) {
                  if (val != null) {
                    setState(() => _selectedPaperType = val);
                    _checkExistingNotification(val);
                  }
                },
          validator: (v) => v == null ? 'กรุณาเลือกประเภท' : null,
        ),
      ],
    );
  }

  Widget _buildDateField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'วันที่หมดอายุ',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: _selectExpiryDate,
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
                Text(
                  _selectedExpiryDate == null
                      ? 'เลือกวันหมดอายุ'
                      : DateFormat('dd/MM/yyyy').format(_selectedExpiryDate!),
                ),
                const Icon(Icons.calendar_today),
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
        title: Text(_isEditMode ? 'แก้ไขการแจ้งเตือน' : 'เพิ่มการแจ้งเตือน'),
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
                    // แสดงรถที่ผูกอยู่ (read-only)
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
                            Icon(
                              Icons.motorcycle,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                widget.motoLabel,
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
                    _buildDropdown(),
                    if (_checkingExisting) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        backgroundColor: Colors.transparent,
                        color: colors.primary,
                      ),
                    ],
                    if (_selectedPaperType != null && _isEditMode) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade400),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.edit_note,
                                color: Colors.amber.shade800, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'พบข้อมูล "$_selectedPaperType" ในระบบแล้ว (โหมดแก้ไขข้อมูลเดิม)',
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
                    const SizedBox(height: 16),
                    if (_selectedPaperType != null) ...[
                      _buildDateField(),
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
