import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// รูปแบบธีมสีทั้งหมดที่ผู้ใช้สามารถเลือกได้
enum AppThemePreset {
  defaultGreen, // สีเขียวพื้นฐาน
  racingCrimson, // แดงสปอร์ตคลาสสิก (Original Deep Red)
  speedOrange, // ส้มเรซซิ่ง (KTM Style)
  racingBlue, // น้ำเงินสปอร์ต (Yamaha Racing Style)
  emeraldGreen, // เขียวสปอร์ต (Kawasaki Style)
  stealthCarbon, // ดำคาร์บอน ดุดัน มินิมอล (Stealth Sport)
}

/// โมเดลเก็บค่าชุดสีที่ได้สัดส่วน 60-30-10 ตามหลักการออกแบบ UI ระดับพรีเมียม
class AppColors {
  final String name;
  final String description;

  // 1. สีหลัก (Primary - สัดส่วน ~30% ของจุดเด่น เช่น AppBar, Header, ปุ่มหลัก)
  final Color primary;
  final Color primaryDark;
  final Color primaryLight;

  // 2. สีรอง (Secondary - โครงสร้างรอง เช่น Bottom Nav Bar, Card Header)
  final Color secondary;
  final Color secondaryDark;

  // 3. สีเน้น (Accent - สัดส่วน ~10% ดึงดูดสายตา เช่น เส้นอนิเมชั่น, ไอคอนที่ Active, Badge สำคัญ)
  final Color accent;
  final Color accentGlow;

  // 4. ส่วนประกอบเฉพาะเจาะจง (Component-Specific Tokens)
  final Color animatedBar; // เส้นขีดวิ่งอนิเมชั่นใต้ไอคอนใน Bottom Bar
  final Color bottomBarBg; // พื้นหลังแถบเมนูด้านล่าง
  final Color bottomBarActive; // ไอคอนที่ถูกเลือก
  final Color bottomBarInactive; // ไอคอนที่ยังไม่ได้เลือก
  final Color appBarBg; // พื้นหลัง AppBar
  final Color appBarText; // สีตัวอักษร AppBar

  // 5. ป้ายประเภทงาน (Tags & Badges)
  final Color docBadge; // สีเอกสาร (พ.ร.บ., ภาษี)
  final Color serviceBadge; // สีบริการ (ถ่ายน้ำมันเครื่อง, เช็คระยะ)

  // 6. พื้นหลังและพื้นผิว (60% Dominant Base)
  final Color scaffoldBg;
  final Color cardBg;
  final Color textPrimary;
  final Color textSecondary;
  final Color divider;

  const AppColors({
    required this.name,
    required this.description,
    required this.primary,
    required this.primaryDark,
    required this.primaryLight,
    required this.secondary,
    required this.secondaryDark,
    required this.accent,
    required this.accentGlow,
    required this.animatedBar,
    required this.bottomBarBg,
    required this.bottomBarActive,
    required this.bottomBarInactive,
    required this.appBarBg,
    required this.appBarText,
    required this.docBadge,
    required this.serviceBadge,
    required this.scaffoldBg,
    required this.cardBg,
    required this.textPrimary,
    required this.textSecondary,
    required this.divider,
  });

  // Convenience getters for semantic UI usage
  Color get background => scaffoldBg;
  Color get surface => cardBg;
  Color get activeIcon => bottomBarActive;
  Color get inactiveIcon => bottomBarInactive;

  // ==========================================
  // ชุดธีมสีที่จัดสัดส่วนสีอย่างลงตัวและกลมกลืน
  // ==========================================

