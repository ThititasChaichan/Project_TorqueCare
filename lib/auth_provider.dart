import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_line_sdk/flutter_line_sdk.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:moto/line_notification_service.dart';
import 'package:moto/moto_provider.dart';
import 'package:moto/notification_service.dart';
import 'package:moto/reminder_helper.dart';
import 'package:moto/theme/app_theme.dart';
import 'package:provider/provider.dart';

class AuthProvider extends ChangeNotifier {
  UserProfile? _lineUserProfile;

  UserProfile? get lineUserProfile => _lineUserProfile;

  /// ตรวจว่าอีเมลเป็นอีเมลสังเคราะห์ของระบบล็อกอินผ่าน LINE หรือไม่
  static bool isSyntheticLineEmail(String? email) {
    final clean = (email ?? '').trim().toLowerCase();
    return clean.endsWith('@line.torquecare.app') ||
        clean.endsWith('@motoapp.com');
  }

  /// เลือกอีเมลจริงมาแสดงเป็นอันดับแรกเสมอ (หากผูกทั้ง Google และ LINE จะแสดงอีเมล Google จริงแทนอีเมลสังเคราะห์)
  static String pickBestDisplayEmail(Iterable<String?> candidates) {
    for (final c in candidates) {
      final v = (c ?? '').trim();
      if (v.isNotEmpty && !isSyntheticLineEmail(v)) return v;
    }
    for (final c in candidates) {
      final v = (c ?? '').trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  /// แปลงข้อความอีเมลสำหรับแสดงบนหน้า UI (ซ่อนอีเมลสังเคราะห์ของ LINE ให้ดูสะอาดตา)
  static String formatDisplayEmail(String? email) {
    final clean = (email ?? '').trim();
    if (clean.isEmpty) return 'ไม่มีอีเมล';
    if (isSyntheticLineEmail(clean)) return 'เข้าสู่ระบบผ่านบัญชี LINE';
    return clean;
  }

  /// ตรวจว่า Firebase User ปัจจุบันมีการผูกสิทธิ์ล็อกอินด้วย LINE ไว้ใน UID นี้แล้วหรือไม่
  static bool hasLinkedLineAuthProvider(User? user) {
    if (user == null) return false;
    return user.providerData.any(
      (p) => p.providerId == 'password' && isSyntheticLineEmail(p.email),
    );
  }

  /// ตรวจว่า Firebase User ปัจจุบันใช้รหัสผ่านอีเมลปกติ (ไม่ใช่รหัสสังเคราะห์ของ LINE) หรือไม่
  static bool hasRealPasswordProvider(User? user) {
    if (user == null) return false;
    return user.providerData.any(
      (p) => p.providerId == 'password' && !isSyntheticLineEmail(p.email),
    );
  }

  /// สร้างรหัสผ่านเฉพาะตัวจาก LINE User ID แบบ Deterministic สำหรับผูกกับ Firebase Auth
  static String deriveLineFirebasePassword(String lineId) {
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    final payload = 'TorqueCare_LINE_Auth_v2::$lineId';
    for (int i = 0; i < payload.length; i++) {
      final c = payload.codeUnitAt(i);
      h1 = ((h1 ^ c) * 0x01000193) & 0x7fffffff;
      h2 = ((h2 + (c * (i + 17))) ^ (h1 >> 3)) & 0x7fffffff;
    }
    return 'TqL!${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}#9';
  }

  /// เข้าสู่ระบบหลักด้วยบัญชี LINE (หากเคยผูกกับบัญชี Google ไว้แล้ว จะเข้าสู่บัญชีเดียวกันทันที!)
  Future<UserCredential?> signInWithLineAccount() async {
    final result = await LineSDK.instance.login(scopes: ['profile', 'openid']);
    final profile = result.userProfile;
    if (profile == null) return null;

    _lineUserProfile = profile;
    final lineId = profile.userId;
    final displayName = profile.displayName.trim();
    final pictureUrl = (profile.pictureUrl ?? '').toString().trim();

    final primaryEmail = 'line_${lineId.toLowerCase()}@line.torquecare.app';
    final primaryPassword = deriveLineFirebasePassword(lineId);
    final legacyEmail = '$lineId@motoapp.com';
    final legacyPassword = 'Moto_${lineId}_2026!';

    final auth = FirebaseAuth.instance;
    UserCredential? cred;

    try {
      cred = await auth.signInWithEmailAndPassword(
        email: primaryEmail,
        password: primaryPassword,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
        try {
          cred = await auth.signInWithEmailAndPassword(
            email: legacyEmail,
            password: legacyPassword,
          );
        } on FirebaseAuthException {
          cred = await auth.createUserWithEmailAndPassword(
            email: primaryEmail,
            password: primaryPassword,
          );
        }
      } else {
        rethrow;
      }
    }

    final user = cred.user;
    if (user != null) {
      final docRef = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid);
      final snap = await docRef.get();
      final existing = snap.data() ?? const <String, dynamic>{};
      final alreadyWelcomed = existing['welcomeSentByApp'] == true;
      final hasGoogle = user.providerData.any(
        (p) => p.providerId == 'google.com',
      );
      final realEmail = pickBestDisplayEmail([
        existing['email']?.toString(),
        ...user.providerData.map((p) => p.email),
        user.email,
      ]);

      final updates = <String, dynamic>{
        'lineUserId': lineId,
        'isLineLinked': true,
        'isLineLoginLinked': true,
        if (!hasGoogle) 'authProvider': 'line',
        if (realEmail.isNotEmpty && !isSyntheticLineEmail(realEmail))
          'email': realEmail,
        'welcomeSentByApp': true,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if ((existing['username'] ?? '').toString().trim().isEmpty &&
          displayName.isNotEmpty) {
        updates['username'] = displayName;
      }
      if ((existing['photoUrl'] ?? '').toString().trim().isEmpty &&
          pictureUrl.isNotEmpty) {
        updates['photoUrl'] = pictureUrl;
      }
      if (!snap.exists) {
        updates['createdAt'] = FieldValue.serverTimestamp();
      }
      await docRef.set(updates, SetOptions(merge: true));

      try {
        if ((user.displayName ?? '').trim().isEmpty && displayName.isNotEmpty) {
          await user.updateDisplayName(displayName);
        }
        if ((user.photoURL ?? '').trim().isEmpty && pictureUrl.isNotEmpty) {
          await user.updatePhotoURL(pictureUrl);
        }
      } catch (_) {}

      if (!alreadyWelcomed) {
        await LineNotificationService.sendWelcomeMessage(lineId);
      }
    }

    notifyListeners();
    return cred;
  }

  /// ผูกบัญชี LINE เข้ากับบัญชีปัจจุบัน (ทั้งรับแจ้งเตือน และผูกสิทธิ์ล็อกอินเป็น UID เดียวกับ Google อัตโนมัติ!)
  Future<void> linkLineForNotifications(BuildContext context) async {
    try {
      User? currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        if (!context.mounted) return;
        showAppToast(
          context,
          'กรุณาเข้าสู่ระบบด้วยบัญชีหลักก่อน',
          isWarning: true,
        );
        return;
      }

      final result = await LineSDK.instance.login(
        scopes: ['profile', 'openid'],
      );
      final profile = result.userProfile;
      if (profile == null) return;
      _lineUserProfile = profile;
      final lineId = profile.userId;
      final lineName = profile.displayName.trim();
      final linePhoto = (profile.pictureUrl ?? '').toString().trim();

      final primaryEmail = 'line_${lineId.toLowerCase()}@line.torquecare.app';
      final primaryPassword = deriveLineFirebasePassword(lineId);
      final lineCred = EmailAuthProvider.credential(
        email: primaryEmail,
        password: primaryPassword,
      );

      final bool canLinkLoginCred =
          !hasRealPasswordProvider(currentUser) &&
          !hasLinkedLineAuthProvider(currentUser);
      bool mergedDuplicateAccount = false;
      int mergedMotoCount = 0;

      if (canLinkLoginCred) {
        try {
          await currentUser.linkWithCredential(lineCred);
        } on FirebaseAuthException catch (e) {
          if (e.code == 'email-already-in-use' ||
              e.code == 'credential-already-in-use') {
            if (!context.mounted) return;
            final confirmMerge = await _showMergeConfirmationDialog(
              context,
              title: 'พบบัญชี LINE ที่เคยใช้งานแยกไว้',
              message:
                  'บัญชี LINE นี้เคยใช้เข้าสู่ระบบแยกเป็นอีกบัญชีหนึ่งก่อนหน้า\n\nต้องการย้ายข้อมูลรถ ตารางแจ้งเตือน และประวัติทั้งหมดเข้ามารวมกับบัญชีปัจจุบันให้เป็นบัญชีเดียวกันหรือไม่?',
            );
            if (confirmMerge != true || !context.mounted) return;

            // เตรียมโทเค็น Google ของบัญชีหลักไว้ก่อนสลับไปอ่านข้อมูลบัญชี LINE เดิม
            final gAccount =
                await GoogleSignIn().signInSilently() ??
                await GoogleSignIn().signIn();
            if (gAccount == null) return;
            final gAuth = await gAccount.authentication;
            final googleCred = GoogleAuthProvider.credential(
              accessToken: gAuth.accessToken,
              idToken: gAuth.idToken,
            );

            // 1) เข้าบัญชี LINE เดิมชั่วคราวเพื่อดึงข้อมูลทั้งหมดและลบบัญชีซ้ำออก
            UserCredential dupCred;
            try {
              dupCred = await FirebaseAuth.instance.signInWithEmailAndPassword(
                email: primaryEmail,
                password: primaryPassword,
              );
            } on FirebaseAuthException {
              dupCred = await FirebaseAuth.instance.signInWithEmailAndPassword(
                email: '$lineId@motoapp.com',
                password: 'Moto_${lineId}_2026!',
              );
            }

            final dupUser = dupCred.user!;
            final snapshot = await ReminderHelper.exportUserDataSnapshot(
              uid: dupUser.uid,
            );
            mergedMotoCount = snapshot.motos.length;

            final notiService = NotificationService();
            await ReminderHelper.deleteEntireUserData(
              uid: dupUser.uid,
              onClearDocNotification: notiService.clearScheduledKeys,
              onClearEventNotification: notiService.cancelEventReminder,
            );
            await dupUser.delete();

            // 2) กลับเข้าบัญชี Google หลัก ผูก Credential ของ LINE และนำเข้าข้อมูลที่ย้ายมา
            final restoredGoogleCred = await FirebaseAuth.instance
                .signInWithCredential(googleCred);
            currentUser = restoredGoogleCred.user;
            if (currentUser == null) return;

            await currentUser.linkWithCredential(lineCred);
            await ReminderHelper.importUserDataSnapshot(
              targetUid: currentUser.uid,
              snapshot: snapshot,
            );
            mergedDuplicateAccount = true;

            if (context.mounted) {
              await context.read<MotoProvider>().loadMotosFromFirestore(
                uid: currentUser.uid,
              );
            }
          } else {
            rethrow;
          }
        }
      }

      final activeUser = FirebaseAuth.instance.currentUser;
      if (activeUser == null) return;

      final userDocRef = FirebaseFirestore.instance
          .collection('users')
          .doc(activeUser.uid);
      final existingSnap = await userDocRef.get();
      final existingData = existingSnap.data() ?? const <String, dynamic>{};
      final alreadyWelcomed = existingData['welcomeSentByApp'] == true;
      final realEmail = pickBestDisplayEmail([
        existingData['email']?.toString(),
        ...activeUser.providerData.map((p) => p.email),
        activeUser.email,
      ]);

      final updates = <String, dynamic>{
        'lineUserId': lineId,
        'isLineLinked': true,
        'isLineLoginLinked': hasLinkedLineAuthProvider(activeUser),
        'welcomeSentByApp': true,
        'lineLinkedAt': FieldValue.serverTimestamp(),
        if (realEmail.isNotEmpty && !isSyntheticLineEmail(realEmail))
          'email': realEmail,
      };
      if ((existingData['username'] ?? '').toString().trim().isEmpty &&
          lineName.isNotEmpty) {
        updates['username'] = lineName;
      }
      if ((existingData['photoUrl'] ?? '').toString().trim().isEmpty &&
          linePhoto.isNotEmpty) {
        updates['photoUrl'] = linePhoto;
      }
      await userDocRef.set(updates, SetOptions(merge: true));

      if (!alreadyWelcomed) {
        await LineNotificationService.sendWelcomeMessage(lineId);
      }

      notifyListeners();
      if (!context.mounted) return;

      final bool loginUnified = hasLinkedLineAuthProvider(activeUser);
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            mergedDuplicateAccount
                ? 'รวมบัญชีและผูก LINE สำเร็จ'
                : 'ผูกบัญชี LINE สำเร็จ',
          ),
          content: Text(
            mergedDuplicateAccount
                ? 'รวมข้อมูลรถ $mergedMotoCount คัน เข้ามาไว้ในบัญชีเดียวกันเรียบร้อยแล้ว ต่อไปคุณสามารถกดเข้าสู่ระบบด้วยปุ่ม Google หรือ LINE ก็ได้ในบัญชีเดียว'
                : (loginUnified
                      ? 'เชื่อมต่อทั้งระบบแจ้งเตือนและปุ่มเข้าสู่ระบบ LINE เข้ากับบัญชีนี้เรียบร้อยแล้ว ต่อไปสามารถล็อกอินได้ทั้ง Google และ LINE ในบัญชีเดียว'
                      : 'เชื่อมต่อระบบรับการแจ้งเตือนผ่าน LINE เรียบร้อยแล้ว'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('Error linking LINE: $e');
      if (!context.mounted) return;
      showAppToast(
        context,
        'ยกเลิกหรือไม่สามารถเชื่อมต่อ LINE ได้',
        isWarning: true,
      );
    }
  }

  /// ผูกบัญชี Google เข้ากับบัญชีปัจจุบัน (เช่น เข้าแอปด้วย LINE มาก่อน แล้วต้องการผูก Google ให้เป็นบัญชีเดียวกัน)
  Future<bool> linkGoogleToCurrentAccount(BuildContext context) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return false;

      if (currentUser.providerData.any((p) => p.providerId == 'google.com')) {
        if (context.mounted) {
          showAppToast(context, 'บัญชีนี้ผูกกับ Google อยู่แล้ว');
        }
        return true;
      }

      // เคลียร์เซสชันแคชของ Google Sign-In เพื่อให้เลือกบัญชี Google ที่ต้องการผูกได้ชัดเจน
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}

      final gAccount = await GoogleSignIn().signIn();
      if (gAccount == null) return false;
      final gAuth = await gAccount.authentication;
      final googleCred = GoogleAuthProvider.credential(
        accessToken: gAuth.accessToken,
        idToken: gAuth.idToken,
      );

      bool mergedIntoExistingGoogle = false;
      int mergedMotoCount = 0;

      try {
        await currentUser.linkWithCredential(googleCred);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'credential-already-in-use' ||
            e.code == 'account-exists-with-different-credential') {
          if (!hasLinkedLineAuthProvider(currentUser)) {
            if (context.mounted) {
              showAppToast(
                context,
                'บัญชี Google (${gAccount.email}) ถูกผูกไว้กับบัญชีอีเมลอื่นแล้ว',
                isError: true,
              );
            }
            return false;
          }

          if (!context.mounted) return false;
          final confirmMerge = await _showMergeConfirmationDialog(
            context,
            title: 'พบบัญชี Google ที่มีอยู่แล้ว',
            message:
                'บัญชี Google (${gAccount.email}) เคยเข้าใช้งานไว้แล้ว\n\nต้องการย้ายข้อมูลรถและประวัติจากบัญชี LINE ปัจจุบัน ไปรวมเข้ากับบัญชี Google เพื่อให้ล็อกอินได้ทั้ง Google และ LINE ในบัญชีเดียวหรือไม่?',
          );
          if (confirmMerge != true || !context.mounted) return false;

          final lineDoc = await FirebaseFirestore.instance
              .collection('users')
              .doc(currentUser.uid)
              .get();
          final lineId = (lineDoc.data()?['lineUserId'] ?? '')
              .toString()
              .trim();
          final currentEmail = (currentUser.email ?? '').trim();

          // 1) สำรองข้อมูลทั้งหมดของบัญชี LINE ปัจจุบัน
          final snapshot = await ReminderHelper.exportUserDataSnapshot(
            uid: currentUser.uid,
          );
          mergedMotoCount = snapshot.motos.length;

          // 2) ยืนยันตัวตนซ้ำเงียบๆ ลบข้อมูลบัญชี LINE เดิม และลบ Auth ตัวซ้ำ
          if (lineId.isNotEmpty && currentEmail.isNotEmpty) {
            final linePass = currentEmail.toLowerCase().endsWith('@motoapp.com')
                ? 'Moto_${lineId}_2026!'
                : deriveLineFirebasePassword(lineId);
            try {
              await currentUser.reauthenticateWithCredential(
                EmailAuthProvider.credential(
                  email: currentEmail,
                  password: linePass,
                ),
              );
            } catch (_) {}
          }

          final notiService = NotificationService();
          await ReminderHelper.deleteEntireUserData(
            uid: currentUser.uid,
            onClearDocNotification: notiService.clearScheduledKeys,
            onClearEventNotification: notiService.cancelEventReminder,
          );
          await currentUser.delete();

          // 3) เข้าสู่บัญชี Google หลัก ผูกสิทธิ์ LINE เข้าไป และนำเข้าข้อมูลรถทั้งหมด
          final gUserCred = await FirebaseAuth.instance.signInWithCredential(
            googleCred,
          );
          final gUser = gUserCred.user;
          if (gUser == null) return false;

          if (lineId.isNotEmpty &&
              !hasRealPasswordProvider(gUser) &&
              !hasLinkedLineAuthProvider(gUser)) {
            final lineCred = EmailAuthProvider.credential(
              email: 'line_${lineId.toLowerCase()}@line.torquecare.app',
              password: deriveLineFirebasePassword(lineId),
            );
            try {
              await gUser.linkWithCredential(lineCred);
            } catch (_) {}
          }

          await ReminderHelper.importUserDataSnapshot(
            targetUid: gUser.uid,
            snapshot: snapshot,
          );

          await FirebaseFirestore.instance
              .collection('users')
              .doc(gUser.uid)
              .set({
                'email': gAccount.email,
                if (lineId.isNotEmpty) 'lineUserId': lineId,
                if (lineId.isNotEmpty) 'isLineLinked': true,
                'isLineLoginLinked': hasLinkedLineAuthProvider(
                  FirebaseAuth.instance.currentUser,
                ),
                'welcomeSentByApp': true,
                'updatedAt': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true));

          mergedIntoExistingGoogle = true;
          if (context.mounted) {
            await context.read<MotoProvider>().loadMotosFromFirestore(
              uid: gUser.uid,
            );
          }
        } else {
          rethrow;
        }
      }

