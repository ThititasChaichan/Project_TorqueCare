import 'package:flutter/material.dart';

/// รายชื่อ 77 จังหวัดของประเทศไทย (วางกรุงเทพมหานครไว้ลำดับแรกเพื่อความสะดวก ตามด้วย ก-ฮ ครบ 77 จังหวัด)
const List<String> kThaiProvinces = [
  'กรุงเทพมหานคร',
  'กระบี่',
  'กาญจนบุรี',
  'กาฬสินธุ์',
  'กำแพงเพชร',
  'ขอนแก่น',
  'จันทบุรี',
  'ฉะเชิงเทรา',
  'ชลบุรี',
  'ชัยนาท',
  'ชัยภูมิ',
  'ชุมพร',
  'เชียงราย',
  'เชียงใหม่',
  'ตรัง',
  'ตราด',
  'ตาก',
  'นครนายก',
  'นครปฐม',
  'นครพนม',
  'นครราชสีมา',
  'นครศรีธรรมราช',
  'นครสวรรค์',
  'นนทบุรี',
  'นราธิวาส',
  'น่าน',
  'บึงกาฬ',
  'บุรีรัมย์',
  'ปทุมธานี',
  'ประจวบคีรีขันธ์',
  'ปราจีนบุรี',
  'ปัตตานี',
  'พระนครศรีอยุธยา',
  'พะเยา',
  'พังงา',
  'พัทลุง',
  'พิจิตร',
  'พิษณุโลก',
  'เพชรบุรี',
  'เพชรบูรณ์',
  'แพร่',
  'ภูเก็ต',
  'มหาสารคาม',
  'มุกดาหาร',
  'แม่ฮ่องสอน',
  'ยโสธร',
  'ยะลา',
  'ร้อยเอ็ด',
  'ระนอง',
  'ระยอง',
  'ราชบุรี',
  'ลพบุรี',
  'ลำปาง',
  'ลำพูน',
  'เลย',
  'ศรีสะเกษ',
  'สกลนคร',
  'สงขลา',
  'สตูล',
  'สมุทรปราการ',
  'สมุทรสงคราม',
  'สมุทรสาคร',
  'สระแก้ว',
  'สระบุรี',
  'สิงห์บุรี',
  'สุโขทัย',
  'สุพรรณบุรี',
  'สุราษฎร์ธานี',
  'สุรินทร์',
  'หนองคาย',
  'หนองบัวลำภู',
  'อ่างทอง',
  'อำนาจเจริญ',
  'อุดรธานี',
  'อุตรดิตถ์',
  'อุทัยธานี',
  'อุบลราชธานี',
];

/// คำค้นชื่อย่อ/ชื่อคุ้นเคยที่คนไทยมักพิมพ์ค้นหาจังหวัด
const Map<String, String> _kProvinceAliases = {
  'กทม': 'กรุงเทพมหานคร',
  'กทม.': 'กรุงเทพมหานคร',
  'bkk': 'กรุงเทพมหานคร',
  'โคราช': 'นครราชสีมา',
  'อยุธยา': 'พระนครศรีอยุธยา',
  'แปดริ้ว': 'ฉะเชิงเทรา',
  'สารคาม': 'มหาสารคาม',
  'ปากน้ำ': 'สมุทรปราการ',
  'มหาชัย': 'สมุทรสาคร',
  'แม่กลอง': 'สมุทรสงคราม',
  'เมืองคอน': 'นครศรีธรรมราช',
  'หาดใหญ่': 'สงขลา',
  'พัทยา': 'ชลบุรี',
};

/// รวมเลขทะเบียนและจังหวัดสำหรับแสดงผลอย่างสวยงาม
String formatPlateWithProvince(dynamic plate, dynamic plateProvince) {
  final p = (plate ?? '').toString().trim();
  final prov = (plateProvince ?? '').toString().trim();
  if (p.isEmpty && prov.isEmpty) return '-';
  if (prov.isEmpty) return p;
  if (p.isEmpty) return prov;
  if (p.contains(prov)) return p;
  return '$p $prov';
}

/// โมเดลแยกส่วนป้ายทะเบียนรถจักรยานยนต์ไทย 3 บรรทัด (หมวดอักษร / จังหวัด / เลขทะเบียน)
class ThaiPlateParts {
  final String topPrefix;
  final String province;
  final String bottomNumber;