  /// 0. defaultGreen (สีเขียวพื้นฐาน)
  static const defaultGreen = AppColors(
    name: 'defaultGreen',
    description: 'สีเขียวพื้นฐาน',
    primary: Color(0xFF1F3D33),
    primaryDark: Color(0xFF1F3D33),
    primaryLight: Color(0xFF1F3D33),
    secondary: Color(0xFF1E232A),
    secondaryDark: Color(0xFF15181D),
    accent: Colors.transparent,
    accentGlow: Colors.transparent,
    animatedBar: Color(0xFF283927), // สีทองเรืองรองวิ่งใต้ไอคอน
    bottomBarBg: Color(0xFF3A4D39), // ดำเนวีหรูหรา กลมกลืน ไม่โดดขัดตา
    bottomBarActive: Color(0xFFFFB300),
    bottomBarInactive: Color(0xFF739072),
    appBarBg: Color(0xFF1F3D33),
    appBarText: Colors.white,
    docBadge: Color(0xFF007A35),
    serviceBadge: Color(0xFF0057A8),
    scaffoldBg: Color(0xFFc9c0a9),
    cardBg: Colors.white,
    textPrimary: Color(0xFF1E232A),
    textSecondary: Color(0xFF6B7280),
    divider: Color(0xFFE5E7EB),
  );

  /// 1. Racing Crimson (สีแดงสปอร์ต - โทนคลาสสิกของแอป)
  static const racingCrimson = AppColors(
    name: 'Racing Crimson',
    description: 'สีแดงเข้มสปอร์ต ผสานแถบเนวีดาร์กและเส้นวิ่งสีทองพรีเมียม',
    primary: Color(0xFF830000),
    primaryDark: Color(0xFF5E0000),
    primaryLight: Color(0xFFFDE8E8),
    secondary: Color(0xFF1E232A),
    secondaryDark: Color(0xFF15181D),
    accent: Color(0xFFFFB300),
    accentGlow: Color(0xFFFFC107),
    animatedBar: Color(0xFFFFB300), // สีทองเรืองรองวิ่งใต้ไอคอน
    bottomBarBg: Color(0xFF1A1D24), // ดำเนวีหรูหรา กลมกลืน ไม่โดดขัดตา
    bottomBarActive: Color(0xFFFFB300),
    bottomBarInactive: Color(0xFF8A93A0),
    appBarBg: Color(0xFF830000),
    appBarText: Colors.white,
    docBadge: Color(0xFF007A35),
    serviceBadge: Color(0xFF0057A8),
    scaffoldBg: Color(0xFFF5F6F8),
    cardBg: Colors.white,
    textPrimary: Color(0xFF1E232A),
    textSecondary: Color(0xFF6B7280),
    divider: Color(0xFFE5E7EB),
  );

  /// 2. Speed Orange (ส้มเรซซิ่ง - สไตล์ KTM Sport)
  static const speedOrange = AppColors(
    name: 'Speed Orange',
    description: 'ส้มเรซซิ่งทรงพลัง ตัดกับสีแอสฟัลต์และเส้นส้มเลเซอร์',
    primary: Color(0xFFE64A19),
    primaryDark: Color(0xFFBF360C),
    primaryLight: Color(0xFFFFEBE6),
    secondary: Color(0xFF212121),
    secondaryDark: Color(0xFF141414),
    accent: Color(0xFFFF9100),
    accentGlow: Color(0xFFFFAB40),
    animatedBar: Color(0xFFFF9100), // ส้มไฟเรซซิ่ง
    bottomBarBg: Color(0xFF1F2022),
    bottomBarActive: Color(0xFFFF9100),
    bottomBarInactive: Color(0xFF9E9E9E),
    appBarBg: Color(0xFFE64A19),
    appBarText: Colors.white,
    docBadge: Color(0xFF2E7D32),
    serviceBadge: Color(0xFF0277BD),
    scaffoldBg: Color(0xFFF7F7F8),
    cardBg: Colors.white,
    textPrimary: Color(0xFF212121),
    textSecondary: Color(0xFF757575),
    divider: Color(0xFFE0E0E0),
  );

