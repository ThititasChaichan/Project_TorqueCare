import 'package:material_ui/material_ui.dart';
import 'package:moto/screen/login.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _sheetCtrl;

  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _sheetProgress;

  bool _introFinished = false;

  @override
  void initState() {
    super.initState();
    _introCtrl = AnimationController(
      duration: const Duration(milliseconds: 1400),
      vsync: this,
    );
    _sheetCtrl = AnimationController(
      duration: const Duration(milliseconds: 750),
      vsync: this,
    );

    _logoFade = CurvedAnimation(parent: _introCtrl, curve: Curves.easeOut);
    _logoScale = Tween<double>(
      begin: 0.88,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _introCtrl, curve: Curves.easeOutBack));
    _sheetProgress = CurvedAnimation(
      parent: _sheetCtrl,
      curve: Curves.easeOutCubic,
    );

    _introCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _introFinished = true);
        _sheetCtrl.forward();
      }
    });

    _introCtrl.forward();
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    _sheetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bool isKeyboardOpen = media.viewInsets.bottom > 50;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: const Color(0xFF0F5132),
        resizeToAvoidBottomInset: true,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xFF0B3D24),
                Color(0xFF157347),
                Color(0xFF1E9E48),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              // วงกลมแสงตกแต่งพื้นหลังให้มีมิติ ไม่ดูแบนโล่ง
              Positioned(
                top: -60,
                right: -50,
                child: Container(
                  width: 210,
                  height: 210,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
              ),
              Positioned(
                top: 110,
                left: -70,
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.045),
                  ),
                ),
              ),

              // โครงสร้างหลัก: โซนบนเป็นโลโก้แบรนด์ + โซนล่างเป็นการ์ดสีขาวยึดติดขอบล่างสุดของจอ 100%
              SafeArea(
                bottom: false,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final double fullH = constraints.maxHeight;

                    return AnimatedBuilder(
                      animation: Listenable.merge([_introCtrl, _sheetCtrl]),
                      builder: (context, _) {
                        // ก่อนจบ Splash โลโก้อยู่กลางจอเต็ม 100% -> จากนั้นย่อขึ้นเป็นโซนบน ~34% เพื่อให้การ์ดขาวด้านล่างกินพื้นที่ลงถึงขอบล่างสุดพอดี
                        final double targetHeroHeight = isKeyboardOpen
                            ? 78.0
                            : (fullH * 0.34).clamp(200.0, 290.0);
                        final double currentHeroHeight = _introFinished
                            ? fullH -
                                  ((fullH - targetHeroHeight) *
                                      _sheetProgress.value)
                            : fullH;

                        return CustomScrollView(
                          physics: const ClampingScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            // 1. โซนแบรนด์ด้านบน (Hero Header)
                            SliverToBoxAdapter(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                height: isKeyboardOpen
                                    ? 78.0
                                    : currentHeroHeight,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                ),
                                alignment: Alignment.center,
                                child: FadeTransition(
                                  opacity: _logoFade,
                                  child: ScaleTransition(
                                    scale: _logoScale,
                                    child: isKeyboardOpen
                                        ? _buildCompactKeyboardHeader()
                                        : _buildFullBrandHero(),
                                  ),
                                ),
                              ),
                            ),

                            // 2. โซนการ์ดล็อกอินสีขาว ยึดติดขอบล่างสุดของหน้าจอ (ไม่มีช่องว่างสีเขียวเวิ้งว้างด้านล่างอีก)
                            if (_introFinished)
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: Transform.translate(
                                  offset: Offset(
                                    0,
                                    (1 - _sheetProgress.value) * 80,
                                  ),
                                  child: Opacity(
                                    opacity: _sheetProgress.value,
                                    child: Container(
                                      width: double.infinity,
                                      decoration: const BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.vertical(
                                          top: Radius.circular(32),
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Color(0x26000000),
                                            blurRadius: 24,
                                            offset: Offset(0, -6),
                                          ),
                                        ],
                                      ),
                                      padding: EdgeInsets.fromLTRB(
                                        26,
                                        28,
                                        26,
                                        (isKeyboardOpen
                                                ? 20.0
                                                : media.padding.bottom + 22.0),
                                      ),
                                      child: const LoginField(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// แสดงโลโก้แบบเต็มเมื่อยังไม่ได้เปิดคีย์บอร์ด
  Widget _buildFullBrandHero() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Image.asset(
            'assets/SVG_light_logo.png',
            width: 118,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'TorqueCare',
          style: TextStyle(
            color: Colors.white,
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'ดูแลรถคู่ใจ • ปลอดภัยทุกเส้นทาง',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.88),
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  /// แถบโลโก้แนวนอนกะทัดรัดเมื่อแป้นพิมพ์เด้งขึ้น (ไม่ชนการ์ดและไม่กินพื้นที่แนวตั้ง)
  Widget _buildCompactKeyboardHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Image.asset(
            'assets/SVG_light_logo.png',
            width: 44,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(width: 12),
        const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TorqueCare',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'Care Your Bike • Save Your Life',
              style: TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ],
        ),
      ],
    );
  }
}
