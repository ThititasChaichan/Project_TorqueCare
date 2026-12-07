import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_line_sdk/flutter_line_sdk.dart';
import 'package:moto/screen/BaseLayout.dart';
import 'package:moto/screen/home.dart';
import 'package:moto/screen/motoProfile.dart';
import 'package:moto/screen/splash.dart';
import 'package:moto/screen/uiverse_loader.dart';
import 'package:provider/provider.dart';

import 'auth_provider.dart';
import 'moto_provider.dart';
import 'notification_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}

  await LineSDK.instance.setup('2008276410');
  await Firebase.initializeApp();
  await NotificationService().init();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => MotoProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return MaterialApp(
            title: 'TorqueCare',
            debugShowCheckedModeBanner: false,
            theme: themeProvider.themeData,
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: UiverseLoader()));
        }

        final user = snapshot.data;
        if (user != null) {
          return _SignedInBootstrapGate(key: ValueKey(user.uid), uid: user.uid);
        }

        return const SplashScreen();
      },
    );
  }
}

/// โหลดรายการรถของผู้ใช้และเลือกรถคันล่าสุดให้อัตโนมัติ
/// หากมีรถอยู่แล้วจะเข้าสู่หน้าหลัก (HomeScreen) ทันที หากยังไม่มีรถเลยจะพาไปหน้าเพิ่มรถคันแรก
class _SignedInBootstrapGate extends StatefulWidget {
  final String uid;

  const _SignedInBootstrapGate({super.key, required this.uid});

  @override
  State<_SignedInBootstrapGate> createState() => _SignedInBootstrapGateState();
}

class _SignedInBootstrapGateState extends State<_SignedInBootstrapGate> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      final motoProvider = context.read<MotoProvider>();
      await motoProvider.loadMotosFromFirestore(uid: widget.uid);
    } catch (e) {
      debugPrint('Error bootstrapping user motos: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: UiverseLoader()));
    }

    final hasMotos = context.select<MotoProvider, bool>(
      (p) => p.motoList.isNotEmpty || p.selectedMoto != null,
    );

    if (hasMotos) {
      return const BaseLayout(body: HomeScreen(), activeIndex: 0);
    }
    return const MotoProfilePage();
  }
}
