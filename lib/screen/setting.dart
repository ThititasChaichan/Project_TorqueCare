import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter_line_sdk/flutter_line_sdk.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:moto/main.dart';
import 'package:moto/screen/BaseLayout.dart';
import 'package:moto/screen/home.dart';
import 'package:moto/screen/manageAccounts.dart';
import 'package:moto/screen/motoProfile.dart';
import 'package:provider/provider.dart';

import '../auth_provider.dart';
import '../moto_provider.dart';
import '../notification_service.dart';
import '../test_noti_button.dart';
import '../thai_oil_price_service.dart';
import '../theme/app_theme.dart';
import 'fuel_bottom_sheet.dart';
import 'theme_selector_sheet.dart';

class SettingScreen extends StatefulWidget {
  final bool embedded;
  final ValueChanged<int>? onSelectTab;

  const SettingScreen({super.key, this.embedded = false, this.onSelectTab});

  @override
  State<SettingScreen> createState() => _SettingScreenState();
}

class _SettingScreenState extends State<SettingScreen> {
  Key _profileKey = UniqueKey();

  Future<void> _handleRefresh() async {
    setState(() {
      _profileKey = UniqueKey();
    });
    await Future.delayed(const Duration(milliseconds: 400));
  }

  void _refreshProfileHeader() {
    if (!mounted) return;
    setState(() {
      _profileKey = UniqueKey();
    });
  }

