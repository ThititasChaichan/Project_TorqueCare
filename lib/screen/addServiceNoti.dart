import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../notification_service.dart';
import '../theme/app_theme.dart';
import 'package:provider/provider.dart';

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
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _checkingExisting = false;

  String? _detectedDocPath;
  String? get _effectiveDocPath => widget.docPath ?? _detectedDocPath;
  bool get _isEditMode => _effectiveDocPath != null;

  String? _selectedServiceType;
  double? _selectedPrice;
  DateTime? _selectedExpiryDate;
  int? _selectedKm; // ระยะกิโลเมตรถัดไปที่ต้องเปลี่ยน

  final List<String> _services = [
    'ถ่ายน้ำมันเครื่อง',
    'เปลี่ยนยาง',
    'เปลี่ยนผ้าเบรก',
    'เช็คระยะ',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.existingData != null) {
      final data = widget.existingData!;
      _selectedServiceType = data['type'];
      _selectedPrice = (data['price'] as num?)?.toDouble();
      _selectedKm = (data['next_km'] as num?)?.toInt();
      final Timestamp? ts = data['expiry_date'] as Timestamp?;
      _selectedExpiryDate = ts?.toDate();
    }
  }

  Future<void> _checkExistingNotification(String type) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || widget.motoId.isEmpty) return;

    setState(() => _checkingExisting = true);
    try {
      final colRef = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(widget.motoId)
          .collection('notifications')
          .doc('บริการ')
          .collection(type);

      final snapshot = await colRef.get();
      if (snapshot.docs.isNotEmpty) {
        final doc = snapshot.docs.first;
        final data = doc.data() as Map<String, dynamic>;
        final Timestamp? ts = data['expiry_date'] as Timestamp?;
        if (mounted) {
          setState(() {
            _detectedDocPath = doc.reference.path;
            _selectedPrice = (data['price'] as num?)?.toDouble();
            _selectedKm = (data['next_km'] as num?)?.toInt();
            _selectedExpiryDate = ts?.toDate();
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _detectedDocPath = null;
            _selectedPrice = null;
            _selectedKm = null;
            _selectedExpiryDate = null;
          });
        }
      }
    } catch (e) {
      debugPrint('Error checking existing service notification: $e');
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
        title: const Text('ระบุราคา'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: 'โปรดใส่ราคา'),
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
    final controller = TextEditingController(
      text: _selectedKm?.toString(),
    );
    final int? result = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ระยะที่ต้องเปลี่ยนครั้งถัดไป'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            hintText: 'เช่น 5000',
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

    if (_selectedServiceType == null) {
      _showSnackBar('กรุณาเลือกประเภทบริการ');
      return;
    }
    if (_selectedExpiryDate == null && _selectedKm == null) {
      _showSnackBar('กรุณาใส่วันหมดอายุ หรือระยะกิโลเมตร อย่างน้อย 1 อย่าง');
      return;
    }
    if (widget.motoId.isEmpty) {
      _showSnackBar('ไม่พบข้อมูลรถ กรุณาเลือกรถก่อน');
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    setState(() => _loading = true);

    try {
      final notificationData = <String, dynamic>{
        'price': _selectedPrice,
        'next_km': _selectedKm,
        'type': _selectedServiceType,
        'expiry_date': _selectedExpiryDate != null
            ? Timestamp.fromDate(_selectedExpiryDate!)
            : null,
        'updatedAt': Timestamp.now(),
      };

      final colRef = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(widget.motoId)
          .collection('notifications')
          .doc('บริการ')
          .collection(_selectedServiceType!);

      final querySnap = await colRef.get();

      if (querySnap.docs.isNotEmpty) {
        // อัปเดตรายการเดิม
        final firstDoc = querySnap.docs.first;
        await firstDoc.reference.set(notificationData, SetOptions(merge: true));
        await NotificationService().clearScheduledKeys(firstDoc.id);

        // กำจัดเอกสารซ้ำซ้อนในอดีตถ้ามี
        for (int i = 1; i < querySnap.docs.length; i++) {
          final dupDoc = querySnap.docs[i];
          await NotificationService().clearScheduledKeys(dupDoc.id);
          await dupDoc.reference.delete();
        }
      } else {
        // เพิ่มใหม่ 1 รายการ
        notificationData['createdAt'] = Timestamp.now();
        final newDoc = await colRef.add(notificationData);
        await NotificationService().clearScheduledKeys(newDoc.id);
      }

      if (mounted) {
        Navigator.pop(context, true);
        _showSnackBar(
            _isEditMode ? 'แก้ไขข้อมูลสำเร็จ!' : 'บันทึกการแจ้งเตือนสำเร็จ!');
      }
    } catch (e) {
      _showSnackBar('เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteData() async {
    final docPath = _effectiveDocPath;
    if (docPath == null && _selectedServiceType == null) return;

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content:
            Text('ต้องการลบรายการ "${_selectedServiceType ?? ''}" นี้ใช่ไหม?'),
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
      if (uid != null && _selectedServiceType != null && widget.motoId.isNotEmpty) {
        final colRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('motos')
            .doc(widget.motoId)
            .collection('notifications')
            .doc('บริการ')
            .collection(_selectedServiceType!);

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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _buildDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('ประเภทบริการ',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _selectedServiceType,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.grey[200],
            border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          items: _services
              .map((item) =>
                  DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: widget.existingData != null
              ? null
              : (val) {
                  if (val != null) {
                    setState(() => _selectedServiceType = val);
                    _checkExistingNotification(val);
                  }
                },
          validator: (v) => v == null ? 'กรุณาเลือกประเภทบริการ' : null,
        ),
      ],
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
        Text(label,
            style:
                const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
        title:
            Text(_isEditMode ? 'แก้ไขการแจ้งเตือน' : 'เพิ่มการแจ้งเตือนบริการ'),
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
                          color: colors.primary.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: colors.primary.withOpacity(0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.motorcycle, color: colors.primary),
                            const SizedBox(width: 8),
                            Text(
                              widget.motoLabel,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: colors.primary,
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
                    if (_selectedServiceType != null && _isEditMode) ...[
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
                    const SizedBox(height: 16),
                    if (_selectedServiceType != null) ...[
                      _buildTappableField(
                        label: 'ราคา (ไม่บังคับ)',
                        value: _selectedPrice == null
                            ? 'โปรดใส่ราคา'
                            : '${_selectedPrice!.toStringAsFixed(0)} บาท',
                        onTap: _selectPrice,
                      ),
                      const SizedBox(height: 16),
                      _buildTappableField(
                        label: 'ระยะกิโลเมตรถัดไป (ไม่บังคับ)',
                        value: _selectedKm == null
                            ? 'โปรดใส่ระยะกิโลเมตร'
                            : '$_selectedKm กม.',
                        onTap: _selectKm,
                      ),
                      const SizedBox(height: 16),
                      _buildTappableField(
                        label: 'วันหมดอายุ (ไม่บังคับ)',
                        value: _selectedExpiryDate == null
                            ? 'เลือกวันหมดอายุ'
                            : DateFormat('dd/MM/yyyy')
                                .format(_selectedExpiryDate!),
                        onTap: _selectExpiryDate,
                        suffixIcon: const Icon(Icons.calendar_today),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '* ต้องใส่อย่างน้อย 1 อย่าง ระหว่างวันหมดอายุ หรือ ระยะกิโลเมตร',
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
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          child: Text(
                            _isEditMode ? 'บันทึกการแก้ไข' : 'บันทึกข้อมูล',
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold),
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