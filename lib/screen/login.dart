import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:moto/auth_provider.dart';
import 'package:moto/main.dart';
import 'package:moto/screen/registerPage.dart';
import 'package:moto/theme/app_theme.dart';
import 'package:provider/provider.dart';

class LoginField extends StatefulWidget {
  const LoginField({super.key});
  @override
  State<LoginField> createState() => _LoginFieldState();
}

class _LoginFieldState extends State<LoginField> {
  static const Color _brandGreen = Color(0xFF157347);

  final _formKey = GlobalKey<FormState>();
  final _userController = TextEditingController();
  final _passController = TextEditingController();
  bool _loading = false;
  bool _obscurePassword = true;

  Future<void> _loginWithEmail() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _userController.text.trim(),
        password: _passController.text,
      );
      await _syncAuthProfileToFirestore(cred.user);
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const AuthGate()),
          (route) => false,
        );
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'เข้าสู่ระบบไม่สำเร็จ';
      if (e.code == 'user-not-found') {
        msg = 'ไม่พบบัญชีผู้ใช้นี้';
      } else if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'อีเมลหรือรหัสผ่านไม่ถูกต้อง';
      } else if (e.code == 'too-many-requests') {
        msg = 'ลองผิดหลายครั้งเกินไป กรุณารอสักครู่แล้วลองใหม่';
      }
      if (mounted) {
        showAppToast(context, msg, isError: true);
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'เกิดข้อผิดพลาด: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    FocusScope.of(context).unfocus();
    final emailCtrl = TextEditingController(text: _userController.text.trim());
    String? errorText;
    bool sending = false;

    final String? sentToEmail = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              padding: EdgeInsets.fromLTRB(24, 14, 24, bottomInset + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: _brandGreen.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.lock_reset_rounded,
                          color: _brandGreen,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ลืมรหัสผ่านใช่ไหม?',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF111827),
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'กรอกอีเมลที่ใช้สมัครเพื่อรับลิงก์ตั้งรหัสผ่านใหม่',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: emailCtrl,
                    autofocus: emailCtrl.text.isEmpty,
                    keyboardType: TextInputType.emailAddress,
                    decoration: _buildInputDecoration(
                      label: 'อีเมลของคุณ',
                      hint: 'example@email.com',
                      prefixIcon: Icons.email_outlined,
                    ).copyWith(errorText: errorText),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brandGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: sending
                          ? null
                          : () async {
                              final email = emailCtrl.text.trim();
                              if (email.isEmpty) {
                                setModalState(
                                  () => errorText = 'กรุณากรอกอีเมล',
                                );
                                return;
                              }
                              if (!RegExp(
                                r'^[^@]+@[^@]+\.[^@]+',
                              ).hasMatch(email)) {
                                setModalState(
                                  () => errorText = 'รูปแบบอีเมลไม่ถูกต้อง',
                                );
                                return;
                              }

                              setModalState(() {
                                sending = true;
                                errorText = null;
                              });

                              try {
                                await FirebaseAuth.instance
                                    .sendPasswordResetEmail(email: email);
                                if (ctx.mounted) {
                                  Navigator.of(ctx).pop(email);
                                }
                              } on FirebaseAuthException catch (e) {
                                String errMsg =
                                    'ไม่สามารถส่งอีเมลรีเซ็ตรหัสผ่านได้';
                                if (e.code == 'user-not-found') {
                                  errMsg = 'ไม่พบบัญชีที่ใช้อีเมลนี้ในระบบ';
                                } else if (e.code == 'invalid-email') {
                                  errMsg = 'รูปแบบอีเมลไม่ถูกต้อง';
                                } else if (e.code == 'too-many-requests') {
                                  errMsg =
                                      'ส่งคำขอถี่เกินไป กรุณารอสักครู่แล้วลองใหม่';
                                }
                                if (ctx.mounted) {
                                  setModalState(() {
                                    sending = false;
                                    errorText = errMsg;
                                  });
                                }
                              } catch (e) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    sending = false;
                                    errorText = 'เกิดข้อผิดพลาด: $e';
                                  });
                                }
                              }
                            },
                      child: sending
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'ส่งลิงก์ตั้งรหัสผ่านใหม่',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (sentToEmail != null && mounted) {
      _userController.text = sentToEmail;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          buildAppCardSnackBar(
            'ส่งลิงก์ตั้งรหัสผ่านใหม่ไปที่ $sentToEmail แล้ว (โปรดเช็คกล่องจดหมายและ Junk/Spam)',
            duration: const Duration(seconds: 5),
          ),
        );
    }
  }

  Future<void> _syncAuthProfileToFirestore(
    User? user, {
    GoogleSignInAccount? googleUser,
  }) async {
    if (user == null) return;
    try {
      final docRef = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid);
      final snap = await docRef.get();
      final existing = snap.data() ?? const <String, dynamic>{};

      String firstNonEmpty(Iterable<String?> candidates) {
        for (final item in candidates) {
          final v = (item ?? '').trim();
          if (v.isNotEmpty) return v;
        }
        return '';
      }

      final resolvedEmail = firstNonEmpty([
        existing['email']?.toString(),
        user.email,
        googleUser?.email,
        ...user.providerData.map((p) => p.email),
      ]);

      final emailPrefix = resolvedEmail.contains('@')
          ? resolvedEmail.split('@').first.trim()
          : '';

      final resolvedName = firstNonEmpty([
        existing['username']?.toString(),
        user.displayName,
        googleUser?.displayName,
        ...user.providerData.map((p) => p.displayName),
        emailPrefix,
      ]);

      final resolvedPhoto = firstNonEmpty([
        existing['photoUrl']?.toString(),
        user.photoURL,
        googleUser?.photoUrl,
        ...user.providerData.map((p) => p.photoURL),
      ]);

      final updates = <String, dynamic>{};
      if ((existing['email'] ?? '').toString().trim().isEmpty &&
          resolvedEmail.isNotEmpty) {
        updates['email'] = resolvedEmail;
      }
      if ((existing['username'] ?? '').toString().trim().isEmpty &&
          resolvedName.isNotEmpty) {
        updates['username'] = resolvedName;
      }
      if ((existing['photoUrl'] ?? '').toString().trim().isEmpty &&
          resolvedPhoto.isNotEmpty) {
        updates['photoUrl'] = resolvedPhoto;
      }

      if (updates.isNotEmpty) {
        updates['updatedAt'] = FieldValue.serverTimestamp();
        await docRef.set(updates, SetOptions(merge: true));
      }

      if ((user.displayName ?? '').trim().isEmpty && resolvedName.isNotEmpty) {
        await user.updateDisplayName(resolvedName);
      }
      if ((user.photoURL ?? '').trim().isEmpty && resolvedPhoto.isNotEmpty) {
        await user.updatePhotoURL(resolvedPhoto);
      }
    } catch (e) {
      debugPrint('Sync auth profile warning: $e');
    }
  }

  Future<void> _signInWithGoogle() async {
    try {
      final GoogleSignInAccount? googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) return;
      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      final userCred = await FirebaseAuth.instance.signInWithCredential(
        credential,
      );
      await _syncAuthProfileToFirestore(userCred.user, googleUser: googleUser);
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const AuthGate()),
          (route) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'Google Sign-In ล้มเหลว: $e', isError: true);
      }
    }
  }

  Future<void> _signInWithLine() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final cred = await context.read<AuthProvider>().signInWithLineAccount();
      if (!mounted) return;
      if (cred == null) {
        setState(() => _loading = false);
        return;
      }
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const AuthGate()),
        (route) => false,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppToast(
          context,
          'เข้าสู่ระบบด้วย LINE ไม่สำเร็จ: $e',
          isError: true,
        );
      }
    }
  }

  @override
  void dispose() {
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  InputDecoration _buildInputDecoration({
    required String label,
    required String hint,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: Colors.grey[700], fontSize: 14),
      hintStyle: TextStyle(color: Colors.grey[400], fontSize: 13.5),
      prefixIcon: Icon(prefixIcon, color: _brandGreen, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xFFF4F6F8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _brandGreen, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.4),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // กลุ่มเนื้อหาหลักของการ์ด
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'เข้าสู่ระบบ',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'เข้าสู่ระบบเพื่อจัดการข้อมูลและเช็คระยะรถคู่ใจของคุณ',
                style: TextStyle(fontSize: 13.5, color: Colors.grey[600]),
              ),
              const SizedBox(height: 22),

              // ช่อง Email
              TextFormField(
                controller: _userController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                style: const TextStyle(
                  color: Color(0xFF111827),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                decoration: _buildInputDecoration(
                  label: 'อีเมล (Email)',
                  hint: 'example@email.com',
                  prefixIcon: Icons.email_outlined,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'กรุณากรอกอีเมล';
                  }
                  if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(v.trim())) {
                    return 'รูปแบบอีเมลไม่ถูกต้อง';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // ช่อง Password
              TextFormField(
                controller: _passController,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _loginWithEmail(),
                style: const TextStyle(
                  color: Color(0xFF111827),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                decoration: _buildInputDecoration(
                  label: 'รหัสผ่าน (Password)',
                  hint: 'กรอกรหัสผ่านของคุณ',
                  prefixIcon: Icons.lock_outline_rounded,
                  suffixIcon: IconButton(
                    tooltip: _obscurePassword ? 'แสดงรหัสผ่าน' : 'ซ่อนรหัสผ่าน',
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: Colors.grey[600],
                      size: 20,
                    ),
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                  ),
                ),
                validator: (v) =>
                    v == null || v.isEmpty ? 'กรุณากรอกรหัสผ่าน' : null,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _showForgotPasswordDialog,
                  style: TextButton.styleFrom(
                    foregroundColor: _brandGreen,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'ลืมรหัสผ่าน?',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // ปุ่มเข้าสู่ระบบหลัก
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandGreen,
                    foregroundColor: Colors.white,
                    elevation: 3,
                    shadowColor: _brandGreen.withValues(alpha: 0.35),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _loading ? null : _loginWithEmail,
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'เข้าสู่ระบบ',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.3,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 22),

              // เส้นคั่นทางเลือกอื่น
              Row(
                children: [
                  Expanded(
                    child: Divider(color: Colors.grey[300], thickness: 1),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'หรือเข้าสู่ระบบด้วย',
                      style: TextStyle(
                        color: Colors.grey[500],
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(color: Colors.grey[300], thickness: 1),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ปุ่ม Social Login คู่ซ้าย-ขวา (Google และ LINE) ใช้งานได้จริงครบทั้งคู่
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _loading ? null : _signInWithGoogle,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1F2937),
                          backgroundColor: Colors.white,
                          side: const BorderSide(
                            color: Color(0xFFD1D5DB),
                            width: 1.2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              'assets/Google_Rounded_Solid_icon.png',
                              height: 22,
                              width: 22,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Google',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _signInWithLine,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06C755),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              'assets/Line_Rounded_Solid_Light_icon.png',
                              height: 24,
                              width: 24,
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'LINE',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          // ส่วนท้ายยึดติดด้านล่างสุดของการ์ดขาว (ไม่ปล่อยพื้นที่ด้านล่างโล่ง)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'ยังไม่มีบัญชีใช่ไหม? ',
                    style: TextStyle(color: Colors.grey[700], fontSize: 14),
                  ),
                  GestureDetector(
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const RegisterPage()),
                      );
                    },
                    child: const Text(
                      'สมัครสมาชิกใหม่',
                      style: TextStyle(
                        color: _brandGreen,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
