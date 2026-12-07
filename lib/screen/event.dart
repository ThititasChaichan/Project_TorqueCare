import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:moto/moto_provider.dart';
import 'package:provider/provider.dart';

import '../notification_service.dart';
import '../theme/app_theme.dart';
import 'addEvent.dart';
import 'empty_state_card.dart';
import 'uiverse_loader.dart';

class EventScreen extends StatefulWidget {
  const EventScreen({super.key});
  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  String? _lastMotoId;
  bool _initialized = false;
  bool _isLoading = true;
  int _fetchSeq = 0;
  List<Map<String, dynamic>> _events = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motoId = context
        .watch<MotoProvider>()
        .selectedMoto?['id']
        ?.toString();
    if (!_initialized || motoId != _lastMotoId) {
      _initialized = true;
      _lastMotoId = motoId;
      _loadEvents(motoId);
    }
  }

  Future<void> _loadEvents([String? targetMotoId]) async {
    final int seq = ++_fetchSeq;
    final motoId =
        targetMotoId ??
        context.read<MotoProvider>().selectedMoto?['id']?.toString();
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null || motoId == null || motoId.isEmpty) {
      if (mounted && seq == _fetchSeq) {
        setState(() {
          _events = [];
          _isLoading = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _events = [];
      });
    }

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(motoId)
          .collection('events')
          .get();

      if (!mounted || seq != _fetchSeq) return;

      final list =
          snapshot.docs.map((doc) {
            final data = Map<String, dynamic>.from(doc.data());
            data['id'] = doc.id;
            return data;
          }).toList()..sort((a, b) {
            final dA =
                '${(a['date'] ?? '').toString()} ${(a['time'] ?? '00:00').toString()}';
            final dB =
                '${(b['date'] ?? '').toString()} ${(b['time'] ?? '00:00').toString()}';
            return dB.compareTo(dA);
          });

      setState(() {
        _events = list;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error fetching moto events: $e');
      if (mounted && seq == _fetchSeq) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _openAddEvent() async {
    final moto = context.read<MotoProvider>().selectedMoto;
    if (moto == null || moto['id'] == null) {
      showAppToast(context, 'กรุณาเลือกรถก่อนเพิ่มกิจกรรม', isWarning: true);
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => Addevent(existingData: moto)),
    );
    if (saved == true && mounted) {
      _loadEvents(moto['id']?.toString());
    }
  }

  Future<void> _openEditEvent(Map<String, dynamic> eventItem) async {
    final moto = context.read<MotoProvider>().selectedMoto;
    if (moto == null || moto['id'] == null) return;

    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => Addevent(existingData: moto, eventItem: eventItem),
      ),
    );
    if (updated == true && mounted) {
      _loadEvents(moto['id']?.toString());
    }
  }

  Future<void> _deleteEvent(Map<String, dynamic> eventItem) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final motoId = context.read<MotoProvider>().selectedMoto?['id']?.toString();
    final eventId = eventItem['id']?.toString();
    if (uid == null ||
        motoId == null ||
        motoId.isEmpty ||
        eventId == null ||
        eventId.isEmpty) {
      return;
    }

    final confirm = await showAppDeleteConfirmDialog(
      context,
      title: 'ยืนยันการลบกิจกรรม',
      message:
          'ต้องการลบ "${eventItem['title'] ?? 'กิจกรรมนี้'}" ออกจากรายการบันทึกกิจกรรมใช่หรือไม่?',
      confirmLabel: 'ลบกิจกรรม',
    );

    if (!confirm || !mounted) return;

    try {
      await NotificationService().cancelEventReminder(eventId);
      final imgUrl = (eventItem['imageUrl'] ?? '').toString().trim();
      if (imgUrl.isNotEmpty) {
        try {
          await FirebaseStorage.instance
              .ref()
              .child('event_images/$uid/$motoId/$eventId.jpg')
              .delete();
        } catch (_) {}
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('motos')
          .doc(motoId)
          .collection('events')
          .doc(eventId)
          .delete();

      if (mounted) {
        showAppToast(context, 'ลบกิจกรรมสำเร็จ');
        _loadEvents(motoId);
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'เกิดข้อผิดพลาดในการลบ: $e', isError: true);
      }
    }
  }

  void _showEventDetailSheet(Map<String, dynamic> eventItem, AppColors colors) {
    final title = (eventItem['title'] ?? 'กิจกรรม').toString();
    final detail = (eventItem['detail'] ?? '-').toString().trim();
    final timeStr = (eventItem['time'] ?? '').toString().trim();
    final dateLabel = timeStr.isNotEmpty
        ? '${eventItem['date'] ?? '-'} • $timeStr น.'
        : '${eventItem['date'] ?? '-'}';
    final imageUrl = (eventItem['imageUrl'] ?? '').toString().trim();
    final isUpcoming = eventItem['isUpcomingPlan'] == true;
    final notifyEnabled = eventItem['notifyEnabled'] != false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          24 + MediaQuery.of(ctx).padding.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      isUpcoming
                          ? Icons.event_available_rounded
                          : Icons.bookmark_rounded,
                      color: colors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isUpcoming
                                ? (notifyEnabled
                                      ? 'นัดหมายล่วงหน้า • เปิดแจ้งเตือน'
                                      : 'นัดหมายล่วงหน้า')
                                : 'บันทึกเหตุการณ์',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'ตัวเลือกจัดการกิจกรรม',
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      color: Colors.grey[500],
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    onSelected: (action) {
                      Navigator.pop(ctx);
                      if (action == 'edit') {
                        _openEditEvent(eventItem);
                      } else if (action == 'delete') {
                        _deleteEvent(eventItem);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem<String>(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(
                              Icons.edit_note_rounded,
                              size: 19,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'แก้ไขข้อมูลกิจกรรม',
                                style: TextStyle(fontSize: 13.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: kDestructiveText,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'ลบกิจกรรมนี้ออก',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: kDestructiveText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 17,
                    color: Colors.grey[600],
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'วันและเวลา:',
                    style: TextStyle(fontSize: 13.5, color: Colors.grey[600]),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      dateLabel,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                  ),
                ],
              ),
              if (imageUrl.isNotEmpty) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(
                    imageUrl,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'รายละเอียดกิจกรรม',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey[600],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      detail.isEmpty ? '-' : detail,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF1E293B),
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'ปิดหน้าต่าง',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final selectedMoto = context.watch<MotoProvider>().selectedMoto;
    final hasMoto = selectedMoto != null && selectedMoto['id'] != null;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          RefreshIndicator(
            color: colors.primary,
            backgroundColor: colors.surface,
            onRefresh: () => _loadEvents(selectedMoto?['id']?.toString()),
            child: _isLoading
                ? Center(child: UiverseLoader())
                : _events.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 32, 20, 96),
                    children: [
                      AppEmptyStateCard(
                        colors: colors,
                        icon: Icons.event_note_rounded,
                        title: hasMoto
                            ? 'ยังไม่มีบันทึกกิจกรรมของรถคันนี้'
                            : 'ยังไม่ได้เลือกจักรยานยนต์',
                        subtitle: hasMoto
                            ? 'จดบันทึกเหตุการณ์สำคัญของรถคุณ เช่น ออกทริปเดินทาง การแต่งรถ อุบัติเหตุ หรือเรื่องราวสำคัญไว้ย้อนดูได้ทุกเมื่อ'
                            : 'กรุณาเลือกรถจักรยานยนต์จากแถบด้านบนเพื่อดูหรือเพิ่มบันทึกกิจกรรม',
                        actionLabel: hasMoto ? 'บันทึกกิจกรรมแรก' : null,
                        actionIcon: Icons.add_rounded,
                        onAction: hasMoto ? _openAddEvent : null,
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    itemCount: _events.length,
                    itemBuilder: (context, index) {
                      final eventItem = _events[index];
                      final isUpcoming = eventItem['isUpcomingPlan'] == true;

                      return Card(
                        elevation: 0,
                        color: colors.surface,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: Colors.grey.withValues(alpha: 0.16),
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _showEventDetailSheet(eventItem, colors),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(
                                      alpha: 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    isUpcoming
                                        ? Icons.event_available_rounded
                                        : Icons.bookmark_rounded,
                                    color: colors.primary,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        eventItem['title']?.toString() ??
                                            'ไม่ระบุหัวข้อ',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF1E293B),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF1F5F9),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              (eventItem['time'] ?? '')
                                                      .toString()
                                                      .trim()
                                                      .isNotEmpty
                                                  ? '${eventItem['date'] ?? '-'} • ${eventItem['time']} น.'
                                                  : (eventItem['date']
                                                            ?.toString() ??
                                                        '-'),
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF475569),
                                              ),
                                            ),
                                          ),
                                          if (isUpcoming)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: colors.primary
                                                    .withValues(alpha: 0.1),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    eventItem['notifyEnabled'] !=
                                                            false
                                                        ? Icons
                                                              .notifications_active_rounded
                                                        : Icons.event_rounded,
                                                    size: 12,
                                                    color: colors.primary,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    eventItem['notifyEnabled'] !=
                                                            false
                                                        ? 'นัดหมาย • แจ้งเตือน'
                                                        : 'นัดหมายล่วงหน้า',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: colors.primary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        eventItem['detail']?.toString() ??
                                            'ไม่ทราบรายละเอียด',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: Colors.grey[700],
                                          height: 1.4,
                                        ),
                                      ),
                                      if ((eventItem['imageUrl'] ?? '')
                                          .toString()
                                          .trim()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                          child: Image.network(
                                            eventItem['imageUrl'].toString(),
                                            height: 140,
                                            width: double.infinity,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                const SizedBox.shrink(),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.grey[400],
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_events.isNotEmpty)
            Positioned(
              right: 16,
              bottom: 40,
              child: FloatingActionButton(
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                onPressed: _openAddEvent,
                child: const Icon(Icons.add, size: 28),
              ),
            ),
        ],
      ),
    );
  }
}