  /// 3. Racing Blue (น้ำเงินสปอร์ต - สไตล์ Yamaha Factory Racing)
  static const racingBlue = AppColors(
    name: 'Racing Blue',
    description: 'น้ำเงินเข้มเรซซิ่ง ผสานแอนิเมชั่นเส้นไฟฟ้านีออนไซแอน',
    primary: Color(0xFF003F9E),
    primaryDark: Color(0xFF002B6D),
    primaryLight: Color(0xFFE6F0FF),
    secondary: Color(0xFF141F36),
    secondaryDark: Color(0xFF0D1424),
    accent: Color(0xFF00D2FF),
    accentGlow: Color(0xFF40C4FF),
    animatedBar: Color(0xFF00D2FF), // ไซแอนนีออนเรืองแสง
    bottomBarBg: Color(0xFF121B2B),
    bottomBarActive: Color(0xFF00D2FF),
    bottomBarInactive: Color(0xFF78889B),
    appBarBg: Color(0xFF003F9E),
    appBarText: Colors.white,
    docBadge: Color(0xFF00796B),
    serviceBadge: Color(0xFF1565C0),
    scaffoldBg: Color(0xFFF3F6FA),
    cardBg: Colors.white,
    textPrimary: Color(0xFF141F36),
    textSecondary: Color(0xFF607289),
    divider: Color(0xFFE1E8F0),
  );

  /// 4. Emerald Green (เขียวสปอร์ต - สไตล์ Kawasaki Ninja)
  static const emeraldGreen = AppColors(
    name: 'Emerald Ninja',
    description: 'เขียวเรซซิ่งดุดัน ตัดกับชาร์โคลมืดและเส้นวิ่งไลม์กรีน',
    primary: Color(0xFF007A35),
    primaryDark: Color(0xFF005224),
    primaryLight: Color(0xFFE8F7ED),
    secondary: Color(0xFF1C2823),
    secondaryDark: Color(0xFF111A16),
    accent: Color(0xFF00E676),
    accentGlow: Color(0xFF69F0AE),
    animatedBar: Color(0xFF00E676), // เขียวนีออนวิ่งใต้ไอคอน
    bottomBarBg: Color(0xFF16211C),
    bottomBarActive: Color(0xFF00E676),
    bottomBarInactive: Color(0xFF7E9288),
    appBarBg: Color(0xFF007A35),
    appBarText: Colors.white,
    docBadge: Color(0xFF2E7D32),
    serviceBadge: Color(0xFF00838F),
    scaffoldBg: Color(0xFFF4F7F5),
    cardBg: Colors.white,
    textPrimary: Color(0xFF1C2823),
    textSecondary: Color(0xFF667870),
    divider: Color(0xFFE2EBE5),
  );

  /// 5. Stealth Carbon (ดำคาร์บอน ดุดัน - Monochromatic Minimalist)
  static const stealthCarbon = AppColors(
    name: 'Stealth Carbon',
    description: 'ดำการ์ไฟต์และคาร์บอน ตัดขอบด้วยสีแดงเลเซอร์สุดล้ำ',
    primary: Color(0xFF1C1D21),
    primaryDark: Color(0xFF121316),
    primaryLight: Color(0xFFECEEF2),
    secondary: Color(0xFF282A30),
    secondaryDark: Color(0xFF1B1C20),
    accent: Color(0xFFFF3D57),
    accentGlow: Color(0xFFFF5252),
    animatedBar: Color(0xFFFF3D57), // ขีดเลเซอร์แดงเรืองรอง
    bottomBarBg: Color(0xFF16171A),
    bottomBarActive: Color(0xFFFF3D57),
    bottomBarInactive: Color(0xFF888B94),
    appBarBg: Color(0xFF1C1D21),
    appBarText: Colors.white,
    docBadge: Color(0xFF2E7D32),
    serviceBadge: Color(0xFF3949AB),
    scaffoldBg: Color(0xFFF5F5F7),
    cardBg: Colors.white,
    textPrimary: Color(0xFF1C1D21),
    textSecondary: Color(0xFF70737C),
    divider: Color(0xFFE4E6EA),
  );

