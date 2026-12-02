import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';

/// ✅ ExpandableFab: คงดีไซน์ เบลอพื้นหลัง และแอนิเมชันต้นฉบับ 100% พร้อมแยก RepaintBoundary ให้ลื่นไหล
class ExpandableFab extends StatefulWidget {
  final List<Map<String, dynamic>> menuItems;
  final void Function(int index) onItemSelected;

  const ExpandableFab({
    super.key,
    required this.menuItems,
    required this.onItemSelected,
  });

  @override
  State<ExpandableFab> createState() => _ExpandableFabState();
}

class _ExpandableFabState extends State<ExpandableFab>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late List<Animation<Offset>> _animations;
  late Animation<double> _fabAnimation;
  bool _isMenuOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );

    _fabAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    _initItemAnimations();
  }

  void _initItemAnimations() {
    _animations = List.generate(widget.menuItems.length, (index) {
      final start = 0.1 * index;
      final end = (start + 0.6).clamp(0.0, 1.0);
      return Tween<Offset>(
        begin: const Offset(0, 1.2),
        end: Offset.zero,
      ).animate(
        CurvedAnimation(
          parent: _controller,
          curve: Interval(start, end, curve: Curves.easeOutBack),
        ),
      );
    });
  }

  @override
  void didUpdateWidget(covariant ExpandableFab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.menuItems.length != widget.menuItems.length) {
      _initItemAnimations();
    }
  }

  void _toggleMenu() {
    if (_isMenuOpen) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
    setState(() => _isMenuOpen = !_isMenuOpen);
  }

  Widget _buildMenuItem(
    IconData icon,
    String text,
    int index,
    AppColors colors, {
    Color? customColor,
  }) {
    final iconColor =
        customColor ?? (index == 0 ? colors.docBadge : colors.serviceBadge);

    return SlideTransition(
      position: _animations[index],
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: GestureDetector(
          onTap: () {
            _toggleMenu();
            widget.onItemSelected(index);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 10),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    return Stack(
      children: [
        if (_isMenuOpen)
          Positioned.fill(
            child: GestureDetector(
              onTap: _toggleMenu,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Container(color: Colors.black.withValues(alpha: 0.3)),
              ),
            ),
          ),

        if (_isMenuOpen)
          Positioned(
            right: 16,
            bottom: 100,
            child: RepaintBoundary(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: List.generate(widget.menuItems.length, (index) {
                  final item = widget.menuItems[index];
                  return _buildMenuItem(
                    item["icon"] as IconData,
                    item["text"] as String,
                    index,
                    colors,
                    customColor: item["color"] as Color?,
                  );
                }),
              ),
            ),
          ),

        Positioned(
          right: 16,
          bottom: 40,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _fabAnimation,
              builder: (_, child) {
                return Transform.rotate(
                  angle: _fabAnimation.value * (15.708 / 4),
                  child: child,
                );
              },
              child: FloatingActionButton(
                onPressed: _toggleMenu,
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.add, size: 28),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
