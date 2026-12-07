import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_line_sdk/flutter_line_sdk.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moto/main.dart';
import 'package:provider/provider.dart';

import '../auth_provider.dart';
import '../input_hint_helper.dart';
import '../moto_provider.dart';
import '../notification_service.dart';
import '../reminder_helper.dart';
import '../test_noti_button.dart';
import '../theme/app_theme.dart';
import 'uiverse_loader.dart';

class ManageAccountsScreen extends StatefulWidget {
  const ManageAccountsScreen({super.key});

  @override
  State<ManageAccountsScreen> createState() => _ManageAccountsScreenState();
}

class _ManageAccountsScreenState extends State<ManageAccountsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _picker = ImagePicker();

  File? _imageFile;
  String? _photoUrl;
  String _email = '';
  String _initialUsername = '';
  bool _isGoogleAccount = false;
  bool _isLinePrimaryAccount = false;
  bool _isLineLoginLinked = false;
  bool _linkingProvider = false;
  String? _lineUserId;
  bool _hasPasswordProvider = false;
  bool _isLineLinked = false;
  int _motoCount = 0;

  bool _initialLoading = true;
  bool _savingProfile = false;
  bool _sendingResetEmail = false;
  bool _deletingAccount = false;

  @override
  void initState() {
    super.initState();
    _usernameController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadUserData();
  }

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges {
    return _imageFile != null ||
        _usernameController.text.trim() != _initialUsername;
  }

  Future<void> _loadUserData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _initialLoading = false);
      return;
    }

    try {
      final providers = user.providerData.map((p) => p.providerId).toSet();
      final userDocFuture = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final motosSnapFuture = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('motos')
          .get();

      final userDoc = await userDocFuture;
      final motosSnap = await motosSnapFuture;
      final data = userDoc.data();

      String firstNonEmpty(Iterable<String?> candidates) {
        for (final item in candidates) {
          final v = (item ?? '').trim();
          if (v.isNotEmpty) return v;
        }
        return '';
      }

      if (!mounted) return;
      final loadedEmail = AuthProvider.pickBestDisplayEmail([
        data?['email']?.toString(),
        ...user.providerData.map((p) => p.email),
        user.email,
      ]);
      final emailPrefix =
          (loadedEmail.contains('@') &&
              !AuthProvider.isSyntheticLineEmail(loadedEmail))
          ? loadedEmail.split('@').first.trim()
          : '';
      final loadedName = firstNonEmpty([
        data?['username']?.toString(),
        user.displayName,
        ...user.providerData.map((p) => p.displayName),
        emailPrefix,
      ]);
      final loadedPhoto = firstNonEmpty([
        data?['photoUrl']?.toString(),
        user.photoURL,
        ...user.providerData.map((p) => p.photoURL),
      ]);
      final hasLineAuth = AuthProvider.hasLinkedLineAuthProvider(user);
      final hasRealPass = AuthProvider.hasRealPasswordProvider(user);
      final isLinePrimary =
          hasLineAuth ||
          data?['authProvider'] == 'line' ||
          AuthProvider.isSyntheticLineEmail(loadedEmail);

      _usernameController.text = loadedName;
      setState(() {
        _initialUsername = loadedName;
        _email = loadedEmail;
        _photoUrl = loadedPhoto.isNotEmpty ? loadedPhoto : null;
        _isLineLinked = data?['isLineLinked'] == true || hasLineAuth;
        _lineUserId = data?['lineUserId']?.toString();
        _isGoogleAccount = providers.contains('google.com');
        _isLineLoginLinked = hasLineAuth;
        _isLinePrimaryAccount =
            isLinePrimary && !providers.contains('google.com');
        _hasPasswordProvider = hasRealPass;
        _motoCount = motosSnap.docs.length;
        _initialLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading account profile: $e');
      if (mounted) setState(() => _initialLoading = false);
    }
  }

  Future<void> _pickImageOption() async {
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
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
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
              'เปลี่ยนรูปโปรไฟล์',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('เลือกจากคลังรูปภาพ'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('ถ่ายภาพใหม่'),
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
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 85,
      );
      if (picked != null && mounted) {
        setState(() => _imageFile = File(picked.path));
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'ไม่สามารถเลือกรูปภาพได้: $e', isError: true);
      }
    }
  }

  Future<void> _saveProfile() async {
    if (_savingProfile || !_formKey.currentState!.validate()) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _savingProfile = true);

    String? imageUrl;
    try {
      if (_imageFile != null) {
        final ref = FirebaseStorage.instance.ref().child(
          'profile_images/${user.uid}.jpg',
        );
        await ref.putFile(_imageFile!);
        imageUrl = await ref.getDownloadURL();
      }

      final newName = _usernameController.text.trim();
      final updates = <String, dynamic>{
        'username': newName,
        'updatedAt': FieldValue.serverTimestamp(),
        if (imageUrl != null) 'photoUrl': imageUrl,
      };

      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set(updates, SetOptions(merge: true));

      try {
        await user.updateDisplayName(newName);
        if (imageUrl != null) {
          await user.updatePhotoURL(imageUrl);
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _savingProfile = false;
        _initialUsername = newName;
        if (imageUrl != null) {
          _photoUrl = imageUrl;
          _imageFile = null;
        }
      });

      showAppToast(context, 'บันทึกข้อมูลโปรไฟล์เรียบร้อยแล้ว');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingProfile = false);
      showAppToast(context, 'บันทึกข้อมูลไม่สำเร็จ: $e', isError: true);
    }
  }

  Future<void> _handleSendPasswordReset() async {
    if (_sendingResetEmail || _email.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('เปลี่ยนรหัสผ่านทางอีเมล'),
        content: Text(
          'ระบบจะส่งลิงก์สำหรับตั้งรหัสผ่านใหม่ไปยังอีเมล\n$_email\n\nต้องการดำเนินการต่อหรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ส่งลิงก์'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _sendingResetEmail = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _email);
      if (!mounted) return;
      showAppToast(
        context,
        'ส่งลิงก์ตั้งรหัสผ่านใหม่ไปที่ $_email เรียบร้อยแล้ว',
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, 'ส่งอีเมลไม่สำเร็จ: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sendingResetEmail = false);
    }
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

  Future<void> _confirmDeleteAccount() async {
    if (_deletingAccount) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final passCtrl = TextEditingController();
    bool obscure = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _AccountDeleteDialogBody(
        hasPasswordProvider: _hasPasswordProvider && _email.isNotEmpty,
        email: _email,
        passCtrl: passCtrl,
        initialObscure: obscure,
      ),
    );

    final typedPassword = passCtrl.text;
    // รอเฟรมถัดไปหลังปิด Dialog ก่อนทำลาย Controller ป้องกัน Error ระหว่างอนิเมชันปิด
    WidgetsBinding.instance.addPostFrameCallback((_) => passCtrl.dispose());

    if (confirmed != true || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      // 1. ยืนยันตัวตนซ้ำก่อนลบข้อมูลจริง เพื่อป้องกันกรณีโทเค็นหมดอายุแล้วลบค้างครึ่งทาง
      if (_hasPasswordProvider && _email.isNotEmpty) {
        final cred = EmailAuthProvider.credential(
          email: _email,
          password: typedPassword,
        );
        await user.reauthenticateWithCredential(cred);
      } else if (_isLinePrimaryAccount &&
          _email.isNotEmpty &&
          _lineUserId != null &&
          _lineUserId!.isNotEmpty) {
        try {
          final linePass = _email.toLowerCase().endsWith('@motoapp.com')
              ? 'Moto_${_lineUserId}_2026!'
              : AuthProvider.deriveLineFirebasePassword(_lineUserId!);
          final cred = EmailAuthProvider.credential(
            email: _email,
            password: linePass,
          );
          await user.reauthenticateWithCredential(cred);
        } catch (_) {}
      } else if (_isGoogleAccount) {
        final lastSignIn = user.metadata.lastSignInTime;
        final needsReauth =
            lastSignIn == null ||
            DateTime.now().difference(lastSignIn).inMinutes >= 4;
        if (needsReauth) {
          final gAccount = await GoogleSignIn().signIn();
          if (gAccount == null) {
            if (mounted) setState(() => _deletingAccount = false);
            return;
          }
          final gAuth = await gAccount.authentication;
          final cred = GoogleAuthProvider.credential(
            accessToken: gAuth.accessToken,
            idToken: gAuth.idToken,
          );
          await user.reauthenticateWithCredential(cred);
        }
      }

      // 2. ล้างรูปโปรไฟล์ใน Storage, ยกเลิกเซสชัน LINE, ล้างแจ้งเตือนเครื่อง และลบข้อมูล Firestore ทั้งบัญชี
      try {
        await FirebaseStorage.instance
            .ref()
            .child('profile_images/${user.uid}.jpg')
            .delete();
      } catch (_) {}

      if (_isLineLinked) {
        try {
          await LineSDK.instance.logout();
        } catch (_) {}
      }

      final notiService = NotificationService();
      await ReminderHelper.deleteEntireUserData(
        uid: user.uid,
        onClearDocNotification: notiService.clearScheduledKeys,
        onClearEventNotification: notiService.cancelEventReminder,
      );
      await notiService.cancelAllNotifications();
      await notiService.clearAllScheduledFlags();

      if (mounted) {
        context.read<MotoProvider>().resetSession();
      }

      // 3. ลบบัญชีออกจาก Firebase Auth
      await user.delete();
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}

      if (!mounted) return;
      showAppToast(context, 'ลบบัญชีผู้ใช้งานและข้อมูลทั้งหมดเรียบร้อยแล้ว');
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const AuthGate()),
        (route) => false,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _deletingAccount = false);
      String msg = 'ลบบัญชีไม่สำเร็จ: ${e.message ?? e.code}';
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'รหัสผ่านไม่ถูกต้อง กรุณาลองใหม่อีกครั้ง';
      } else if (e.code == 'requires-recent-login') {
        msg = 'กรุณาออกจากระบบแล้วเข้าสู่ระบบใหม่อีกครั้งก่อนลบบัญชี';
      }
      showAppToast(context, msg, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deletingAccount = false);
      showAppToast(context, 'เกิดข้อผิดพลาดในการลบบัญชี: $e', isError: true);
    }
  }

  Widget _buildAvatarWidget({double radius = 46}) {
    final double diameter = radius * 2;
    Widget imageChild;
    if (_imageFile != null) {
      imageChild = Image.file(
        _imageFile!,
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
      );
    } else if (_photoUrl != null && _photoUrl!.isNotEmpty) {
      imageChild = Image.network(
        _photoUrl!,
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Image.asset(
          'assets/default_avatar.png',
          width: diameter,
          height: diameter,
          fit: BoxFit.cover,
        ),
      );
    } else {
      imageChild = Image.asset(
        'assets/default_avatar.png',
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
      );
    }

    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.grey[200],
      ),
      clipBehavior: Clip.antiAlias,
      child: imageChild,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;
    final displayTitle = _usernameController.text.trim().isNotEmpty
        ? _usernameController.text.trim()
        : 'ผู้ใช้งาน Moto';

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text(
          'โปรไฟล์และบัญชีผู้ใช้',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: _initialLoading
          ? Center(child: UiverseLoader())
          : RefreshIndicator(
              color: colors.primary,
              backgroundColor: colors.surface,
              onRefresh: _loadUserData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. การ์ดส่วนหัวโปรไฟล์ (Hero Profile Card)
                      _buildHeroProfileCard(colors, displayTitle),
                      const SizedBox(height: 16),

                      // 2. การ์ดแก้ไขข้อมูลส่วนตัว
                      _buildPersonalInfoCard(colors),
                      const SizedBox(height: 16),

                      // 3. การ์ดเชื่อมช่องทางเข้าสู่ระบบเป็นบัญชีเดียวกัน (Google ↔ LINE)
                      _buildLinkedLoginProvidersCard(colors),
                      const SizedBox(height: 16),

                      // 4. การ์ดเชื่อมต่อระบบแจ้งเตือน LINE
                      _buildLineIntegrationCard(colors),
                      const SizedBox(height: 16),

                      // 5. การ์ดความปลอดภัยและการออกจากระบบ
                      _buildSecurityAndSessionCard(colors),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildHeroProfileCard(AppColors colors, String displayTitle) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // แถบพื้นหลังไล่เฉดด้านบน + รูปโปรไฟล์ซ้อนกึ่งกลาง
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                height: 76,
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colors.primary,
                      colors.primary.withValues(alpha: 0.78),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
              Positioned(
                bottom: -44,
                child: GestureDetector(
                  onTap: _pickImageOption,
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x1F000000),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: _buildAvatarWidget(radius: 46),
                      ),
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                        ),
                        child: const Icon(
                          Icons.camera_alt_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 54),

          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              children: [
                Text(
                  displayTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                if (_email.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    AuthProvider.formatDisplayEmail(_email),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
                if (_imageFile != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'เลือกรูปใหม่แล้ว • กดบันทึกด้านล่างเพื่อยืนยัน',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _imageFile = null),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Text(
                            'ยกเลิกรูปนี้',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),

                // แถบป้ายสรุปสถานะบัญชี (วิธีการเข้าสู่ระบบ + จำนวนรถที่ดูแล)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _buildMetaBadge(
                      icon: (_isGoogleAccount && _isLineLoginLinked)
                          ? Icons.link_rounded
                          : (_isLinePrimaryAccount
                                ? Icons.chat_bubble_outline_rounded
                                : (_isGoogleAccount
                                      ? Icons.verified_user_outlined
                                      : Icons.alternate_email_rounded)),
                      label: (_isGoogleAccount && _isLineLoginLinked)
                          ? 'Google + LINE (บัญชีเดียว)'
                          : (_isLinePrimaryAccount
                                ? 'บัญชี LINE'
                                : (_isGoogleAccount
                                      ? 'บัญชี Google'
                                      : 'บัญชีอีเมล')),
                      color: (_isGoogleAccount && _isLineLoginLinked)
                          ? const Color(0xFF0284C7)
                          : (_isLinePrimaryAccount
                                ? const Color(0xFF06C755)
                                : colors.primary),
                    ),
                    _buildMetaBadge(
                      icon: Icons.two_wheeler_rounded,
                      label: 'รถที่ลงทะเบียน $_motoCount คัน',
                      color: const Color(0xFF475569),
                    ),
                    _buildMetaBadge(
                      icon: _isLineLinked
                          ? Icons.check_circle_outline_rounded
                          : Icons.notifications_none_rounded,
                      label: _isLineLinked
                          ? 'เชื่อม LINE แล้ว'
                          : 'ยังไม่เชื่อม LINE',
                      color: _isLineLinked
                          ? const Color(0xFF06C755)
                          : const Color(0xFF64748B),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaBadge({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalInfoCard(AppColors colors) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.badge_outlined,
                  size: 18,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ข้อมูลโปรไฟล์',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Text(
            'ชื่อที่แสดงในแอป',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _usernameController,
            inputFormatters: AppInputFormatters.singleLine(maxLength: 40),
            decoration: InputDecoration(
              hintText: 'เช่น สมชาย สายทัวร์ริ่ง',
              prefixIcon: const Icon(Icons.person_outline_rounded, size: 20),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) {
                return 'กรุณากรอกชื่อผู้ใช้งาน';
              }
              return null;
            },
          ),
          const SizedBox(height: 14),

          Text(
            'อีเมลบัญชีหลัก',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.mail_outline_rounded,
                  size: 19,
                  color: Colors.grey[600],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AuthProvider.formatDisplayEmail(_email),
                    style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                  ),
                ),
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: Colors.grey[400],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: (_savingProfile || !_hasUnsavedChanges)
                  ? null
                  : _saveProfile,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.shade300,
                disabledForegroundColor: Colors.grey.shade600,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _savingProfile
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 19),
              label: Text(
                _savingProfile
                    ? 'กำลังบันทึก...'
                    : (_hasUnsavedChanges
                          ? 'บันทึกการเปลี่ยนแปลง'
                          : 'ข้อมูลเป็นปัจจุบันแล้ว'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLinkedLoginProvidersCard(AppColors colors) {
    final bool bothUnified = _isGoogleAccount && _isLineLoginLinked;
    final bool canUnlinkGoogle =
        _isGoogleAccount && (_isLineLoginLinked || _hasPasswordProvider);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: bothUnified
              ? const Color(0xFF0284C7).withValues(alpha: 0.3)
              : Colors.grey.withValues(alpha: 0.14),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.link_rounded,
                  size: 19,
                  color: Color(0xFF0284C7),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ผูกบัญชีเข้าสู่ระบบร่วมกัน (Google ↔ LINE)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'เชื่อมทั้งสองช่องทางไว้ในบัญชีเดียว กดล็อกอินปุ่มไหนก็ได้ข้อมูลชุดเดียวกัน',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (bothUnified) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.25),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.verified_rounded,
                    size: 18,
                    color: Color(0xFF16A34A),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ผูกสำเร็จแล้ว: คุณสามารถเข้าสู่ระบบด้วยปุ่ม Google หรือ LINE ได้ในบัญชีเดียวกัน',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // แถวที่ 1: Google
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Row(
              children: [
                Image.asset(
                  'assets/Google_Rounded_Solid_icon.png',
                  width: 24,
                  height: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'บัญชี Google',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _isGoogleAccount
                            ? 'ผูกเข้าสู่ระบบแล้ว${!AuthProvider.isSyntheticLineEmail(_email) && _email.isNotEmpty ? ' ($_email)' : ''}'
                            : 'ยังไม่ได้ผูกกับบัญชีนี้',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: _isGoogleAccount
                              ? const Color(0xFF16A34A)
                              : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!_isGoogleAccount)
                  OutlinedButton(
                    onPressed: _linkingProvider
                        ? null
                        : () async {
                            setState(() => _linkingProvider = true);
                            await context
                                .read<AuthProvider>()
                                .linkGoogleToCurrentAccount(context);
                            if (mounted) {
                              setState(() => _linkingProvider = false);
                              await _loadUserData();
                            }
                          },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'ผูก Google',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else if (canUnlinkGoogle)
                  TextButton(
                    onPressed: _linkingProvider
                        ? null
                        : () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                title: const Text('ยกเลิกการผูก Google'),
                                content: const Text(
                                  'ต้องการยกเลิกการผูกบัญชี Google ออกจากบัญชีนี้ใช่หรือไม่? (คุณยังเข้าสู่ระบบผ่านช่องทางอื่นที่ผูกไว้ได้ตามปกติ)',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('ปิด'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFDC2626),
                                      foregroundColor: Colors.white,
                                    ),
                                    child: const Text('ยกเลิกผูก'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm == true && mounted) {
                              setState(() => _linkingProvider = true);
                              await context
                                  .read<AuthProvider>()
                                  .unlinkGoogleFromCurrentAccount(context);
                              if (mounted) {
                                setState(() => _linkingProvider = false);
                                await _loadUserData();
                              }
                            }
                          },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'ยกเลิกผูก',
                      style: TextStyle(fontSize: 12),
                    ),
                  )
                else
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF16A34A),
                    size: 20,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // แถวที่ 2: LINE
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Row(
              children: [
                Image.asset(
                  'assets/Line_Rounded_Solid_icon.png',
                  width: 24,
                  height: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'บัญชี LINE',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _isLineLoginLinked
                            ? 'ผูกเข้าสู่ระบบ & รับแจ้งเตือนแล้ว'
                            : (_hasPasswordProvider
                                  ? (_isLineLinked
                                        ? 'ผูกรับแจ้งเตือนแล้ว (บัญชีรหัสผ่านอีเมล)'
                                        : 'รองรับการผูกรับแจ้งเตือนด้านล่าง')
                                  : (_isLineLinked
                                        ? 'ผูกแจ้งเตือนแล้ว • กดเชื่อมล็อกอินเพิ่มได้'
                                        : 'ยังไม่ได้ผูกกับบัญชีนี้')),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: _isLineLoginLinked
                              ? const Color(0xFF06C755)
                              : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!_isLineLoginLinked && !_hasPasswordProvider)
                  ElevatedButton(
                    onPressed: _linkingProvider
                        ? null
                        : () async {
                            setState(() => _linkingProvider = true);
                            await context
                                .read<AuthProvider>()
                                .linkLineForNotifications(context);
                            if (mounted) {
                              setState(() => _linkingProvider = false);
                              await _loadUserData();
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06C755),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _isLineLinked ? 'เชื่อมล็อกอิน' : 'ผูก LINE',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else if (_isLineLoginLinked)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF06C755),
                    size: 20,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineIntegrationCard(AppColors colors) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _isLineLinked
              ? const Color(0xFF06C755).withValues(alpha: 0.3)
              : Colors.grey.withValues(alpha: 0.14),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFF06C755).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Image.asset('assets/Line_Rounded_Solid_icon.png'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'การแจ้งเตือนผ่าน LINE',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: _isLineLinked
                                ? const Color(
                                    0xFF06C755,
                                  ).withValues(alpha: 0.12)
                                : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _isLineLinked ? 'เชื่อมต่อแล้ว' : 'ยังไม่เชื่อมต่อ',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _isLineLinked
                                  ? const Color(0xFF06C755)
                                  : Colors.grey[700],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'รับการ์ดแจ้งเตือนรอบเช็คระยะ เอกสารใกล้หมดอายุ และรายงานสรุปค่าใช้จ่ายประจำเดือนทางแชท LINE',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_isLineLinked) ...[
            const SizedBox(width: double.infinity, child: TestNotiButton()),
            if (_isLineLoginLinked &&
                !_isGoogleAccount &&
                !_hasPasswordProvider) ...[
              const SizedBox(height: 10),
              Text(
                'ขณะนี้คุณเข้าสู่ระบบหลักด้วย LINE เพียงช่องทางเดียว หากต้องการยกเลิกการผูก LINE กรุณาผูกบัญชี Google ในการ์ดด้านบนก่อน',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ] else ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        title: const Text('ยกเลิกการเชื่อมต่อ LINE'),
                        content: const Text(
                          'คุณจะไม่ได้รับการ์ดแจ้งเตือนทาง LINE และจะไม่สามารถกดเข้าสู่ระบบด้วยปุ่ม LINE เข้าบัญชีนี้ได้จนกว่าจะผูกใหม่ ต้องการยกเลิกหรือไม่?',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('ปิด'),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('ยกเลิกการผูก'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true && mounted) {
                      await context
                          .read<AuthProvider>()
                          .unlinkLineForNotifications(context);
                      await _loadUserData();
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                  label: const Text('ยกเลิกการผูกบัญชี LINE'),
                ),
              ),
            ],
          ] else
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  await context.read<AuthProvider>().linkLineForNotifications(
                    context,
                  );
                  await _loadUserData();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06C755),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Image.asset(
                  'assets/Line_Rounded_Solid_icon.png',
                  width: 22,
                  height: 22,
                ),
                label: const Text(
                  'ผูกบัญชี LINE เพื่อรับแจ้งเตือน',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSecurityAndSessionCard(AppColors colors) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.blueGrey.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ความปลอดภัยและการใช้งานบัญชี',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (_hasPasswordProvider && _email.isNotEmpty) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _sendingResetEmail ? null : _handleSendPasswordReset,
                icon: _sendingResetEmail
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_reset_rounded, size: 19),
                label: const Text('ส่งลิงก์เปลี่ยนรหัสผ่านทางอีเมล'),
              ),
            ),
            const SizedBox(height: 10),
          ],

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _deletingAccount ? null : _confirmLogout,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                foregroundColor: kDestructiveText,
                backgroundColor: kDestructiveBg,
                side: const BorderSide(color: kDestructiveBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.logout_rounded, size: 19),
              label: const Text(
                'ออกจากระบบ',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: _deletingAccount ? null : _confirmDeleteAccount,
              style: TextButton.styleFrom(
                foregroundColor: Colors.grey[600],
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
              icon: _deletingAccount
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_forever_outlined, size: 18),
              label: Text(
                _deletingAccount
                    ? 'กำลังลบบัญชีและข้อมูลทั้งหมด...'
                    : 'ลบบัญชีผู้ใช้งานถาวร',
                style: const TextStyle(fontSize: 13.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountDeleteDialogBody extends StatefulWidget {
  final bool hasPasswordProvider;
  final String email;
  final TextEditingController passCtrl;
  final bool initialObscure;

  const _AccountDeleteDialogBody({
    required this.hasPasswordProvider,
    required this.email,
    required this.passCtrl,
    required this.initialObscure,
  });

  @override
  State<_AccountDeleteDialogBody> createState() =>
      _AccountDeleteDialogBodyState();
}

class _AccountDeleteDialogBodyState extends State<_AccountDeleteDialogBody> {
  late bool _obscure = widget.initialObscure;
  String? _errorText;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: kDestructiveText),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'ยืนยันการลบบัญชีถาวร',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ข้อมูลรถจักรยานยนต์ทุกคัน ตารางแจ้งเตือน ประวัติการดูแล บันทึกกิจกรรม และข้อมูลโปรไฟล์ทั้งหมดจะถูกลบอย่างถาวรและไม่สามารถกู้คืนได้',
              style: TextStyle(fontSize: 13.5, height: 1.45),
            ),
            if (widget.hasPasswordProvider) ...[
              const SizedBox(height: 14),
              Text(
                'กรอกรหัสผ่านของ ${widget.email} เพื่อยืนยัน',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: widget.passCtrl,
                obscureText: _obscure,
                onChanged: (_) {
                  if (_errorText != null) setState(() => _errorText = null);
                },
                decoration: InputDecoration(
                  hintText: 'รหัสผ่านปัจจุบัน',
                  errorText: _errorText,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        OutlinedButton(
          onPressed: () {
            if (widget.hasPasswordProvider && widget.passCtrl.text.isEmpty) {
              setState(() => _errorText = 'กรุณากรอกรหัสผ่านเพื่อยืนยัน');
              return;
            }
            Navigator.pop(context, true);
          },
          style: OutlinedButton.styleFrom(
            backgroundColor: kDestructiveBg,
            foregroundColor: kDestructiveText,
            side: const BorderSide(color: kDestructiveBorder, width: 1.2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'ลบบัญชีถาวร',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