  const ThaiPlateParts({
    required this.topPrefix,
    required this.province,
    required this.bottomNumber,
  });

  static ThaiPlateParts parse(dynamic rawPlate, dynamic rawProvince) {
    String cleanPlate = (rawPlate ?? '').toString().trim();
    String cleanProv = (rawProvince ?? '').toString().trim();

    // กรณีข้อมูลเก่ารวมจังหวัดไว้ท้ายเลขทะเบียน ให้ดึงจังหวัดออกมาอัตโนมัติ
    if (cleanProv.isEmpty && cleanPlate.isNotEmpty) {
      final sortedProvinces = List<String>.from(kThaiProvinces)
        ..sort((a, b) => b.length.compareTo(a.length));
      for (final prov in sortedProvinces) {
        if (cleanPlate.endsWith(prov) && cleanPlate.length > prov.length) {
          cleanProv = prov;
          cleanPlate = cleanPlate
              .substring(0, cleanPlate.length - prov.length)
              .trim();
          break;
        }
      }
      if (cleanProv.isEmpty) {
        for (final entry in _kProvinceAliases.entries) {
          if (cleanPlate.toLowerCase().endsWith(' ${entry.key}')) {
            cleanProv = entry.value;
            cleanPlate = cleanPlate
                .substring(0, cleanPlate.length - entry.key.length - 1)
                .trim();
            break;
          }
        }
      }
    } else if (cleanProv.isNotEmpty && cleanPlate.endsWith(cleanProv)) {
      if (cleanPlate.length > cleanProv.length) {
        cleanPlate = cleanPlate
            .substring(0, cleanPlate.length - cleanProv.length)
            .trim();
      }
    }

    final resolvedProvince = cleanProv.isNotEmpty
        ? cleanProv
        : 'ไม่ระบุจังหวัด';

    if (cleanPlate.isEmpty) {
      return ThaiPlateParts(
        topPrefix: '-',
        province: resolvedProvince,
        bottomNumber: '-',
      );
    }

    // แปลงเลขไทย (๐-๙) เป็นเลขอารบิก (0-9) ก่อนแยกหมวดอักษรและหมายเลขทะเบียน
    const thaiDigits = '๐๑๒๓๔๕๖๗๘๙';
    for (int i = 0; i < thaiDigits.length; i++) {
      cleanPlate = cleanPlate.replaceAll(thaiDigits[i], i.toString());
    }

    // 1. รูปแบบมาตรฐานไทย รองรับเว้นวรรคในหมวดอักษร เช่น "1 กข 1234", "1กข 1234", "ก ข 999", "2ขฬ-85"
    final standardMatch = RegExp(
      r'^([0-9]?\s*[^\d\s\-–/]+(?:\s+[^\d\s\-–/]+)*)[\s\-–/]*([0-9]+)$',
    ).firstMatch(cleanPlate);
    if (standardMatch != null) {
      final prefix = standardMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      final number = standardMatch.group(2)!.trim();
      return ThaiPlateParts(
        topPrefix: prefix.isNotEmpty ? prefix : '-',
        province: resolvedProvince,
        bottomNumber: number,
      );
    }

    // 2. กรณีพิมพ์เลขทะเบียนขึ้นก่อนแล้วตามด้วยหมวดอักษร เช่น "1234 1กข" หรือ "999 กข"
    final reversedMatch = RegExp(
      r'^([0-9]{2,})[\s\-–/]+([0-9]?\s*[^\d\s\-–/]+(?:\s+[^\d\s\-–/]+)*)$',
    ).firstMatch(cleanPlate);
    if (reversedMatch != null) {
      final number = reversedMatch.group(1)!.trim();
      final prefix = reversedMatch.group(2)!.replaceAll(RegExp(r'\s+'), '');
      return ThaiPlateParts(
        topPrefix: prefix.isNotEmpty ? prefix : '-',
        province: resolvedProvince,
        bottomNumber: number,
      );
    }

    // 3. กรณีทั่วไปที่มีตัวเลขต่อท้ายเสมอ: ดึงเฉพาะชุดตัวเลขท้ายสุดเป็นบรรทัดล่างล้วนๆ ไม่มีตัวอักษรปน
    final trailingDigits = RegExp(
      r'^(.*?)[\s\-–/]*([0-9]+)$',
    ).firstMatch(cleanPlate);
    if (trailingDigits != null) {
      final rawPrefix = trailingDigits
          .group(1)!
          .replaceAll(RegExp(r'[\s\-–/]+'), '');
      final number = trailingDigits.group(2)!.trim();
      return ThaiPlateParts(
        topPrefix: rawPrefix.isNotEmpty ? rawPrefix : '-',
        province: resolvedProvince,
        bottomNumber: number,
      );
    }

    // 4. กรณีมีเฉพาะตัวเลขล้วน หรือมีตัวเลขนำหน้าตัวอักษรติดกัน เช่น "999กข"
    final leadingDigits = RegExp(
      r'^([0-9]{2,})[\s\-–/]*(.+)$',
    ).firstMatch(cleanPlate);
    if (leadingDigits != null) {
      final number = leadingDigits.group(1)!.trim();
      final rawPrefix = leadingDigits
          .group(2)!
          .replaceAll(RegExp(r'[\s\-–/]+'), '');
      return ThaiPlateParts(
        topPrefix: rawPrefix.isNotEmpty ? rawPrefix : '-',
        province: resolvedProvince,
        bottomNumber: number,
      );
    }

    if (RegExp(r'^[0-9]+$').hasMatch(cleanPlate)) {
      return ThaiPlateParts(
        topPrefix: '-',
        province: resolvedProvince,
        bottomNumber: cleanPlate,
      );
    }

    return ThaiPlateParts(
      topPrefix: cleanPlate,
      province: resolvedProvince,
      bottomNumber: '-',
    );
  }
}