  static AppColors fromPreset(AppThemePreset preset) {
    switch (preset) {
      case AppThemePreset.defaultGreen:
        return defaultGreen;
      case AppThemePreset.racingCrimson:
        return racingCrimson;
      case AppThemePreset.speedOrange:
        return speedOrange;
      case AppThemePreset.racingBlue:
        return racingBlue;
      case AppThemePreset.emeraldGreen:
        return emeraldGreen;
      case AppThemePreset.stealthCarbon:
        return stealthCarbon;
    }
  }
}

/// Provider สำหรับจัดการการเปลี่ยนธีมและบันทึกค่าลงในเครื่อง
class ThemeProvider extends ChangeNotifier {
  static const String _prefKey = 'selected_app_theme_preset';

  AppThemePreset _currentPreset = AppThemePreset.defaultGreen;

  AppThemePreset get currentPreset => _currentPreset;
  AppColors get colors => AppColors.fromPreset(_currentPreset);
  AppColors get currentTheme => colors;

  ThemeProvider() {
    _loadThemeFromPrefs();
  }

  Future<void> _loadThemeFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedIndex = prefs.getInt(_prefKey);
      if (savedIndex != null &&
          savedIndex >= 0 &&
          savedIndex < AppThemePreset.values.length) {
        _currentPreset = AppThemePreset.values[savedIndex];
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading theme preference: $e');
    }
  }

  Future<void> setTheme(AppThemePreset preset) async {
    if (_currentPreset == preset) return;
    _currentPreset = preset;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefKey, preset.index);
    } catch (e) {
      debugPrint('Error saving theme preference: $e');
    }
  }

  /// แปลงเป็น ThemeData สำหรับครอบ MaterialApp
  ThemeData get themeData {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: colors.primary,
        primary: colors.primary,
        secondary: colors.secondary,
        tertiary: colors.accent,
        surface: colors.cardBg,
      ),
      scaffoldBackgroundColor: colors.scaffoldBg,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.appBarBg,
        foregroundColor: colors.appBarText,
        elevation: 0,
        centerTitle: false,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primary,
          side: BorderSide(
            color: colors.primary.withValues(alpha: 0.45),
            width: 1.2,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      cardTheme: CardThemeData(
        color: colors.cardBg,
        elevation: 1.5,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.white,
        elevation: 8,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
        ),
        contentTextStyle: const TextStyle(
          color: Color(0xFF1E293B),
          fontSize: 13.8,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
        actionTextColor: colors.primary,
      ),
      dividerColor: colors.divider,
    );
  }
}

// ==========================================
// Unified Brand Logo & Calm Destructive UI Helpers
// ==========================================

/// โทนสีโรสซอฟต์สำหรับปุ่มลบทุกหน้าในแอป — สบายตา ไม่แดงแสบตาหรือขัดกับธีมสีหลัก
const Color kDestructiveText = Color(0xFFBE123C);
const Color kDestructiveBg = Color(0xFFFFF1F2);
const Color kDestructiveBorder = Color(0xFFFECDD3);

/// แสดงโลโก้แบรนด์รถจักรยานยนต์ (รองรับ Honda, Yamaha, Suzuki, Kawasaki)
Widget buildMotoBrandLogo(
  String? brand, {
  double size = 32,
  Color? fallbackColor,
}) {
  final normalized = (brand ?? '').trim().toLowerCase();
  String? assetPath;
  if (normalized == 'honda') {
    assetPath = 'assets/moto_logo/honda.svg';
  } else if (normalized == 'yamaha') {
    assetPath = 'assets/moto_logo/yamaha.svg';
  } else if (normalized == 'suzuki') {
    assetPath = 'assets/moto_logo/suzuki.svg';
  } else if (normalized == 'kawasaki') {
    assetPath = 'assets/moto_logo/kawasaki.svg';
  }

  if (assetPath != null) {
    return SvgPicture.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }

  return Icon(
    Icons.two_wheeler_rounded,
    size: size * 0.85,
    color: fallbackColor ?? const Color(0xFF1F3D33),
  );
}

