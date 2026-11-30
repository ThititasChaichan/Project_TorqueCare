import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// สถานีบริการน้ำมันหลักในประเทศไทย
enum ThaiFuelStation { ptt, bangchak, shell, pt, caltex }

extension ThaiFuelStationX on ThaiFuelStation {
  String get labelTh {
    switch (this) {
      case ThaiFuelStation.ptt:
        return 'ปตท. (OR)';
      case ThaiFuelStation.bangchak:
        return 'บางจาก';
      case ThaiFuelStation.shell:
        return 'เชลล์';
      case ThaiFuelStation.pt:
        return 'พีที (PT)';
      case ThaiFuelStation.caltex:
        return 'คาลเท็กซ์';
    }
  }

  Color get brandColor {
    switch (this) {
      case ThaiFuelStation.ptt:
        return const Color(0xFF0284C7);
      case ThaiFuelStation.bangchak:
        return const Color(0xFF16A34A);
      case ThaiFuelStation.shell:
        return const Color(0xFFD97706);
      case ThaiFuelStation.pt:
        return const Color(0xFF15803D);
      case ThaiFuelStation.caltex:
        return const Color(0xFFDC2626);
    }
  }

  static ThaiFuelStation fromName(String? raw) {
    if (raw == null || raw.isEmpty) return ThaiFuelStation.ptt;
    return ThaiFuelStation.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => ThaiFuelStation.ptt,
    );
  }
}

/// ข้อมูลราคาน้ำมันแบบ Real-time ของแต่ละปั๊มแยกตามชนิดเชื้อเพลิง
class ThaiOilPriceSnapshot {
  final String dateLabel;
  final DateTime fetchedAt;
  final bool isFromCache;

  /// `prices[stationName][fuelType]` -> ราคาบาท/ลิตร
  final Map<String, Map<String, double>> prices;

  /// ส่วนต่างราคาพรุ่งนี้ (เฉพาะบางจากที่มีประกาศล่วงหน้าเวลาเย็น เช่น -0.40 หรือ +0.30)
  final Map<String, double> tomorrowDiffByFuelType;

  const ThaiOilPriceSnapshot({
    required this.dateLabel,
    required this.fetchedAt,
    required this.prices,
    this.tomorrowDiffByFuelType = const {},
    this.isFromCache = false,
  });

  double? priceFor(ThaiFuelStation station, String fuelType) {
    final stationMap = prices[station.name];
    final direct = stationMap?[fuelType];
    if (direct != null && direct > 0) return direct;

    // หากปั๊มที่เลือกไม่มีจำหน่ายชนิดนั้น (เช่น บางจากไม่มีเบนซิน 95 เพียว) ให้ใช้อ้างอิงจาก ปตท. หรือบางจาก
    final pttFallback = prices[ThaiFuelStation.ptt.name]?[fuelType];
    if (pttFallback != null && pttFallback > 0) return pttFallback;

    final bcpFallback = prices[ThaiFuelStation.bangchak.name]?[fuelType];
    if (bcpFallback != null && bcpFallback > 0) return bcpFallback;
    return null;
  }

  Map<String, dynamic> toJson() => {
    'dateLabel': dateLabel,
    'fetchedAt': fetchedAt.toIso8601String(),
    'prices': prices,
    'tomorrowDiffByFuelType': tomorrowDiffByFuelType,
  };

  factory ThaiOilPriceSnapshot.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    final rawPrices = json['prices'] as Map<String, dynamic>? ?? {};
    final parsedPrices = <String, Map<String, double>>{};
    rawPrices.forEach((stKey, val) {
      if (val is Map) {
        final inner = <String, double>{};
        val.forEach((fKey, pVal) {
          if (pVal is num && pVal > 0) {
            inner[fKey.toString()] = pVal.toDouble();
          }
        });
        parsedPrices[stKey] = inner;
      }
    });

    final rawDiff = json['tomorrowDiffByFuelType'] as Map<String, dynamic>? ?? {};
    final parsedDiff = <String, double>{};
    rawDiff.forEach((k, v) {
      if (v is num) parsedDiff[k] = v.toDouble();
    });

    return ThaiOilPriceSnapshot(
      dateLabel: (json['dateLabel'] ?? '').toString(),
      fetchedAt:
          DateTime.tryParse((json['fetchedAt'] ?? '').toString()) ??
          DateTime.now(),
      prices: parsedPrices,
      tomorrowDiffByFuelType: parsedDiff,
      isFromCache: isFromCache,
    );
  }
}