/// วิดเจ็ตจำลองป้ายทะเบียนรถจักรยานยนต์ไทยของจริง (3 บรรทัด ขอบดำหนา พร้อมหมุดยึดมุมบน)
class ThaiMotoLicensePlate extends StatelessWidget {
  final dynamic plate;
  final dynamic province;
  final bool compact;

  const ThaiMotoLicensePlate({
    super.key,
    required this.plate,
    required this.province,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final parts = ThaiPlateParts.parse(plate, province);
    final double outerPad = compact ? 2.0 : 2.5;
    final double borderWidth = compact ? 2.0 : 2.5;
    final double radius = compact ? 9.0 : 11.0;

    return Container(
      padding: EdgeInsets.all(outerPad),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius + 2),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 5 : 7,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: const Color(0xFF111827),
            width: borderWidth,
          ),
        ),
        child: Stack(
          children: [
            // หมุดน็อตยึดป้ายซ้าย-ขวาด้านบนเลียนแบบป้ายทะเบียนจริง
            Positioned(top: 1, left: 0, child: _buildBoltDot(compact)),
            Positioned(top: 1, right: 0, child: _buildBoltDot(compact)),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      parts.topPrefix,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 13.5 : 16.5,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF0F172A),
                        letterSpacing: 0.8,
                        height: 1.12,
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 1.5 : 2.5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        parts.province,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: compact ? 9.8 : 11.2,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1E293B),
                          height: 1.18,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 1.5 : 2.5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      parts.bottomNumber,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 15.0 : 19.0,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF0F172A),
                        letterSpacing: 1.4,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBoltDot(bool compact) {
    final double d = compact ? 4.2 : 5.2;
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        color: const Color(0xFFE2E8F0),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF64748B), width: 0.8),
      ),
    );
  }
}

/// ช่องเลือกจังหวัดแบบพิมพ์ค้นหาได้ (Searchable Dropdown) รองรับ Form Validation
class ThaiProvinceDropdownField extends StatefulWidget {
  final String? initialProvince;
  final ValueChanged<String?> onChanged;
  final bool isRequired;
  final String labelText;

  const ThaiProvinceDropdownField({
    super.key,
    this.initialProvince,
    required this.onChanged,
    this.isRequired = true,
    this.labelText = 'จังหวัดป้ายทะเบียน (พิมพ์ค้นหาได้)',
  });

  @override
  State<ThaiProvinceDropdownField> createState() =>
      _ThaiProvinceDropdownFieldState();
}

