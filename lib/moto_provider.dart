import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bigbike_catalog_data.dart';
import 'motorcycle_catalog_model.dart';

class MotoProvider extends ChangeNotifier {
  int _lastIndex = 0;
  int get lastIndex => _lastIndex;

  int _dataVersion = 0;
  int get dataVersion => _dataVersion;

  void setIndex(int index) {
    if (_lastIndex == index) return;
    _lastIndex = index;
  }

  /// แจ้งทุกแท็บว่ามีการเพิ่ม/แก้ไขข้อมูล (เช่น เติมน้ำมัน, ติ๊กเช็คระยะ, เพิ่มแจ้งเตือน) เพื่อซิงก์เงียบๆ พื้นหลัง
  void notifyDataChanged() {
    _dataVersion++;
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

  /// ล้างข้อมูลรถในหน่วยความจำเมื่อออกจากระบบหรือสลับบัญชี เพื่อป้องกันข้อมูลข้ามบัญชี
  void resetSession() {
    _motoList = [];
    selectedMoto = null;
    _selectedMotoProfile = null;
    _isLoadingProfile = false;
    userId = null;
    _lastIndex = 0;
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

      if (snap.exists && snap.data() != null) {
        final profile = MotoMaintenanceProfile.fromYearDoc(snap.data());
        _profileCache[key] = profile;
        return profile;
      }

      final builtIn = BuiltInBigBikeCatalog.findProfile(
        brand: b,
        model: m,
        year: y,
      );
      if (builtIn != null) {
        _profileCache[key] = builtIn;
        return builtIn;
      }

      const empty = MotoMaintenanceProfile(specs: null, parts: []);
      _profileCache[key] = empty;
      return empty;
    } catch (e) {
      debugPrint('Error fetching MotoMaintenanceProfile ($key): $e');
      final builtIn = BuiltInBigBikeCatalog.findProfile(
        brand: b,
        model: m,
        year: y,
      );
      if (builtIn != null) return builtIn;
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
      if (_selectedMotoProfile != null || _isLoadingProfile) {
        _selectedMotoProfile = null;
        _isLoadingProfile = false;
        notifyListeners();
      }
      return;
    }

    final b = (current['brand'] ?? '').toString().trim();
    final m = (current['model'] ?? '').toString().trim();
    final y = (current['year'] ?? '').toString().trim();
    final key = _cacheKey(b, m, y);

    // ถ้ามีใน Memory Cache อยู่แล้ว อัปเดตทันทีโดยไม่ต้อง notifyListeners ซ้ำหลายรอบ
    if (_profileCache.containsKey(key)) {
      _selectedMotoProfile = _profileCache[key];
      _isLoadingProfile = false;
      notifyListeners();
      return;
    }

    final targetId = current['id'];
    _isLoadingProfile = true;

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

  static String _lastMotoPrefKey(String uid) => 'last_selected_moto_id_$uid';

  Future<void> _persistSelectedMotoId(String? motoId, {String? uid}) async {
    final effectiveUid =
        uid ?? userId ?? FirebaseAuth.instance.currentUser?.uid;
    if (effectiveUid == null || effectiveUid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _lastMotoPrefKey(effectiveUid);
      if (motoId == null || motoId.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, motoId);
      }
    } catch (_) {}
  }

  // โหลดข้อมูลรถจาก Firestore พร้อมกู้คืนรถคันที่เลือกล่าสุดให้อัตโนมัติ
  Future<void> loadMotosFromFirestore({String? uid}) async {
    final effectiveUid =
        uid ?? userId ?? FirebaseAuth.instance.currentUser?.uid;
    if (effectiveUid == null || effectiveUid.isEmpty) return;
    userId = effectiveUid;

    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(effectiveUid)
        .collection('motos')
        .get();
    _motoList = snapshot.docs
        .map((doc) => {...doc.data(), 'id': doc.id})
        .toList();

    String? preferredId = selectedMoto?['id']?.toString();
    if (preferredId == null || preferredId.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        preferredId = prefs.getString(_lastMotoPrefKey(effectiveUid));
      } catch (_) {}
    }

    if (preferredId != null && preferredId.isNotEmpty) {
      final idx = _motoList.indexWhere((m) => m['id'] == preferredId);
      if (idx != -1) {
        selectedMoto = Map<String, dynamic>.from(_motoList[idx]);
      } else {
        selectedMoto = _motoList.isNotEmpty
            ? Map<String, dynamic>.from(_motoList.first)
            : null;
      }
    } else {
      selectedMoto = _motoList.isNotEmpty
          ? Map<String, dynamic>.from(_motoList.first)
          : null;
    }

    if (selectedMoto != null) {
      _persistSelectedMotoId(
        selectedMoto!['id']?.toString(),
        uid: effectiveUid,
      );
    }

    notifyListeners();
    await _refreshSelectedMotoProfile();
  }

  void setMoto(Map<String, dynamic>? moto) {
    if (moto == null || moto.isEmpty) {
      selectedMoto = null;
      _selectedMotoProfile = null;
      _isLoadingProfile = false;
      _persistSelectedMotoId(null);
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
      _persistSelectedMotoId(id.toString());
      final idx = _motoList.indexWhere((m) => m['id'] == id);
      if (idx != -1) {
        _motoList[idx] = copied;
      } else {
        _motoList.add(copied);
      }
    }

    final b = (copied['brand'] ?? '').toString().trim();
    final m = (copied['model'] ?? '').toString().trim();
    final y = (copied['year'] ?? '').toString().trim();
    final cachedProfile = _profileCache[_cacheKey(b, m, y)];

    if (cachedProfile != null) {
      _selectedMotoProfile = cachedProfile;
      _isLoadingProfile = false;
      notifyListeners();
      return;
    }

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
  void updateSelectedMotoDistance(
    int newDistance, {
    String? motoId,
    Timestamp? loggedAt,
  }) {
    Map<String, dynamic> applyUpdate(Map<String, dynamic> src) {
      final existingLogs = src['mileageLogs'] is List
          ? List<dynamic>.from(src['mileageLogs'] as List)
          : <dynamic>[];
      if (loggedAt != null) {
        existingLogs.add({
          'km': newDistance,
          'at': loggedAt,
          'label': 'อัปเดตเลขไมล์',
        });
      }
      return {
        ...src,
        'distance': newDistance,
        if (loggedAt != null) 'updatedAt': loggedAt,
        if (loggedAt != null) 'mileageLogs': existingLogs,
      };
    }

    if (selectedMoto != null) {
      final selId = selectedMoto!['id']?.toString();
      if (motoId == null || motoId.isEmpty || selId == motoId) {
        selectedMoto = applyUpdate(selectedMoto!);
      }
    }
    if (motoId != null && motoId.isNotEmpty) {
      final idx = _motoList.indexWhere((m) => m['id'] == motoId);
      if (idx != -1) {
        _motoList[idx] = applyUpdate(_motoList[idx]);
      }
    }
    _dataVersion++;
    notifyListeners();
  }
}
