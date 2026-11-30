import 'package:material_ui/material_ui.dart';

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
          fieldViewBuilder: (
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
                hintText: 'แตะเลือก หรือพิมพ์ชื่อจังหวัด เช่น เชียงใหม่, กทม',
                prefixIcon: const Icon(Icons.location_on_outlined, size: 20),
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
                      icon: const Icon(Icons.arrow_drop_down_rounded, size: 26),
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
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onChanged: (val) {
                final trimmed = val.trim();
                if (kThaiProvinces.contains(trimmed)) {
                  widget.onChanged(trimmed);
                } else if (_kProvinceAliases.containsKey(
                  trimmed.toLowerCase(),
                )) {
                  widget.onChanged(_kProvinceAliases[trimmed.toLowerCase()]);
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
          optionsViewBuilder: (
            BuildContext context,
            AutocompleteOnSelected<String> onSelected,
            Iterable<String> options,
          ) {
            final optionList = options.toList();
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(10),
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
                      final bool isSelected = _controller.text.trim() == option;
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
