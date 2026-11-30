import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'motorcycle_catalog_model.dart';

class MotoProvider extends ChangeNotifier {
  int _lastIndex = 0;
  int get lastIndex => _lastIndex;

  void setIndex(int index) {
    _lastIndex = index;
    notifyListeners();
  }

  List<Map<String, dynamic>> _motoList = [];
  Map<String, dynamic>? selectedMoto;
  String? userId;

  MotoMaintenanceProfile? _selectedMotoProfile;
  bool _isLoadingProfile = false;
  final Map<String, MotoMaintenanceProfile> _profileCache = {};

  List<Map<String, dynamic>> get motoList => _motoList;
  MotoMaintenanceProfile? get selectedMotoProfile => _selectedMotoProfile;
  bool get isLoadingProfile => _isLoadingProfile;

  // เซ็ต userId หลัง login หรือสร้าง provider
  void setUserId(String id) {
    userId = id;
    notifyListeners();
  }

  String _cacheKey(String brand, String model, String year) =>
      '${brand.trim()}|${model.trim()}|${year.trim()}';

  /// ดึงโปรไฟล์สเปคและตารางซ่อมบำรุงจาก `motodata/{brand}/models/{model}/years/{year}` พร้อม Cache ในหน่วยความจำ
  Future<MotoMaintenanceProfile> fetchProfileFor({
    required String brand,
    required String model,
    required String year,
    bool forceRefresh = false,
  }) async {
    final b = brand.trim();
    final m = model.trim();
    final y = year.trim();
    if (b.isEmpty || m.isEmpty || y.isEmpty) {
      return const MotoMaintenanceProfile(specs: null, parts: []);
    }

    final key = _cacheKey(b, m, y);
    if (!forceRefresh && _profileCache.containsKey(key)) {
      return _profileCache[key]!;
    }

    try {
      final snap = await FirebaseFirestore.instance
          .collection('motodata')
          .doc(b)
          .collection('models')
          .doc(m)
          .collection('years')
          .doc(y)
          .get();

      final profile = MotoMaintenanceProfile.fromYearDoc(snap.data());
      _profileCache[key] = profile;
      return profile;
    } catch (e) {
      debugPrint('Error fetching MotoMaintenanceProfile ($key): $e');
      return const MotoMaintenanceProfile(specs: null, parts: []);
    }
  }

  Future<MotoMaintenanceProfile> fetchProfileForMotoMap(
    Map<String, dynamic>? moto,
  ) async {
    if (moto == null || moto.isEmpty) {
      return const MotoMaintenanceProfile(specs: null, parts: []);
    }
    return fetchProfileFor(
      brand: (moto['brand'] ?? '').toString(),
      model: (moto['model'] ?? '').toString(),
      year: (moto['year'] ?? '').toString(),
    );
  }

  Future<void> _refreshSelectedMotoProfile() async {
    final current = selectedMoto;
    if (current == null || current.isEmpty) {
      _selectedMotoProfile = null;
      _isLoadingProfile = false;
      notifyListeners();
      return;
    }

    final targetId = current['id'];
    _isLoadingProfile = true;
    notifyListeners();

    final profile = await fetchProfileForMotoMap(current);
    // ป้องกัน race condition กรณีผู้ใช้สลับคันระหว่างโหลด
    if (selectedMoto?['id'] == targetId) {
      _selectedMotoProfile = profile;
      _isLoadingProfile = false;
      notifyListeners();
    }
  }

  Future<void> selectMoto(Map<String, dynamic> moto) async {
    setMoto(moto);
  }

  // โหลดข้อมูลรถจาก Firestore
  Future<void> loadMotosFromFirestore({String? uid}) async {
    final effectiveUid = uid ?? userId;
    if (effectiveUid == null || effectiveUid.isEmpty) return;
    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(effectiveUid)
        .collection('motos')
        .get();
    _motoList = snapshot.docs
        .map((doc) => {...doc.data(), 'id': doc.id})
        .toList();

    if (selectedMoto != null) {
      final selId = selectedMoto!['id'];
      final idx = _motoList.indexWhere((m) => m['id'] == selId);
      if (idx != -1) {
        selectedMoto = Map<String, dynamic>.from(_motoList[idx]);
      } else {
        selectedMoto = _motoList.isNotEmpty
            ? Map<String, dynamic>.from(_motoList.first)
            : null;
      }
    } else if (_motoList.isNotEmpty) {
      selectedMoto = Map<String, dynamic>.from(_motoList.first);
    }

    notifyListeners();
    await _refreshSelectedMotoProfile();
  }

  void setMoto(Map<String, dynamic>? moto) {
    if (moto == null || moto.isEmpty) {
      selectedMoto = null;
      _selectedMotoProfile = null;
      _isLoadingProfile = false;
      notifyListeners();
      return;
    }

    // ป้องกันกรณีโค้ดส่วนอื่นส่ง Map ที่ไม่ใช่ข้อมูลรถ (เช่น Event) เข้ามาทับ selectedMoto
    if (!moto.containsKey('brand') && !moto.containsKey('model')) {
      debugPrint('Ignored invalid moto map in MotoProvider.setMoto: $moto');
      return;
    }

    final copied = Map<String, dynamic>.from(moto);
    final prevId = selectedMoto?['id'];
    final prevBrand = selectedMoto?['brand'];
    final prevModel = selectedMoto?['model'];
    final prevYear = selectedMoto?['year'];

    selectedMoto = copied;

    final id = copied['id'];
    if (id != null) {
      final idx = _motoList.indexWhere((m) => m['id'] == id);
      if (idx != -1) {
        _motoList[idx] = copied;
      } else {
        _motoList.add(copied);
      }
    }

    // ถ้าเปลี่ยนคันหรือเปลี่ยนรุ่น/ปี ให้ล้างโปรไฟล์คันเก่าทันทีไม่ให้สเปคคันเก่าค้างข้ามคัน
    if (prevId != id ||
        prevBrand != copied['brand'] ||
        prevModel != copied['model'] ||
        prevYear != copied['year']) {
      _selectedMotoProfile = null;
    }

    notifyListeners();
    _refreshSelectedMotoProfile();
  }

  /// อัปเดตเลขไมล์ของรถคันที่เลือกแบบทันทีในหน่วยความจำ เพื่อให้ AppBar และหน้าแรกแสดงเลขไมล์ใหม่ทันที
  void updateSelectedMotoDistance(int newDistance, {String? motoId}) {
    if (selectedMoto != null) {
      final selId = selectedMoto!['id']?.toString();
      if (motoId == null || motoId.isEmpty || selId == motoId) {
        selectedMoto = {
          ...selectedMoto!,
          'distance': newDistance,
        };
      }
    }
    if (motoId != null && motoId.isNotEmpty) {
      final idx = _motoList.indexWhere((m) => m['id'] == motoId);
      if (idx != -1) {
        _motoList[idx] = {
          ..._motoList[idx],
          'distance': newDistance,
        };
      }
    }
    notifyListeners();
  }
}
