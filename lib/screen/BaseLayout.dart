import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:moto/screen/setting.dart';
import 'package:moto/screen/home.dart';
import 'package:moto/screen/notification.dart';
import 'package:moto/screen/history.dart';
import 'package:moto/screen/event.dart';
import 'package:moto/screen/editMoto.dart';
import 'package:moto/screen/motoProfile.dart';
import 'package:moto/screen/report.dart';
import 'package:provider/provider.dart';
import '../moto_provider.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';

class BaseLayout extends StatefulWidget {
  final Widget? body;
  final int activeIndex;

  const BaseLayout({super.key, this.body, required this.activeIndex});

  @override
  State<BaseLayout> createState() => _BaseLayoutState();
}

class _BaseLayoutState extends State<BaseLayout> with TickerProviderStateMixin {
  late int _currentIndex;
  final List<Widget?> _tabPages = List<Widget?>.filled(5, null);
  Widget? _embeddedSettingPage;
  bool _isSettingOpen = false;

  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  late final AnimationController _settingController;
  late final Animation<double> _settingAnimation;
  late final Animation<Offset> _settingSlideAnimation;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.activeIndex.clamp(0, 4);
    _ensureTabCreated(_currentIndex, initialOverride: widget.body);

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );

    _settingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 280),
      value: 0.0,
    );
    _settingAnimation = CurvedAnimation(
      parent: _settingController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _settingSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).animate(_settingAnimation);
  }

  @override
  void didUpdateWidget(covariant BaseLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex) {
      _currentIndex = widget.activeIndex.clamp(0, 4);
      _ensureTabCreated(_currentIndex);
      if (_isSettingOpen) {
        _isSettingOpen = false;
        _settingController.reverse();
      }
      _fadeController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _settingController.dispose();
    super.dispose();
  }

  void _toggleSetting([bool? forceOpen]) {
    final bool nextOpen = forceOpen ?? !_isSettingOpen;
    if (nextOpen == _isSettingOpen) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isSettingOpen = nextOpen;
      if (nextOpen) {
        _embeddedSettingPage ??= RepaintBoundary(
          child: SettingScreen(
            embedded: true,
            onSelectTab: _onSelectTabFromSetting,
          ),
        );
      }
    });

    if (nextOpen) {
      _settingController.forward();
    } else {
      _settingController.reverse();
    }
  }

  void _onSelectTabFromSetting(int index) {
    final target = index.clamp(0, 4);
    context.read<MotoProvider>().setIndex(_currentIndex);
    setState(() {
      _currentIndex = target;
      _ensureTabCreated(target);
      _isSettingOpen = false;
    });
    _settingController.reverse();
    _fadeController.forward(from: 0.0);
  }

  void _ensureTabCreated(int index, {Widget? initialOverride}) {
    if (_tabPages[index] != null) return;
    Widget page;
    if (initialOverride != null) {
      page = initialOverride;
    } else {
      switch (index) {
        case 0:
          page = const HomeScreen();
          break;
        case 1:
          page = const NotificationScreen();
          break;
        case 2:
          page = const HistoryScreen();
          break;
        case 3:
          page = const ReportScreen();
          break;
        case 4:
          page = const EventScreen();
          break;
        default:
          page = const HomeScreen();
      }
    }
    _tabPages[index] = RepaintBoundary(child: page);
  }

  void _onSelectTab(int index) {
    if (_isSettingOpen) {
      _onSelectTabFromSetting(index);
      return;
    }
    if (index == _currentIndex) return;
    context.read<MotoProvider>().setIndex(_currentIndex);
    setState(() {
      _currentIndex = index;
      _ensureTabCreated(index);
    });
    _fadeController.forward(from: 0.0);
  }

  String _getTitle(int index) {
    switch (index) {
      case 0:
        return 'TorqueCare';
      case 1:
        return 'การแจ้งเตือน';
      case 2:
        return 'ประวัติการใช้งาน';
      case 3:
        return 'รายงานและสถิติ';
      case 4:
        return 'กิจกรรม';
      default:
        return 'TorqueCare';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final isDarkAppBar =
        ThemeData.estimateBrightnessForColor(colors.appBarBg) ==
        Brightness.dark;
    final activeTitle = _isSettingOpen ? 'Setting' : _getTitle(_currentIndex);

    return PopScope(
      canPop: !_isSettingOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSettingOpen) {
          _toggleSetting(false);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDarkAppBar
              ? Brightness.light
              : Brightness.dark,
          statusBarBrightness: isDarkAppBar
              ? Brightness.dark
              : Brightness.light,
        ),
        child: Scaffold(
          body: Column(
            children: [
              // AppBar ที่ยืด-หดแถบข้อมูลรถอย่างนุ่มนวลเมื่อสลับระหว่างหน้าทั่วไป <-> หน้า Setting
              Material(
                color: colors.appBarBg,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 4),
                      buildSharedAppBarTopRow(
                        context: context,
                        title: activeTitle,
                        colors: colors,
                        onMenuPressed: _toggleSetting,
                      ),
                      AnimatedBuilder(
                        animation: _settingAnimation,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 12),
                          child: buildMotoSelectorBarWidget(
                            context: context,
                            colors: colors,
                          ),
                        ),
                        builder: (context, motoBarChild) {
                          final double t = _settingAnimation.value;
                          final double expandFactor = (1.0 - t).clamp(0.0, 1.0);
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (expandFactor > 0.0)
                                ClipRect(
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    heightFactor: expandFactor,
                                    child: Opacity(
                                      opacity: (1.0 - t * 1.35).clamp(0.0, 1.0),
                                      child: motoBarChild,
                                    ),
                                  ),
                                ),
                              if (t > 0.0) SizedBox(height: 8.0 * t),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // พื้นที่เนื้อหา สลับสมูทระหว่างหน้าทั่วไปและหน้า Setting โดยรักษา State เดิมครบ
              Expanded(
                child: AnimatedBuilder(
                  animation: _settingAnimation,
                  builder: (context, _) {
                    final bool showSettingLayer =
                        _isSettingOpen || _settingAnimation.value > 0.0;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        IgnorePointer(
                          ignoring: _isSettingOpen,
                          child: FadeTransition(
                            opacity: _fadeAnimation,
                            child: IndexedStack(
                              index: _currentIndex,
                              children: List.generate(
                                5,
                                (i) => _tabPages[i] ?? const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                        if (showSettingLayer && _embeddedSettingPage != null)
                          IgnorePointer(
                            ignoring: !_isSettingOpen,
                            child: FadeTransition(
                              opacity: _settingAnimation,
                              child: SlideTransition(
                                position: _settingSlideAnimation,
                                child: _embeddedSettingPage!,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
          bottomNavigationBar: AnimatedBuilder(
            animation: _settingAnimation,
            child: RepaintBoundary(
              child: bottomNavigationBar(
                context,
                _currentIndex,
                onTabSelected: _onSelectTab,
              ),
            ),
            builder: (context, navChild) {
              final double factor = (1.0 - _settingAnimation.value).clamp(
                0.0,
                1.0,
              );
              if (factor <= 0.0) return const SizedBox.shrink();
              return ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: factor,
                  child: Opacity(opacity: factor, child: navChild),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// แถวหัวข้อบนสุดของ AppBar (ปุ่มเมนู + โลโก้ + ชื่อหน้า) ใช้ร่วมกันเพื่อให้ตำแหน่งตรงกันเป๊ะทุกหน้า
Widget buildSharedAppBarTopRow({
  required BuildContext context,
  required String title,
  required AppColors colors,
  required VoidCallback onMenuPressed,
}) {
  final media = MediaQuery.of(context);
  final screenHeight = media.size.height;
  final screenWidth = media.size.width;

  final double headerRowHeight = (screenHeight * 0.072).clamp(52.0, 64.0);
  final double menuIconSize = (screenWidth * 0.078).clamp(26.0, 32.0);
  final double logoHeight = (screenHeight * 0.066).clamp(40.0, 54.0);
  final double titleFontSize = (screenWidth * 0.058).clamp(18.0, 24.0);

  return SizedBox(
    height: headerRowHeight,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: screenWidth * 0.02),
        IconButton(
          icon: Icon(Icons.menu, size: menuIconSize, color: colors.appBarText),
          onPressed: onMenuPressed,
        ),
        SvgPicture.asset('assets/SVG_light_logo.svg', height: logoHeight),
        SizedBox(width: screenWidth * 0.025),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              layoutBuilder: (currentChild, previousChildren) {
                return Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                );
              },
              child: FittedBox(
                key: ValueKey<String>(title),
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.appBarText,
                    fontSize: titleFontSize,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: screenWidth * 0.03),
      ],
    ),
  );
}

/// แถบแสดงและเลือกรถจักรยานยนต์ใน AppBar (แยกเป็น Widget เพื่อใช้กับอนิเมชั่นยืด-หดอย่างลื่นไหล)
Widget buildMotoSelectorBarWidget({
  required BuildContext context,
  required AppColors colors,
}) {
  final media = MediaQuery.of(context);
  final screenHeight = media.size.height;
  final screenWidth = media.size.width;
  final moto = context.watch<MotoProvider>().selectedMoto;

  final String brandText = (moto?['brand'] ?? '-').toString();
  final String modelText = (moto?['model'] ?? '-').toString();
  final String plateText = (moto?['plate'] ?? '-').toString();
  final double minMotoBarHeight = (screenHeight * 0.05).clamp(40.0, 50.0);

  final double brandFontSize = (screenWidth * 0.046).clamp(14.0, 19.0);
  final double modelFontSize = (screenWidth * 0.042).clamp(13.0, 17.5);
  final double plateFontSize = (screenWidth * 0.038).clamp(12.0, 16.0);

  return Center(
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openMotoSelectorSheet(context, colors),
        child: Container(
          width: screenWidth * 0.95,
          constraints: BoxConstraints(minHeight: minMotoBarHeight),
          padding: EdgeInsets.symmetric(
            horizontal: screenWidth * 0.03,
            vertical: 6,
          ),
          child: Row(
            children: [
              buildMotoBrandLogo(
                moto?['brand']?.toString(),
                size: (screenWidth * 0.095).clamp(28.0, 40.0),
                fallbackColor: colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: brandText,
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: brandFontSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      TextSpan(
                        text: ' $modelText',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: modelFontSize,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      TextSpan(
                        text: ' | $plateText',
                        style: TextStyle(
                          color: Colors.black87,
                          fontSize: plateFontSize,
                        ),
                      ),
                    ],
                  ),
                  softWrap: true,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

PreferredSizeWidget buildCustomAppBar({
  required BuildContext context,
  required String title,
}) {
  final media = MediaQuery.of(context);
  final screenHeight = media.size.height;
  final screenWidth = media.size.width;
  final textScale = media.textScaler.scale(1.0);
  final moto = context.watch<MotoProvider>().selectedMoto;
  final colors = context.watch<ThemeProvider>().colors;

  final String brandText = (moto?['brand'] ?? '-').toString();
  final String modelText = (moto?['model'] ?? '-').toString();
  final String plateText = (moto?['plate'] ?? '-').toString();
  final String combinedMotoText = '$brandText $modelText | $plateText';
  final bool needsExtraLine =
      combinedMotoText.length > 30 || screenWidth < 350 || textScale > 1.15;

  final double headerRowHeight = (screenHeight * 0.072).clamp(52.0, 64.0);
  final double minMotoBarHeight = (screenHeight * 0.05).clamp(40.0, 50.0);
  final double extraHeight =
      (needsExtraLine ? 18.0 : 0.0) +
      (textScale > 1.0 ? (textScale - 1.0) * 24.0 : 0.0);
  final double totalAppBarHeight =
      4.0 + headerRowHeight + 6.0 + minMotoBarHeight + 12.0 + extraHeight;

  return PreferredSize(
    preferredSize: Size.fromHeight(totalAppBarHeight),
    child: AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: colors.appBarBg,
      scrolledUnderElevation: 0,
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
                Navigator.push(
                  context,
                  PageRouteBuilder(
                    pageBuilder: (_, animation, __) => const SettingScreen(),
                    transitionsBuilder: (_, animation, __, child) =>
                        FadeTransition(opacity: animation, child: child),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            buildMotoSelectorBarWidget(context: context, colors: colors),
          ],
        ),
      ),
    ),
  );
}

Future<void> _openMotoSelectorSheet(
  BuildContext context,
  AppColors colors,
) async {
  final provider = context.read<MotoProvider>();
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  if (provider.motoList.isEmpty) {
    await provider.loadMotosFromFirestore(uid: user.uid);
  } else {
    provider.loadMotosFromFirestore(uid: user.uid);
  }

  if (provider.motoList.isEmpty || !context.mounted) return;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        builder: (sheetCtx, scrollCtrl) {
          final motos = sheetCtx.watch<MotoProvider>().motoList;
          final selectedId = sheetCtx.watch<MotoProvider>().selectedMoto?['id'];

          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'เลือกรถ',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '(${motos.length} คัน)',
                        style: TextStyle(color: Colors.grey[500], fontSize: 13),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  const MotoProfilePage(allowBack: true),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: colors.primary,
                        ),
                        icon: const Icon(Icons.garage_outlined, size: 17),
                        label: const Text(
                          'จัดการรถทั้งหมด',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollCtrl,
                    itemCount: motos.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 72),
                    itemBuilder: (_, i) {
                      final m = motos[i];
                      final brand = m['brand'] ?? '-';
                      final model = m['model'] ?? '-';
                      final plate = formatPlateWithProvince(
                        m['plate'],
                        m['plateProvince'],
                      );
                      final distance = m['distance']?.toString() ?? '-';
                      final isSelected = selectedId == m['id'];

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 4,
                        ),
                        leading: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colors.primary.withValues(alpha: 0.08)
                                : Colors.grey[100],
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.all(8),
                          child: buildMotoBrandLogo(
                            brand.toString(),
                            size: 32,
                            fallbackColor: colors.primary,
                          ),
                        ),
                        title: Text(
                          '$brand $model',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isSelected ? colors.primary : Colors.black87,
                          ),
                        ),
                        subtitle: Text(
                          'ทะเบียน: $plate  |  ไมล์: $distance กม.',
                          style: TextStyle(
                            color: Colors.grey[600],
                            fontSize: 13,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isSelected)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Icon(
                                  Icons.check_circle,
                                  color: colors.primary,
                                  size: 21,
                                ),
                              ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'แก้ไขข้อมูลรถคันนี้',
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 19,
                                color: colors.primary,
                              ),
                              onPressed: () async {
                                Navigator.pop(ctx);
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => EditMotoPage(
                                      motoId: m['id'].toString(),
                                      existingData: m,
                                    ),
                                  ),
                                );
                                if (context.mounted) {
                                  await provider.loadMotosFromFirestore(
                                    uid: user.uid,
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                        onTap: () {
                          sheetCtx.read<MotoProvider>().setMoto(m);
                          Navigator.pop(ctx);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

BottomAppBar bottomNavigationBar(
  BuildContext context,
  int activeIndex, {
  ValueChanged<int>? onTabSelected,
}) {
  final screenHeight = MediaQuery.of(context).size.height;
  final colors = context.watch<ThemeProvider>().colors;
  final double safeBarHeight = math.max(screenHeight * 0.09, 68.0);

  return BottomAppBar(
    color: colors.bottomBarBg,
    elevation: 8,
    height: safeBarHeight,
    child: Stack(
      children: [
        AnimatedBar(activeIndex: activeIndex),
        Align(
          alignment: Alignment.bottomCenter,
          child: MyAnimatedIconButton(
            activeIndex: activeIndex,
            onTabSelected: onTabSelected,
          ),
        ),
      ],
    ),
  );
}

class AnimatedBar extends StatefulWidget {
  final int activeIndex;
  const AnimatedBar({super.key, required this.activeIndex});

  @override
  State<AnimatedBar> createState() => _AnimatedBarState();
}

class _AnimatedBarState extends State<AnimatedBar>
    with SingleTickerProviderStateMixin {
  static const Cubic _snappySpringCurve = Cubic(0.22, 1.28, 0.36, 1.0);

  late final AnimationController _controller;
  late final Animation<double> _widthAnim;
  late Animation<double> _alignX;
  late double _currentX;

  double getAlignX(int index, int itemCount) {
    final double x = (index / (itemCount - 0.7)) * 2 - 1;
    return x + 0.08;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );

    _widthAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.5,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.5,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 55,
      ),
    ]).animate(_controller);

    final lastIdx = context.read<MotoProvider>().lastIndex;
    final beginX = getAlignX(lastIdx, 5);
    _currentX = getAlignX(widget.activeIndex, 5);

    _alignX = Tween<double>(
      begin: beginX,
      end: _currentX,
    ).animate(CurvedAnimation(parent: _controller, curve: _snappySpringCurve));

    if (lastIdx != widget.activeIndex) {
      _controller.forward();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<MotoProvider>().setIndex(widget.activeIndex);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex) {
      final newX = getAlignX(widget.activeIndex, 5);

      _alignX = Tween<double>(begin: _currentX, end: newX).animate(
        CurvedAnimation(parent: _controller, curve: _snappySpringCurve),
      );

      _controller
        ..reset()
        ..forward();
      _currentX = newX;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final colors = context.watch<ThemeProvider>().colors;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Align(
            alignment: Alignment(_alignX.value, 1.0),
            child: Container(
              width: screenWidth * 0.12 * _widthAnim.value,
              height: screenHeight * 0.008,
              margin: EdgeInsets.only(bottom: screenHeight * 0.005),
              decoration: BoxDecoration(
                color: colors.animatedBar,
                borderRadius: BorderRadius.circular(screenWidth * 0.03),
                boxShadow: [
                  BoxShadow(
                    color: colors.accentGlow.withValues(alpha: 0.45),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class MyAnimatedIconButton extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int>? onTabSelected;

  const MyAnimatedIconButton({
    super.key,
    required this.activeIndex,
    this.onTabSelected,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final colors = context.watch<ThemeProvider>().colors;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _buildAnimatedIcon(
          context,
          0,
          Icons.house_rounded,
          Icons.home_rounded,
          0 == activeIndex ? colors.bottomBarActive : colors.bottomBarInactive,
          screenWidth,
        ),
        _buildAnimatedIcon(
          context,
          1,
          Icons.notifications_active_rounded,
          Icons.notifications_rounded,
          1 == activeIndex ? colors.bottomBarActive : colors.bottomBarInactive,
          screenWidth,
        ),
        _buildAnimatedIcon(
          context,
          2,
          Icons.menu_book_rounded,
          Icons.book_rounded,
          2 == activeIndex ? colors.bottomBarActive : colors.bottomBarInactive,
          screenWidth,
        ),
        _buildAnimatedIcon(
          context,
          3,
          Icons.stacked_line_chart_rounded,
          Icons.show_chart_rounded,
          3 == activeIndex ? colors.bottomBarActive : colors.bottomBarInactive,
          screenWidth,
        ),
        _buildAnimatedIcon(
          context,
          4,
          Icons.bookmarks_rounded,
          Icons.bookmark_rounded,
          4 == activeIndex ? colors.bottomBarActive : colors.bottomBarInactive,
          screenWidth,
        ),
      ],
    );
  }

  Widget _buildAnimatedIcon(
    BuildContext context,
    int index,
    IconData iconActive,
    IconData iconInactive,
    Color color,
    double screenWidth,
  ) {
    final bool isActive = index == activeIndex;
    final double sizeActive = (screenWidth * 0.06).clamp(20.0, 27.0);
    final double sizeInactive = (screenWidth * 0.055).clamp(18.5, 25.0);

    return IconButton(
      onPressed: () {
        if (index == activeIndex) return;
        if (onTabSelected != null) {
          onTabSelected!(index);
          return;
        }
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, animation, __) => BaseLayout(activeIndex: index),
            transitionsBuilder: (_, animation, __, child) =>
                FadeTransition(opacity: animation, child: child),
          ),
        );
      },
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: Icon(
          isActive ? iconActive : iconInactive,
          size: isActive ? sizeActive : sizeInactive,
          key: ValueKey<bool>(isActive),
          color: color,
        ),
      ),
    );
  }
}