/// ปุ่มลบมาตรฐานดีไซน์นุ่มนวล (Soft Rose Outlined) ใช้เหมือนกันทุกหน้าในแอป
Widget buildAppDestructiveButton({
  required String label,
  required VoidCallback? onPressed,
  IconData icon = Icons.delete_outline_rounded,
}) {
  return SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        backgroundColor: kDestructiveBg,
        foregroundColor: kDestructiveText,
        side: const BorderSide(color: kDestructiveBorder, width: 1.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: Icon(icon, size: 19, color: kDestructiveText),
      label: Text(
        label,
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: kDestructiveText,
        ),
      ),
    ),
  );
}

/// สร้าง SnackBar รูปแบบการ์ดลอยสีขาวพร้อมไอคอนสถานะ (แทนแถบสีดำแบบเดิม)
SnackBar buildAppCardSnackBar(
  String message, {
  bool? isError,
  bool? isWarning,
  Duration duration = const Duration(milliseconds: 2800),
}) {
  final msg = message.trim();
  final bool resolvedError =
      isError ??
      (msg.contains('ผิดพลาด') ||
          msg.contains('ไม่สำเร็จ') ||
          msg.contains('ไม่สามารถ') ||
          msg.contains('ล้มเหลว'));
  final bool resolvedWarning =
      !resolvedError &&
      (isWarning ??
          (msg.contains('กรุณา') ||
              msg.contains('ไม่พบ') ||
              msg.contains('ต้อง') ||
              msg.contains('ยังไม่ได้') ||
              msg.contains('โหมด')));

  final Color iconBg;
  final Color iconColor;
  final Color borderColor;
  final IconData iconData;

  if (resolvedError) {
    iconBg = kDestructiveBg;
    iconColor = kDestructiveText;
    borderColor = kDestructiveBorder;
    iconData = Icons.error_outline_rounded;
  } else if (resolvedWarning) {
    iconBg = const Color(0xFFFFFBEB);
    iconColor = const Color(0xFFD97706);
    borderColor = const Color(0xFFFDE68A);
    iconData = Icons.info_outline_rounded;
  } else {
    iconBg = const Color(0xFFECFDF5);
    iconColor = const Color(0xFF059669);
    borderColor = const Color(0xFFA7F3D0);
    iconData = Icons.check_circle_rounded;
  }

  return SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Colors.transparent,
    elevation: 0,
    duration: duration,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 22),
    padding: EdgeInsets.zero,
    content: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F0F172A),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(iconData, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              msg,
              style: const TextStyle(
                color: Color(0xFF1E293B),
                fontSize: 13.6,
                fontWeight: FontWeight.w600,
                height: 1.38,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// แสดงการ์ดแจ้งผลการดำเนินการแบบลอยตัว (Floating Feedback Card)
void showAppToast(
  BuildContext context,
  String message, {
  bool? isError,
  bool? isWarning,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      buildAppCardSnackBar(message, isError: isError, isWarning: isWarning),
    );
}

/// กล่องยืนยันการลบมาตรฐานเดียวกันทั้งแอป (โทนสีโรสซอฟต์ ไม่ขัดสายตา)
Future<bool> showAppDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'ยืนยันการลบ',
  String cancelLabel = 'ยกเลิก',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
      contentPadding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: kDestructiveBg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: kDestructiveBorder),
            ),
            child: const Icon(
              Icons.delete_outline_rounded,
              color: kDestructiveText,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
        ],
      ),
      content: Text(
        message,
        style: const TextStyle(
          fontSize: 13.8,
          height: 1.5,
          color: Color(0xFF475569),
        ),
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  foregroundColor: const Color(0xFF475569),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  cancelLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: kDestructiveBg,
                  foregroundColor: kDestructiveText,
                  side: const BorderSide(color: kDestructiveBorder, width: 1.2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  confirmLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return result == true;
}