class _ThaiProvinceDropdownFieldState extends State<ThaiProvinceDropdownField> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialProvince ?? '');
  }

  @override
  void didUpdateWidget(covariant ThaiProvinceDropdownField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialProvince != oldWidget.initialProvince &&
        widget.initialProvince != _controller.text) {
      _controller.text = widget.initialProvince ?? '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Iterable<String> _filterProvinces(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return kThaiProvinces;

    final matched = <String>{};
    for (final entry in _kProvinceAliases.entries) {
      if (entry.key.contains(q)) {
        matched.add(entry.value);
      }
    }
    for (final prov in kThaiProvinces) {
      if (prov.toLowerCase().contains(q)) {
        matched.add(prov);
      }
    }
    return matched;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return RawAutocomplete<String>(
          textEditingController: _controller,
          focusNode: _focusNode,
          optionsBuilder: (TextEditingValue textEditingValue) {
            return _filterProvinces(textEditingValue.text);
          },
          onSelected: (String selection) {
            _controller.text = selection;
            widget.onChanged(selection);
            _focusNode.unfocus();
            setState(() {});
          },
          fieldViewBuilder:
              (
                BuildContext context,
                TextEditingController fieldController,
                FocusNode fieldFocusNode,
                VoidCallback onFieldSubmitted,
              ) {
                return TextFormField(
                  controller: fieldController,
                  focusNode: fieldFocusNode,
                  decoration: InputDecoration(
                    labelText: widget.labelText,
                    hintText:
                        'แตะเลือก หรือพิมพ์ชื่อจังหวัด เช่น เชียงใหม่, กทม',
                    prefixIcon: const Icon(
                      Icons.location_on_outlined,
                      size: 20,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (fieldController.text.isNotEmpty)
                          IconButton(
                            tooltip: 'ล้างค่า',
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              fieldController.clear();
                              widget.onChanged(null);
                              if (!fieldFocusNode.hasFocus) {
                                fieldFocusNode.requestFocus();
                              }
                              setState(() {});
                            },
                          ),
                        IconButton(
                          tooltip: 'เปิดรายชื่อจังหวัด',
                          icon: const Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 26,
                          ),
                          onPressed: () {
                            if (fieldFocusNode.hasFocus) {
                              fieldFocusNode.unfocus();
                            } else {
                              fieldFocusNode.requestFocus();
                            }
                          },
                        ),
                      ],
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 1.5,
                      ),
                    ),
                  ),
                  onChanged: (val) {
                    final trimmed = val.trim();
                    if (kThaiProvinces.contains(trimmed)) {
                      widget.onChanged(trimmed);
                    } else if (_kProvinceAliases.containsKey(
                      trimmed.toLowerCase(),
                    )) {
                      widget.onChanged(
                        _kProvinceAliases[trimmed.toLowerCase()],
                      );
                    } else {
                      widget.onChanged(trimmed.isEmpty ? null : null);
                    }
                    setState(() {});
                  },
                  validator: (val) {
                    final trimmed = (val ?? '').trim();
                    if (trimmed.isEmpty) {
                      return widget.isRequired
                          ? 'กรุณาเลือกจังหวัดบนป้ายทะเบียน'
                          : null;
                    }
                    final aliasMatch = _kProvinceAliases[trimmed.toLowerCase()];
                    if (aliasMatch != null) {
                      fieldController.text = aliasMatch;
                      widget.onChanged(aliasMatch);
                      return null;
                    }
                    if (!kThaiProvinces.contains(trimmed)) {
                      return 'กรุณาเลือกชื่อจังหวัดให้ถูกต้องจากรายการ';
                    }
                    return null;
                  },
                );
              },
          optionsViewBuilder:
              (
                BuildContext context,
                AutocompleteOnSelected<String> onSelected,
                Iterable<String> options,
              ) {
                final optionList = options.toList();
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    color: Colors.white,
                    surfaceTintColor: Colors.transparent,
                    elevation: 8,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: 240,
                        maxWidth: constraints.maxWidth,
                      ),
                      child: ListView.separated(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: optionList.length,
                        separatorBuilder: (_, __) =>
                            Divider(height: 1, color: Colors.grey.shade200),
                        itemBuilder: (BuildContext context, int index) {
                          final String option = optionList[index];
                          final bool isSelected =
                              _controller.text.trim() == option;
                          return ListTile(
                            dense: true,
                            selected: isSelected,
                            title: Text(
                              option,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            trailing: isSelected
                                ? const Icon(Icons.check_rounded, size: 18)
                                : null,
                            onTap: () => onSelected(option),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
        );
      },
    );
  }
}
