import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';
import 'addEvent.dart';
import 'empty_state_card.dart';
import 'package:moto/moto_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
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
    final motoId = context.watch<MotoProvider>().selectedMoto?['id']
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

      final list = snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();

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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาเลือกรถก่อนเพิ่มกิจกรรม')),
      );
      return;
    }
    final saved = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Addevent(existingData: moto)),
    );
    if (saved == true && mounted) {
      _loadEvents(moto['id']?.toString());
    }
  }

  void _showEventDetailDialog(Map<String, dynamic> eventItem) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(eventItem['title']?.toString() ?? 'กิจกรรม'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 14,
                    color: Colors.grey[600],
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'วันที่: ${eventItem['date'] ?? '-'}',
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(eventItem['detail']?.toString() ?? '-'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
        ],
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

                      return Card(
                        elevation: 0,
                        color: colors.surface,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: Colors.grey.withValues(alpha: 0.15),
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _showEventDetailDialog(eventItem),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(
                                    Icons.bookmark_rounded,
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
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            eventItem['title']?.toString() ??
                                                'ไม่ระบุหัวข้อ',
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.grey.withValues(
                                                alpha: 0.1,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              eventItem['date']?.toString() ??
                                                  '-',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.grey[700],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        eventItem['detail']?.toString() ??
                                            'ไม่ทราบรายละเอียด',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: Colors.grey[700],
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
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
                onPressed: _openAddEvent,
                child: const Icon(Icons.add),
              ),
            ),
        ],
      ),
    );
  }
}