  Future<void> _confirmLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('ยืนยันการออกจากระบบ'),
        content: const Text('คุณต้องการออกจากระบบบัญชีปัจจุบันใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('ออกจากระบบ'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;
    context.read<MotoProvider>().resetSession();
    try {
      await NotificationService().cancelAllNotifications();
    } catch (_) {}
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    try {
      await LineSDK.instance.logout();
    } catch (_) {}
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const AuthGate()),
      (route) => false,
    );
  }

  /// ศูนย์บทความและคู่มือการดูแลรถครบ 3 หมวดตามขอบเขตงานวิจัย:
  /// 1) คู่มือบำรุงรักษาเบื้องต้น (อิงสเปครถที่เลือก)  2) วิธีตรวจสอบปัญหาทั่วไป  3) คำแนะนำขับขี่ถนอมรถ
  void _showBasicCareGuideSheet() {
    final provider = context.read<MotoProvider>();
    final moto = provider.selectedMoto;
    final specs = provider.selectedMotoProfile?.specs;

    final String bikeName = moto != null
        ? '${moto['brand'] ?? ''} ${moto['model'] ?? ''}'.trim()
        : '';
    final psi = specs?.tirePressurePsi;
    final oilLiters = specs?.oilCapacityLiters;
    final gearOilMl = specs?.gearOilCapacityLiters != null
        ? (specs!.gearOilCapacityLiters! * 1000).round()
        : null;

    final basicCareGuides = <Map<String, dynamic>>[
      {
        'icon': Icons.tire_repair_rounded,
        'title': '1. ลมยางและสภาพดอกยาง (เช็คทุก 1–2 สัปดาห์)',
        'detail': psi != null
            ? 'สเปค $bikeName: ล้อหน้า ${psi.front} PSI / ล้อหลังขี่คนเดียว ${psi.rearSolo} PSI${psi.rearPillion > 0 ? ' (ซ้อนท้าย ${psi.rearPillion} PSI)' : ''}\nควรวัดลมยางตอนยางเย็น หมั่นดูสะพานยาง (TWI) และรอยแตกลายงา'
            : 'วัดลมยางตอนยางเย็นตามคู่มือรถ (ทั่วไปล้อหน้า ~29 PSI / ล้อหลัง ~33 PSI) และตรวจร่องสะพานยางสม่ำเสมอ',
      },
      {
        'icon': Icons.oil_barrel_outlined,
        'title': '2. น้ำมันเครื่องและของเหลวหล่อลื่น',
        'detail': oilLiters != null
            ? 'ความจุน้ำมันเครื่องรุ่นนี้ประมาณ $oilLiters ลิตร${gearOilMl != null ? ' และเฟืองท้าย $gearOilMl มล.' : ''}\nอุ่นเครื่อง 2–3 นาทีแล้วดับเครื่องก่อนวัดระดับก้านวัด เปลี่ยนตามระยะไมล์หรืออายุเดือน'
            : 'ตรวจระดับก้านวัดน้ำมันเครื่องไม่ให้ต่ำกว่าขีดล่าง และเปลี่ยนถ่ายตามระยะไมล์หรือทุก 4–6 เดือน',
      },
      {
        'icon': Icons.album_outlined,
        'title': '3. ระบบเบรกและน้ำมันเบรก',
        'detail':
            'สังเกตความหนาผ้าเบรกและระดับน้ำมันเบรกในตาแมว หากบีบเบรกจมลึกหรือมีเสียงเหล็กสีกัน ควรเปลี่ยนผ้าเบรกทันที',
      },
      {
        'icon': Icons.settings_suggest_outlined,
        'title': '4. ระบบส่งกำลัง (สายพาน CVT / โซ่-สเตอร์)',
        'detail':
            '• รถออโตเมติก (CVT): เป่าฝุ่นห้องสายพานทุก 8,000–12,000 กม. และเปลี่ยนสายพานทุก ~20,000–24,000 กม.\n• รถเกียร์โซ่: ล้างและหล่อลื่นโซ่ทุก 500 กม. ตั้งระยะหย่อนโซ่ ~20–30 มม.',
      },
      {
        'icon': Icons.battery_charging_full_rounded,
        'title': '5. แบตเตอรี่ ระบบไฟ และไส้กรองอากาศ',
        'detail':
            'เช็คไฟหน้า ไฟท้าย ไฟเลี้ยว และไฟเบรกให้ติดครบ เปลี่ยนไส้กรองอากาศตามระยะเพื่อป้องกันส่วนผสมหนาและกินน้ำมัน',
      },
    ];

    final troubleshootingGuides = <Map<String, dynamic>>[
      {
        'icon': Icons.power_off_rounded,
        'title': '1. กดสตาร์ทมือไม่ติด หรือไดสตาร์ทหมุนอืด',
        'detail':
            '• ตรวจสอบไฟหน้าปัดและเสียงแตร: หากไฟหรี่หรือแตรเสียงเบา แบตเตอรี่อาจไฟอ่อน/เสื่อม\n• เช็คสวิตช์ขาตั้งเดี่ยว (Side Stand Switch), สวิตช์ Off-Run และบีบมือเบรกให้สุด\n• รถรีโมท Smart Key: เช็คถ่านรีโมท (CR2032) ว่าอ่อนหรืออยู่ในโหมดปิดสัญญาณหรือไม่',
      },
      {
        'icon': Icons.speed_rounded,
        'title': '2. เครื่องยนต์เดินเบาไม่เรียบ สะดุด หรือเร่งไม่ขึ้น',
        'detail':
            '• ไส้กรองอากาศอาจตันสะสมฝุ่น ทำให้ส่วนผสมอากาศไม่พอ\n• หัวเทียนเสื่อมสภาพหรือเขี้ยวสึก ควรตรวจเช็ค/เปลี่ยนตามระยะ\n• ลิ้นเร่งหรือหัวฉีดสกปรก หรือใช้น้ำมันเชื้อเพลิงค้างถังนานเกินไป',
      },
      {
        'icon': Icons.volume_up_rounded,
        'title': '3. เบรกมีเสียงดังจี๊ดๆ หรือเบรกไม่อยู่',
        'detail':
            '• หากมีฝุ่นทรายเกาะหลังลุยฝน ลองล้างน้ำสะอาดบริเวณจานเบรก\n• หากดังเหมือนเหล็กขูดกันตลอดเวลา แสดงว่าผ้าเบรกหมดถึงแผ่นเหล็ก ต้องเปลี่ยนทันทีป้องกันจานดิสก์เป็นรอยลึก',
      },
      {
        'icon': Icons.vibration_rounded,
        'title': '4. รถออกตัวสั่นกระตุก หรือแฮนด์ส่าย',
        'detail':
            '• รถออโตเมติกออกตัวสั่น: มักเกิดจากฝุ่นผ้าคลัตช์สะสมในกะโหลกคลัตช์หลัง ควรถอดล้างชุดข้าง\n• แฮนด์ส่าย/กินซ้าย-ขวา: เช็คแรงดันลมยางว่าอ่อนเกินไป ยางบวม หรือลูกปืนล้อ/ลูกปืนคอหลวม',
      },
      {
        'icon': Icons.thermostat_rounded,
        'title': '5. ไฟเตือนความร้อนโชว์ (รถระบายความร้อนด้วยน้ำ)',
        'detail':
            '• จอดพักในที่ปลอดภัยทันที ห้ามเปิดฝาหม้อน้ำขณะเครื่องร้อนจัดเด็ดขาด\n• ตรวจระดับน้ำยาหล่อเย็นในถังพักสำรอง พัดลมหม้อน้ำ และรอยรั่วซึมตามท่อยาง',
      },
    ];

    final ridingLongevityTips = <Map<String, dynamic>>[
      {
        'icon': Icons.wb_sunny_outlined,
        'title': '1. วอร์มเครื่องยนต์สั้นๆ 30–60 วินาทีก่อนออกตัว',
        'detail':
            'หลังสตาร์ทตอนเช้า ควรปล่อยเดินเบาสักครู่ให้น้ำมันเครื่องปั๊มไปหล่อลื่นชุดฝาสูบและลูกสูบทั่วถึงก่อนบิดคันเร่งหนัก',
      },
      {
        'icon': Icons.trending_up_rounded,
        'title': '2. เปิด-ปิดคันเร่งอย่างนุ่มนวล ไม่กระชาก',
        'detail':
            'การบิดกระชากจากจุดหยุดนิ่งทำให้สายพาน CVT สึกเร็ว หรือทำให้โซ่-สเตอร์และยางกันกระชากเสื่อมก่อนวัย แถมสิ้นเปลืองเชื้อเพลิงเพิ่มขึ้น 15–25%',
      },
      {
        'icon': Icons.landscape_outlined,
        'title': '3. ใช้ Engine Brake ร่วมกับเบรกหน้า-หลังเมื่อลงทางชัน',
        'detail':
            'ไม่ควรบีบเบรกแช่ยาวต่อเนื่องขณะลงเขาเพราะจะทำให้น้ำมันเบรกเดือด (Brake Fade) รถเกียร์ควรลดเกียร์ต่ำช่วยชะลอ ส่วนรถออโต้ไม่ควรปิดคันเร่งจนรอบตัดฟรี',
      },
      {
        'icon': Icons.people_outline_rounded,
        'title': '4. ปรับลมยางและไม่บรรทุกเกินพิกัดน้ำหนัก',
        'detail':
            'เมื่อมีผู้ซ้อนท้ายหรือสัมภาระ ควรเติมลมยางล้อหลังตามค่าซ้อนท้ายในคู่มือ เพื่อลดภาระแก้มยาง โช้คอัพ และลูกปืนล้อ',
      },
      {
        'icon': Icons.water_drop_outlined,
        'title': '5. การดูแลหลังขี่ลุยฝนหรือน้ำท่วมขัง',
        'detail':
            'หลีกเลี่ยงน้ำสูงเกินครึ่งล้อ/ท่อกรองอากาศ หลังลุยน้ำควรย้ำเบรกเบาๆ ให้ผ้าเบรกแห้ง ล้างโคลนและหยอดน้ำมันโซ่ทันทีหากเป็นรถโซ่ และเช็คน้ำมันเฟืองท้ายหากลุยน้ำลึก',
      },
    ];

    int selectedTab = 0;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentList = selectedTab == 0
              ? basicCareGuides
              : (selectedTab == 1
                    ? troubleshootingGuides
                    : ridingLongevityTips);

          Widget buildTabChip(int idx, String label) {
            final active = selectedTab == idx;
            return Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setSheetState(() => selectedTab = idx),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 9,
                    horizontal: 6,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? const Color(0xFF1E293B)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: active ? Colors.white : Colors.grey[700],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.menu_book_rounded, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'คู่มือและบทความการดูแลจักรยานยนต์',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (bikeName.isNotEmpty)
                              Text(
                                'ข้อมูลอ้างอิงสำหรับ $bikeName',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      children: [
                        buildTabChip(0, 'ดูแลเบื้องต้น'),
                        buildTabChip(1, 'เช็คอาการเสีย'),
                        buildTabChip(2, 'ขับขี่ถนอมรถ'),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      16,
                      20,
                      MediaQuery.of(ctx).padding.bottom + 24,
                    ),
                    itemCount: currentList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, idx) {
                      final g = currentList[idx];
                      final IconData iconData = g['icon'] as IconData;
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                iconData,
                                size: 20,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    g['title'] as String,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    g['detail'] as String,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.5,
                                      color: Colors.grey[700],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// ตั้งค่าปั๊มและชนิดน้ำมันเริ่มต้นสำหรับดึงราคาอัตโนมัติ
  Future<void> _showFuelDefaultSettingsSheet() async {
    final (initStation, initFuel) =
        await ThaiOilPriceService.loadUserPreferences();
    if (!mounted) return;

    ThaiFuelStation selectedStation = initStation;
    String selectedFuel =
        (initFuel != null && kThaiFuelTypes.contains(initFuel))
        ? initFuel
        : kThaiFuelTypes.first;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(ctx).padding.bottom + 24,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.local_gas_station_rounded, size: 22),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'ค่าเริ่มต้นปั๊มและชนิดน้ำมัน',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Text(
                  'ระบบจะเลือกปั๊มและชนิดน้ำมันนี้ให้อัตโนมัติทุกครั้งที่เปิดหน้าบันทึกเติมน้ำมัน',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey[600]),
                ),
                const SizedBox(height: 16),
                const Text(
                  'สถานีบริการน้ำมันที่ใช้ประจำ',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ThaiFuelStation.values.map((st) {
                    final active = selectedStation == st;
                    return ChoiceChip(
                      label: Text(st.labelTh),
                      selected: active,
                      selectedColor: st.brandColor.withValues(alpha: 0.18),
                      onSelected: (_) =>
                          setSheetState(() => selectedStation = st),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                const Text(
                  'ชนิดเชื้อเพลิงเริ่มต้น',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kThaiFuelTypes.map((f) {
                    final active = selectedFuel == f;
                    return ChoiceChip(
                      label: Text(f),
                      selected: active,
                      selectedColor: kFuelAccentColor.withValues(alpha: 0.18),
                      onSelected: (_) => setSheetState(() => selectedFuel = f),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      await ThaiOilPriceService.saveUserPreferences(
                        station: selectedStation,
                        fuelType: selectedFuel,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        showAppToast(
                          context,
                          'บันทึกค่าเริ่มต้น: ${selectedStation.labelTh} • $selectedFuel แล้ว',
                        );
                      }
                    },
                    child: const Text('บันทึกค่าเริ่มต้น'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// ตั้งค่าการแจ้งเตือนในเครื่อง & เชื่อมต่อบัญชี LINE
  Future<void> _showNotificationAndLineSheet() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    bool isLineLinked = false;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      isLineLinked = doc.data()?['isLineLinked'] == true;
    } catch (_) {}

    final notiService = NotificationService();
    final (initLeadDays, initLeadKm) = await notiService.loadAlertPreferences();
    int selectedLeadDays = initLeadDays;
    int selectedLeadKm = initLeadKm;
    bool savingLeadPrefs = false;

    if (!mounted) return;

    bool syncingLocal = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(ctx).padding.bottom + 24,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.notifications_active_outlined, size: 22),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'ตั้งค่าการแจ้งเตือน & LINE',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'กำหนดระยะแจ้งเตือนล่วงหน้าด้วยตัวเอง',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'เตือนล่วงหน้าก่อนถึงวันครบกำหนด',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[800],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: NotificationService.kLeadDayOptions.map((
                            d,
                          ) {
                            final active = selectedLeadDays == d;
                            return ChoiceChip(
                              label: Text('$d วัน'),
                              selected: active,
                              onSelected: savingLeadPrefs
                                  ? null
                                  : (_) async {
                                      setSheetState(() {
                                        selectedLeadDays = d;
                                        savingLeadPrefs = true;
                                      });
                                      await notiService.saveAlertPreferences(
                                        leadDays: selectedLeadDays,
                                        leadKm: selectedLeadKm,
                                      );
                                      if (ctx.mounted) {
                                        setSheetState(
                                          () => savingLeadPrefs = false,
                                        );
                                      }
                                    },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'เตือนล่วงหน้าก่อนครบระยะไมล์ (กม.)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[800],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: NotificationService.kLeadKmOptions.map((
                            km,
                          ) {
                            final active = selectedLeadKm == km;
                            return ChoiceChip(
                              label: Text('$km กม.'),
                              selected: active,
                              onSelected: savingLeadPrefs
                                  ? null
                                  : (_) async {
                                      setSheetState(() {
                                        selectedLeadKm = km;
                                        savingLeadPrefs = true;
                                      });
                                      await notiService.saveAlertPreferences(
                                        leadDays: selectedLeadDays,
                                        leadKm: selectedLeadKm,
                                      );
                                      if (ctx.mounted) {
                                        setSheetState(
                                          () => savingLeadPrefs = false,
                                        );
                                      }
                                    },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: syncingLocal
                                ? null
                                : () async {
                                    setSheetState(() => syncingLocal = true);
                                    await NotificationService()
                                        .fetchAndScheduleNotifications(
                                          force: true,
                                        );
                                    if (ctx.mounted) {
                                      setSheetState(() => syncingLocal = false);
                                    }
                                    if (mounted) {
                                      showAppToast(
                                        context,
                                        'ซิงก์ตารางแจ้งเตือนล่าสุดเรียบร้อยแล้ว',
                                      );
                                    }
                                  },
                            icon: syncingLocal
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: const Text(
                              'ซิงก์ตารางแจ้งเตือนในเครื่องใหม่',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'แจ้งเตือนและสรุปสิ้นเดือนผ่าน LINE',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isLineLinked
                                    ? const Color(
                                        0xFF06C755,
                                      ).withValues(alpha: 0.12)
                                    : Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isLineLinked
                                    ? 'เชื่อมต่อแล้ว'
                                    : 'ยังไม่เชื่อมต่อ',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isLineLinked
                                      ? const Color(0xFF06C755)
                                      : Colors.grey[700],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'ส่งการ์ดสรุปรายการใกล้ครบกำหนดและรายงานค่าใช้จ่ายประจำเดือนอัตโนมัติทุกวันสิ้นเดือน',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.grey[600],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (isLineLinked) ...[
                          const SizedBox(
                            width: double.infinity,
                            child: TestNotiButton(),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: TextButton(
                              onPressed: () async {
                                await context
                                    .read<AuthProvider>()
                                    .unlinkLineForNotifications(context);
                                if (ctx.mounted) {
                                  setSheetState(() => isLineLinked = false);
                                }
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFDC2626),
                              ),
                              child: const Text('ยกเลิกการผูกบัญชี LINE'),
                            ),
                          ),
                        ] else
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                await context
                                    .read<AuthProvider>()
                                    .linkLineForNotifications(context);
                                final refreshed = await FirebaseFirestore
                                    .instance
                                    .collection('users')
                                    .doc(user.uid)
                                    .get();
                                if (ctx.mounted) {
                                  setSheetState(() {
                                    isLineLinked =
                                        refreshed.data()?['isLineLinked'] ==
                                        true;
                                  });
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF06C755),
                                foregroundColor: Colors.white,
                              ),
                              icon: Image.asset(
                                'assets/Line_Rounded_Solid_icon.png',
                                width: 20,
                                height: 20,
                              ),
                              label: const Text('เชื่อมต่อบัญชี LINE'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// แผ่นข้อมูลเกี่ยวกับแอปพลิเคชัน
  void _showAboutAppSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(
          22,
          12,
          22,
          MediaQuery.of(ctx).padding.bottom + 24,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F3D33),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.two_wheeler_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Moto Maintenance & Log',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'เวอร์ชัน 1.0.0 • ระบบผู้ช่วยดูแลรถจักรยานยนต์',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Text(
              'ออกแบบมาเพื่อช่วยให้เจ้าของรถจักรยานยนต์ติดตามรอบซ่อมบำรุงตามสเปคประจำรุ่น ต่ออายุเอกสารสำคัญ บันทึกค่าน้ำมันพร้อมคำนวณอัตราสิ้นเปลือง และวิเคราะห์สถิติค่าใช้จ่ายรายเดือน/รายปีได้อย่างครบถ้วนในที่เดียว',
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: Colors.grey[800],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ความสามารถหลักของระบบ',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '• ตารางเช็คระยะอัจฉริยะตามระยะไมล์และอายุเดือนของแต่ละรุ่น\n'
                    '• ดึงราคาน้ำมันหน้าปั๊มประจำวันอัตโนมัติ พร้อมคำนวณ กม./ลิตร\n'
                    '• แจ้งเตือนผ่านเครื่องและ LINE Flex Card พร้อมสรุปยอดทุกสิ้นเดือน\n'
                    '• ส่งออกรายงานผลเป็นไฟล์ CSV (Excel), รูปภาพ PNG และข้อความสรุป',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.55,
                      color: Colors.grey[700],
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
                child: const Text('ปิดหน้าต่าง'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final colors = context.watch<ThemeProvider>().colors;

    final Widget content = ColoredBox(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: colors.primary,
          backgroundColor: Colors.white,
          onRefresh: _handleRefresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: screenWidth * 0.05,
                vertical: screenHeight * 0.02,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ProfileSection(
                    key: _profileKey,
                    onAccountUpdated: _refreshProfileHeader,
                  ),
                  SizedBox(height: screenHeight * 0.02),

                  Divider(color: Colors.grey[600], thickness: 1),
                  SizedBox(height: screenHeight * 0.02),

                  // หมวดรถและการดูแล (ใช้งานได้จริงทุกปุ่ม ไม่มีปุ่มว่าง)
                  buildMenuButton(
                    context,
                    screenWidth,
                    icon: Icons.motorcycle,
                    label: 'จัดการยานพาหนะของฉัน',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              const MotoProfilePage(allowBack: true),
                        ),
                      );
                    },
                  ),

                  buildMenuButton(
                    context,
                    screenWidth,
                    icon: Icons.build,
                    label: 'การดูแลจักรยานยนต์เบื้องต้น',
                    onPressed: _showBasicCareGuideSheet,
                  ),

                  buildMenuButton(
                    context,
                    screenWidth,
                    icon: Icons.local_gas_station,
                    label: 'ค่าเริ่มต้นปั๊มและชนิดน้ำมัน',
                    onPressed: _showFuelDefaultSettingsSheet,
                  ),

                  SizedBox(height: screenHeight * 0.015),
                  Divider(color: Colors.grey[600], thickness: 1),
                  SizedBox(height: screenHeight * 0.02),

                  // หมวดระบบแจ้งเตือน หน้าตาแอป และข้อมูลระบบ
                  buildMenuButton(
                    context,
                    screenWidth,
                    icon: Icons.notifications_active,
                    label: 'ตั้งค่าการแจ้งเตือน & เชื่อมต่อ LINE',
                    onPressed: _showNotificationAndLineSheet,
                  ),

                  Builder(
                    builder: (context) {
                      final themeProvider = context.watch<ThemeProvider>();
                      return buildMenuButton(
                        context,
                        screenWidth,
                        icon: Icons.palette_outlined,
                        label:
                            'ธีมสีและหน้าตาแอป (${themeProvider.currentTheme.name})',
                        onPressed: () {
                          ThemeSelectorSheet.show(context);
                        },
                      );
                    },
                  ),

                  buildMenuButton(
                    context,
                    screenWidth,
                    icon: Icons.info_outline,
                    label: 'เกี่ยวกับแอปพลิเคชัน',
                    onPressed: _showAboutAppSheet,
                  ),

                  buildMenuButton(
                    context,
                    screenWidth,
                    icon: Icons.logout,
                    iconColor: const Color(0xFFDC2626),
                    textColor: const Color(0xFFDC2626),
                    label: 'ออกจากระบบ',
                    onPressed: _confirmLogout,
                  ),

                  SizedBox(height: screenHeight * 0.03),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.embedded) {
      return content;
    }

    return Scaffold(
      appBar: buildCustomAppBarforthispage(context: context, title: 'Setting'),
      backgroundColor: Colors.white,
      body: content,
    );
  }

  /// ✅ ปุ่มเมนูหน้า Setting คงสไตล์ดั้งเดิม (พื้นเทาอ่อน ขอบมน ไม่ผูกสีตามธีม)
  Widget buildMenuButton(
    BuildContext context,
    double screenWidth, {
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    Color? iconColor,
    Color? textColor,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: screenWidth * 0.03),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
            padding: EdgeInsets.symmetric(
              vertical: screenWidth * 0.032,
              horizontal: screenWidth * 0.04,
            ),
            alignment: Alignment.centerLeft,
            backgroundColor: const Color.fromARGB(255, 241, 241, 241),
            foregroundColor: Colors.black,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: screenWidth * 0.06,
                color: iconColor ?? Colors.black87,
              ),
              SizedBox(width: screenWidth * 0.035),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: (screenWidth * 0.043).clamp(14.0, 17.5),
                    fontWeight: FontWeight.w500,
                    color: textColor ?? Colors.black,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: Colors.grey[500],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ✅ AppBar Responsive (ใช้แถวหัวข้อร่วมกับ BaseLayout เพื่อให้ตำแหน่งปุ่มเมนูและโลโก้ตรงกันเป๊ะ 100%)
PreferredSizeWidget buildCustomAppBarforthispage({
  required BuildContext context,
  required String title,
}) {
  final screenHeight = MediaQuery.of(context).size.height;
  final colors = context.watch<ThemeProvider>().colors;
  final double headerRowHeight = (screenHeight * 0.072).clamp(52.0, 64.0);
  final double barHeight = 4.0 + headerRowHeight + 8.0;

  return PreferredSize(
    preferredSize: Size.fromHeight(barHeight),
    child: AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: colors.appBarBg,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      flexibleSpace: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 4),
            buildSharedAppBarTopRow(
              context: context,
              title: title,
              colors: colors,
              onMenuPressed: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                } else {
                  Navigator.pushReplacement(
                    context,
                    PageRouteBuilder(
                      pageBuilder: (context, animation, secondaryanimation) =>
                          BaseLayout(body: const HomeScreen(), activeIndex: 0),
                      transitionsBuilder:
                          (context, animation, secondaryanimation, child) {
                            return FadeTransition(
                              opacity: animation,
                              child: child,
                            );
                          },
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// ✅ Profile Section (ดึงโปรไฟล์จากบัญชีอีเมล/Google อัตโนมัติถ้ามี และคงปุ่มสีฟ้าดั้งเดิม)
class ProfileSection extends StatelessWidget {
  final VoidCallback? onAccountUpdated;

  const ProfileSection({super.key, this.onAccountUpdated});

  static String _firstNonEmpty(Iterable<String?> candidates) {
    for (final c in candidates) {
      final v = (c ?? '').trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  Future<Map<String, dynamic>?> fetchUserData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    Map<String, dynamic> docData = const {};
    final docRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
    try {
      final doc = await docRef.get();
      docData = doc.data() ?? const {};
    } catch (e) {
      debugPrint('Error reading user profile doc: $e');
    }

    final resolvedEmail = AuthProvider.pickBestDisplayEmail([
      docData['email']?.toString(),
      ...user.providerData.map((p) => p.email),
      user.email,
    ]);

    final emailPrefix =
        (resolvedEmail.contains('@') &&
            !AuthProvider.isSyntheticLineEmail(resolvedEmail))
        ? resolvedEmail.split('@').first.trim()
        : '';

    final resolvedName = _firstNonEmpty([
      docData['username']?.toString(),
      user.displayName,
      ...user.providerData.map((p) => p.displayName),
      emailPrefix,
    ]);

    final resolvedPhotoUrl = _firstNonEmpty([
      docData['photoUrl']?.toString(),
      user.photoURL,
      ...user.providerData.map((p) => p.photoURL),
    ]);

    // ซิงก์ข้อมูลจากบัญชีอีเมลลง Firestore อัตโนมัติเฉพาะฟิลด์ที่ยังว่าง (ไม่ทับข้อมูลที่ผู้ใช้แก้ไขเอง)
    final backfill = <String, dynamic>{};
    if ((docData['email'] ?? '').toString().trim().isEmpty &&
        resolvedEmail.isNotEmpty) {
      backfill['email'] = resolvedEmail;
    }
    if ((docData['username'] ?? '').toString().trim().isEmpty &&
        resolvedName.isNotEmpty) {
      backfill['username'] = resolvedName;
    }
    if ((docData['photoUrl'] ?? '').toString().trim().isEmpty &&
        resolvedPhotoUrl.isNotEmpty) {
      backfill['photoUrl'] = resolvedPhotoUrl;
    }
    if (backfill.isNotEmpty) {
      docRef.set(backfill, SetOptions(merge: true)).catchError((_) {});
    }

    return {
      ...docData,
      'username': resolvedName.isNotEmpty ? resolvedName : 'ผู้ใช้งาน',
      'email': AuthProvider.formatDisplayEmail(resolvedEmail),
      'photoUrl': resolvedPhotoUrl,
    };
  }

  Widget _buildProfileAvatar(String photoUrl, double radius) {
    final double diameter = radius * 2;
    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.grey[200],
      ),
      clipBehavior: Clip.antiAlias,
      child: photoUrl.isNotEmpty
          ? Image.network(
              photoUrl,
              width: diameter,
              height: diameter,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Image.asset(
                'assets/default_avatar.png',
                width: diameter,
                height: diameter,
                fit: BoxFit.cover,
              ),
            )
          : Image.asset(
              'assets/default_avatar.png',
              width: diameter,
              height: diameter,
              fit: BoxFit.cover,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return FutureBuilder<Map<String, dynamic>?>(
      future: fetchUserData(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(16.0),
            child: CircularProgressIndicator(),
          );
        } else if (!snapshot.hasData || snapshot.data == null) {
          return const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text('ไม่พบข้อมูลผู้ใช้'),
          );
        }

        final userData = snapshot.data!;
        final name = (userData['username'] ?? 'ผู้ใช้งาน').toString();
        final email = (userData['email'] ?? 'ไม่มีอีเมล').toString();
        final photoUrl = (userData['photoUrl'] ?? '').toString();

        return Padding(
          padding: EdgeInsets.all(screenWidth * 0.04),
          child: Row(
            children: [
              _buildProfileAvatar(photoUrl, screenWidth * 0.10),
              SizedBox(width: screenWidth * 0.05),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: (screenWidth * 0.044).clamp(15.0, 19.0),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: screenWidth * 0.015),
                    Text(
                      email,
                      style: TextStyle(
                        fontSize: (screenWidth * 0.036).clamp(12.5, 15.5),
                        color: Colors.grey[700],
                      ),
                      softWrap: true,
                    ),
                    SizedBox(height: screenWidth * 0.025),
                    ElevatedButton.icon(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const ManageAccountsScreen(),
                          ),
                        );
                        onAccountUpdated?.call();
                      },
                      icon: Icon(
                        Icons.manage_accounts,
                        size: screenWidth * 0.059,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'จัดการบัญชีผู้ใช้',
                        style: TextStyle(color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        elevation: 4,
                        shadowColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: screenWidth * 0.04,
                          vertical: screenWidth * 0.02,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