      final activeUser = FirebaseAuth.instance.currentUser;
      if (activeUser != null && !mergedIntoExistingGoogle) {
        final docRef = FirebaseFirestore.instance
            .collection('users')
            .doc(activeUser.uid);
        final snap = await docRef.get();
        final existing = snap.data() ?? const <String, dynamic>{};

        final updates = <String, dynamic>{
          'email': gAccount.email,
          'authProvider': 'google_line',
          'isLineLoginLinked': hasLinkedLineAuthProvider(activeUser),
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if ((existing['username'] ?? '').toString().trim().isEmpty &&
            (gAccount.displayName ?? '').trim().isNotEmpty) {
          updates['username'] = gAccount.displayName!.trim();
        }
        if ((existing['photoUrl'] ?? '').toString().trim().isEmpty &&
            (gAccount.photoUrl ?? '').trim().isNotEmpty) {
          updates['photoUrl'] = gAccount.photoUrl!.trim();
        }
        await docRef.set(updates, SetOptions(merge: true));
      }

      notifyListeners();
      if (context.mounted) {
        showAppToast(
          context,
          mergedIntoExistingGoogle
              ? 'รวมข้อมูลรถ $mergedMotoCount คัน และผูก Google ↔ LINE เป็นบัญชีเดียวสำเร็จ!'
              : 'ผูกบัญชี Google สำเร็จ! ต่อไปสามารถล็อกอินได้ทั้ง Google และ LINE ในบัญชีเดียว',
        );
      }
      return true;
    } catch (e) {
      debugPrint('Error linking Google: $e');
      if (context.mounted) {
        showAppToast(
          context,
          'ไม่สามารถผูกบัญชี Google ได้: $e',
          isError: true,
        );
      }
      return false;
    }
  }

  /// ยกเลิกการผูกบัญชี Google (อนุญาตเฉพาะกรณีมีช่องทางเข้าสู่ระบบอื่นผูกอยู่ด้วย เพื่อป้องกันถูกล็อกออกจากบัญชี)
  Future<bool> unlinkGoogleFromCurrentAccount(BuildContext context) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return false;

      if (currentUser.providerData.length <= 1) {
        if (context.mounted) {
          showAppToast(
            context,
            'ไม่สามารถยกเลิก Google ได้ เนื่องจากเป็นช่องทางเข้าสู่ระบบเพียงช่องทางเดียวของบัญชีนี้',
            isWarning: true,
          );
        }
        return false;
      }

      await currentUser.unlink('google.com');
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}

      notifyListeners();
      if (context.mounted) {
        showAppToast(context, 'ยกเลิกการผูกบัญชี Google เรียบร้อยแล้ว');
      }
      return true;
    } catch (e) {
      debugPrint('Error unlinking Google: $e');
      if (context.mounted) {
        showAppToast(
          context,
          'ยกเลิกการผูก Google ไม่สำเร็จ: $e',
          isError: true,
        );
      }
      return false;
    }
  }

  Future<void> unlinkLineForNotifications(BuildContext context) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      final bool hasLineAuth = hasLinkedLineAuthProvider(currentUser);
      if (hasLineAuth && currentUser.providerData.length <= 1) {
        if (!context.mounted) return;
        showAppToast(
          context,
          'คุณเข้าสู่ระบบหลักด้วย LINE เพียงช่องทางเดียว กรุณาผูกบัญชี Google ก่อนยกเลิกผูก LINE',
          isWarning: true,
        );
        return;
      }

      if (hasLineAuth && currentUser.providerData.length > 1) {
        try {
          await currentUser.unlink('password');
        } catch (_) {}
      }

      await LineSDK.instance.logout();

      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .update({
            'lineUserId': FieldValue.delete(),
            'isLineLinked': false,
            'isLineLoginLinked': false,
            'welcomeSentByApp': FieldValue.delete(),
          });

      _lineUserProfile = null;
      notifyListeners();

      if (!context.mounted) return;
      showAppToast(context, 'ยกเลิกการผูกบัญชี LINE เรียบร้อยแล้ว');
    } catch (e) {
      debugPrint('Error unlinking LINE: $e');
      if (!context.mounted) return;
      showAppToast(context, 'เกิดข้อผิดพลาดในการยกเลิกผูกบัญชี', isError: true);
    }
  }

  Future<bool?> _showMergeConfirmationDialog(
    BuildContext context, {
    required String title,
    required String message,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.merge_type_rounded, color: Color(0xFF0284C7)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('รวมเป็นบัญชีเดียว'),
          ),
        ],
      ),
    );
  }
}