/// เซอร์วิสดึงราคาน้ำมันขายปลีกประเทศไทยแบบ Real-time (Dual-API + Offline Cache)
class ThaiOilPriceService {
  static const String _multiStationUrl =
      'https://api.chnwt.dev/thai-oil-api/latest';
  static const String _bangchakDirectUrl =
      'https://oil-price.bangchak.co.th/ApiOilPrice2/th';

  static const String _cacheKeySnapshot = 'cached_thai_oil_prices_v1';
  static const String _prefStationKey = 'preferred_fuel_station_v1';
  static const String _prefFuelTypeKey = 'preferred_fuel_type_v1';

  static ThaiOilPriceSnapshot? _memoryCache;

  /// โหลดค่าปั๊มและชนิดน้ำมันที่ผู้ใช้เลือกใช้ล่าสุด
  static Future<(ThaiFuelStation, String?)> loadUserPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final station = ThaiFuelStationX.fromName(prefs.getString(_prefStationKey));
      final fuel = prefs.getString(_prefFuelTypeKey);
      return (station, fuel);
    } catch (_) {
      return (ThaiFuelStation.ptt, null);
    }
  }

  /// บันทึกค่าปั๊มและชนิดน้ำมันที่ผู้ใช้เลือกไว้ใช้ครั้งถัดไป
  static Future<void> saveUserPreferences({
    required ThaiFuelStation station,
    required String fuelType,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefStationKey, station.name);
      await prefs.setString(_prefFuelTypeKey, fuelType);
    } catch (_) {}
  }

  /// ดึงราคาน้ำมันล่าสุด (หากเพิ่งดึงภายใน 30 นาที จะคืนจาก Memory Cache ทันที)
  static Future<ThaiOilPriceSnapshot?> fetchLatestPrices({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _memoryCache != null) {
      final age = DateTime.now().difference(_memoryCache!.fetchedAt);
      if (age.inMinutes < 30 && !_memoryCache!.isFromCache) {
        return _memoryCache;
      }
    }

    final Map<String, Map<String, double>> stationPrices = {
      for (final st in ThaiFuelStation.values) st.name: <String, double>{},
    };
    final Map<String, double> tomorrowDiffs = {};
    String dateLabel = '';

    // ยิงดึงทั้ง 2 แหล่งพร้อมกันเพื่อความเร็วและมีตัวสำรองเสมอ
    final results = await Future.wait([
      _fetchChnwtStations(),
      _fetchBangchakDirect(),
    ]);

    final chnwtData = results[0];
    final bcpData = results[1];

    // 1. ประมวลผลข้อมูลจาก Multi-Station API (PTT, Shell, PT, Caltex)
    if (chnwtData != null) {
      final response = chnwtData['response'];
      if (response is Map<String, dynamic>) {
        dateLabel = (response['date'] ?? '').toString().trim();
        final stations = response['stations'];
        if (stations is Map<String, dynamic>) {
          _extractChnwtStation(
            stations['ptt'],
            stationPrices[ThaiFuelStation.ptt.name]!,
            premiumKey: 'superpower_gasohol_95',
          );
          _extractChnwtStation(
            stations['shell'],
            stationPrices[ThaiFuelStation.shell.name]!,
            premiumKey: 'vpower_gasohol_95',
          );
          _extractChnwtStation(
            stations['pt'],
            stationPrices[ThaiFuelStation.pt.name]!,
          );
          _extractChnwtStation(
            stations['caltex'],
            stationPrices[ThaiFuelStation.caltex.name]!,
          );
        }
      }
    }

    // 2. ประมวลผลข้อมูลตรงจาก Bangchak Official API (แม่นยำและมีแจ้งเตือนราคาพรุ่งนี้)
    if (bcpData != null) {
      if (dateLabel.isEmpty) {
        dateLabel = (bcpData['OilDateNow'] ?? '').toString().trim();
      }
      final rawOilList = bcpData['OilList'];
      List<dynamic> oilItems = const [];
      if (rawOilList is String && rawOilList.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawOilList);
          if (decoded is List) oilItems = decoded;
        } catch (_) {}
      } else if (rawOilList is List) {
        oilItems = rawOilList;
      }

      final bcpMap = stationPrices[ThaiFuelStation.bangchak.name]!;
      for (final item in oilItems) {
        if (item is! Map) continue;
        final name = (item['OilName'] ?? '').toString();
        final todayPrice = (item['PriceToday'] as num?)?.toDouble();
        final diffTomorrow = (item['PriceDifTomorrow'] as num?)?.toDouble();
        if (todayPrice == null || todayPrice <= 0) continue;

        String? mappedFuel;
        if (name.contains('95') &&
            !name.contains('พรีเมียม') &&
            !name.contains('97') &&
            !name.contains('98')) {
          mappedFuel = 'แก๊สโซฮอล์ 95';
        } else if (name.contains('91')) {
          mappedFuel = 'แก๊สโซฮอล์ 91';
        } else if (name.contains('E20')) {
          mappedFuel = 'E20';
        } else if (name.contains('พรีเมียม') &&
            (name.contains('95') ||
                name.contains('97') ||
                name.contains('98') ||
                name.contains('แก๊สโซฮอล์'))) {
          mappedFuel = 'พรีเมียม 95';
        }

        if (mappedFuel != null) {
          bcpMap[mappedFuel] = todayPrice;
          if (diffTomorrow != null && diffTomorrow != 0) {
            tomorrowDiffs[mappedFuel] = diffTomorrow;
          }
        }
      }

      // หาก Multi-Station API ล่ม ให้ใช้ราคาบางจากเป็นฐานสำรองให้ปั๊มมาตรฐานทันที
      if (stationPrices[ThaiFuelStation.ptt.name]!.isEmpty && bcpMap.isNotEmpty) {
        stationPrices[ThaiFuelStation.ptt.name]!.addAll(bcpMap);
      }
    }

    final bool hasAnyLivePrice = stationPrices.values.any((m) => m.isNotEmpty);
    if (hasAnyLivePrice) {
      final snapshot = ThaiOilPriceSnapshot(
        dateLabel: dateLabel.isNotEmpty ? dateLabel : 'วันนี้',
        fetchedAt: DateTime.now(),
        prices: stationPrices,
        tomorrowDiffByFuelType: tomorrowDiffs,
        isFromCache: false,
      );
      _memoryCache = snapshot;
      _saveSnapshotToDisk(snapshot);
      return snapshot;
    }

    // 3. กรณีออฟไลน์ไม่มีสัญญาณอินเทอร์เน็ต ดึงจากแคชล่าสุดในเครื่อง
    return _loadSnapshotFromDisk();
  }

  static void _extractChnwtStation(
    dynamic stationJson,
    Map<String, double> target, {
    String? premiumKey,
  }) {
    if (stationJson is! Map) return;
    double? readPrice(String key) {
      final node = stationJson[key];
      if (node is Map) {
        final raw = (node['price'] ?? '').toString().trim();
        final v = double.tryParse(raw);
        return (v != null && v > 0) ? v : null;
      }
      return null;
    }

    final g95 = readPrice('gasohol_95');
    final g91 = readPrice('gasohol_91');
    final e20 = readPrice('gasohol_e20');
    final ben95 = readPrice('gasoline_95');
    final prem = premiumKey != null
        ? readPrice(premiumKey)
        : readPrice('premium_gasohol_95');

    if (g95 != null) target['แก๊สโซฮอล์ 95'] = g95;
    if (g91 != null) target['แก๊สโซฮอล์ 91'] = g91;
    if (e20 != null) target['E20'] = e20;
    if (ben95 != null) target['เบนซิน 95'] = ben95;
    if (prem != null) target['พรีเมียม 95'] = prem;
  }

  static Future<Map<String, dynamic>?> _fetchChnwtStations() async {
    try {
      final res = await http
          .get(Uri.parse(_multiStationUrl))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (e) {
      debugPrint('Info: Multi-station oil API unavailable ($e)');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _fetchBangchakDirect() async {
    try {
      final obj = await http
          .get(Uri.parse(_bangchakDirectUrl))
          .timeout(const Duration(seconds: 5));
      if (obj.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(obj.bodyBytes));
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          return Map<String, dynamic>.from(decoded.first as Map);
        }
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (e) {
      debugPrint('Info: Bangchak oil API unavailable ($e)');
    }
    return null;
  }

  static Future<void> _saveSnapshotToDisk(ThaiOilPriceSnapshot snap) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKeySnapshot, jsonEncode(snap.toJson()));
    } catch (_) {}
  }

  static Future<ThaiOilPriceSnapshot?> _loadSnapshotFromDisk() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKeySnapshot);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final snap = ThaiOilPriceSnapshot.fromJson(decoded, isFromCache: true);
        _memoryCache = snap;
        return snap;
      }
    } catch (_) {}
    return null;
  }
}
