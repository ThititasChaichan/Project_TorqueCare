import 'package:material_ui/material_ui.dart';
import 'package:moto/screen/BaseLayout.dart';
import 'package:moto/screen/home.dart';
import 'addMoto.dart';
import 'editMoto.dart';
import 'empty_state_card.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'package:moto/moto_provider.dart';
import '../thai_provinces.dart';
import '../theme/app_theme.dart';

void main() {
  runApp(const Motoprofile());
}

class Motoprofile extends StatelessWidget {
  const Motoprofile({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Moto Profile',
      theme: ThemeData(
        primarySwatch: Colors.teal,
        scaffoldBackgroundColor: Colors.grey[100],
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: const MotoProfilePage(),
    );
  }
}

class MotoProfilePage extends StatefulWidget {
  final bool allowBack;

  const MotoProfilePage({super.key, this.allowBack = false});

  @override
  State<MotoProfilePage> createState() => _MotoProfilePageState();
}

class _MotoProfilePageState extends State<MotoProfilePage> {
  Map<String, dynamic>? motoData;
  Future<List<Map<String, dynamic>>> fetchMotoData() async {
    final user = FirebaseAuth.instance.currentUser;
    
    // ✅ ดักจับ Error: หาก user เป็น null ให้คืนค่าลิสต์ว่างกลับไปเลย แอปจะได้ไม่พัง
    if (user == null) return []; 

    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('motos')
        .get();

    return snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().colors;

    return PopScope(
      canPop: widget.allowBack,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text(
            'ข้อมูลจักรยานยนต์ของฉัน',
            style: TextStyle(fontWeight: FontWeight.w500),
          ),
          backgroundColor: colors.appBarBg,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 1,
          leading: widget.allowBack
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_ios_rounded),
                  onPressed: () => Navigator.pop(context),
                )
              : null,
        ),
      body: RefreshIndicator(
        color: colors.primary,
        backgroundColor: colors.surface,
        onRefresh: () async {
          setState(() {});
        },
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: fetchMotoData(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final motos = snapshot.data ?? [];

            if (motos.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 40, 20, 96),
                children: [
                  AppEmptyStateCard(
                    colors: colors,
                    icon: Icons.two_wheeler_rounded,
                    title: 'ยังไม่มีข้อมูลจักรยานยนต์ของคุณ',
                    subtitle:
                        'เพิ่มรถคันโปรดเพื่อเริ่มใช้งานตารางเช็คระยะเฉพาะรุ่น แจ้งเตือนต่อเอกสาร และสรุปค่าใช้จ่ายการดูแลครบในที่เดียว',
                    actionLabel: 'เพิ่มจักรยานยนต์คันแรก',
                    actionIcon: Icons.add_rounded,
                    onAction: () async {
                      final result =
                          await Navigator.push<Map<String, dynamic>>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const AddMotoPage(),
                            ),
                          );
                      if (result != null && mounted) {
                        setState(() => motoData = result);
                      }
                    },
                  ),
                ],
              );
            }

            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
              itemCount: motos.length,
              itemBuilder: (context, index) {
                final moto = motos[index];

                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.motorcycle,
                      size: 32,
                      color: colors.primary,
                    ),
                    title: Text(
                      moto['brand'] ?? 'ไม่ทราบยี่ห้อ',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      'รุ่น: ${moto['model'] ?? '-'}${moto['variant'] != null && moto['variant'].toString().isNotEmpty ? ' • ${moto['variant']}' : ''} (${moto['year'] ?? '-'})\nทะเบียน: ${formatPlateWithProvince(moto['plate'], moto['plateProvince'])}',
                    ),
                    onTap: () {
                      context.read<MotoProvider>().setMoto(moto);

                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              BaseLayout(body: HomeScreen(), activeIndex: 0),
                        ),
                        (route) => false,
                      );
                    },
                    trailing: Container(
                      padding: const EdgeInsets.only(left: 20.0),
                      child: IconButton(
                        icon: Icon(
                          Icons.edit_rounded,
                          size: 28,
                          color: colors.primary,
                        ),
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditMotoPage(
                                motoId: moto['id'],
                                existingData: moto,
                              ),
                            ),
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),

      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        onPressed: () async {
          final result = await Navigator.push<Map<String, dynamic>>(
            context,
            MaterialPageRoute(builder: (_) => const AddMotoPage()),
          );
          if (result != null) {
            setState(() {
              // อัปเดตทั้ง motoData และให้ FutureBuilder โหลดใหม่
              motoData = result;
            });
          }
        },
        child: const Icon(Icons.add),
      ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      ),
    );
  }
}
