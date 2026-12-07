import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto/auth_provider.dart';
import 'package:moto/bigbike_catalog_data.dart';
import 'package:moto/input_hint_helper.dart';
import 'package:moto/motorcycle_catalog_model.dart';
import 'package:moto/reminder_helper.dart';
import 'package:moto/screen/empty_state_card.dart';
import 'package:moto/thai_provinces.dart';
import 'package:moto/theme/app_theme.dart';

void main() {
  group('MotoSpecs fuel mapping, motorcycle types & BigBike catalog', () {
    test('maps catalog supported_fuels to unique Thai labels', () {
      final specs = MotoSpecs.fromMap({
        'engine_cc': 155,
        'transmission': 'Automatic (CVT)',
        'supported_fuels': ['Gasohol 95', 'Gasohol 91', 'E20', 'gasohol 95'],
      });

      expect(
        specs.thaiSupportedFuels,
        equals(['แก๊สโซฮอล์ 95', 'แก๊สโซฮอล์ 91', 'E20']),
      );
      expect(specs.motoTypeLabelTh, equals('รถออโตเมติก'));
    });

    test('classifies BigBike and Manual motorcycles accurately', () {
      final cbr = BuiltInBigBikeCatalog.findProfile(
        brand: 'Honda',
        model: 'CBR650R',
        year: '2024',
      );
      expect(cbr, isNotNull);
      expect(cbr!.specs!.engineCc, equals(649));
      expect(cbr.specs!.motoTypeLabelTh, equals('รถบิ๊กไบค์ (เกียร์ธรรมดา)'));
      expect(cbr.parts, isNotEmpty);

      final xmax = BuiltInBigBikeCatalog.findProfile(
        brand: 'Yamaha',
        model: 'XMAX 300',
        year: '2024',
      );
      expect(xmax, isNotNull);
      expect(xmax!.specs!.motoTypeLabelTh, equals('รถบิ๊กไบค์ (ออโตเมติก)'));
    });

    test('normalizes legacy generic fuel values into real supported fuels', () {
      const supported = ['แก๊สโซฮอล์ 91', 'แก๊สโซฮอล์ 95', 'E20'];

      expect(
        MotoSpecs.normalizeLegacyFuelSelection('แก๊สโซฮอล์', supported),
        equals('แก๊สโซฮอล์ 95'),
      );
      expect(
        MotoSpecs.normalizeLegacyFuelSelection('ดีเซล', supported),
        equals('แก๊สโซฮอล์ 95'),
      );
      expect(
        MotoSpecs.normalizeLegacyFuelSelection('E20', supported),
        equals('E20'),
      );
    });
  });

  group('AuthProvider LINE Login helpers', () {
    test('hides synthetic LINE emails in UI and keeps real emails intact', () {
      expect(
        AuthProvider.formatDisplayEmail('line_u12345@line.torquecare.app'),
        equals('เข้าสู่ระบบผ่านบัญชี LINE'),
      );
      expect(
        AuthProvider.formatDisplayEmail('rider@gmail.com'),
        equals('rider@gmail.com'),
      );
      expect(
        AuthProvider.deriveLineFirebasePassword('U12345'),
        equals(AuthProvider.deriveLineFirebasePassword('U12345')),
      );
      expect(
        AuthProvider.pickBestDisplayEmail([
          'line_u12345@line.torquecare.app',
          'rider@gmail.com',
        ]),
        equals('rider@gmail.com'),
      );
    });
  });

  group('ReminderHelper deduplication & canonical IDs', () {
    test('maps paper and service reminders to deterministic doc IDs', () {
      expect(ReminderHelper.paperReminderDocIdFor('พ.ร.บ.'), equals('DOC_ACT'));
      expect(
        ReminderHelper.paperReminderDocIdFor('ภาษีประจำปี'),
        equals('DOC_TAX'),
      );
      expect(
        ReminderHelper.reminderDocIdFor(typeName: 'ถ่ายน้ำมันเครื่อง'),
        equals('OIL_ENGINE'),
      );
    });

    test('deduplicates legacy and flat reminders keeping newest timestamp', () {
      final older = Timestamp.fromMillisecondsSinceEpoch(1700000000000);
      final newer = Timestamp.fromMillisecondsSinceEpoch(1700090000000);

      final merged = ReminderHelper.deduplicateReminders([
        {
          'motoId': 'm1',
          'category': 'บริการ',
          'type': 'ถ่ายน้ำมันเครื่อง',
          'next_km': 4000,
          'updatedAt': older,
        },
        {
          'motoId': 'm1',
          'category': 'บริการ',
          'part_id': 'OIL_ENGINE',
          'type': 'น้ำมันเครื่อง',
          'next_km': 8000,
          'updatedAt': newer,
        },
      ]);

      expect(merged.length, equals(1));
      expect(merged.first['next_km'], equals(8000));
    });
  });

  group('Plate & InputHintHelper utilities', () {
    test('formats license plate with Thai province cleanly', () {
      expect(
        formatPlateWithProvince('1กข 9999', 'กรุงเทพมหานคร'),
        equals('1กข 9999 กรุงเทพมหานคร'),
      );
      expect(formatPlateWithProvince('', null), equals('-'));

      final parsed = ThaiPlateParts.parse('1กข 9999', 'กรุงเทพมหานคร');
      expect(parsed.topPrefix, equals('1กข'));
      expect(parsed.province, equals('กรุงเทพมหานคร'));
      expect(parsed.bottomNumber, equals('9999'));

      final parsedCompact = ThaiPlateParts.parse('กข999 เชียงใหม่', null);
      expect(parsedCompact.topPrefix, equals('กข'));
      expect(parsedCompact.province, equals('เชียงใหม่'));
      expect(parsedCompact.bottomNumber, equals('999'));

      final parsedSpacedPrefix = ThaiPlateParts.parse('1 กข 1234', 'ชลบุรี');
      expect(parsedSpacedPrefix.topPrefix, equals('1กข'));
      expect(parsedSpacedPrefix.province, equals('ชลบุรี'));
      expect(parsedSpacedPrefix.bottomNumber, equals('1234'));

      final parsedReversed = ThaiPlateParts.parse('999 กข', 'ภูเก็ต');
      expect(parsedReversed.topPrefix, equals('กข'));
      expect(parsedReversed.bottomNumber, equals('999'));
    });

    test('formats predicted price placeholder cleanly', () {
      final hint = InputHintHelper.predictedPricePlaceholder(180);
      expect(hint, contains('180'));
    });
  });

  testWidgets(
    'AppEmptyStateCard renders title, subtitle, and triggers action',
    (WidgetTester tester) async {
      bool tapped = false;
      final themeProvider = ThemeProvider();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppEmptyStateCard(
              colors: themeProvider.colors,
              icon: Icons.two_wheeler_rounded,
              title: 'ยังไม่มีข้อมูลรถ',
              subtitle: 'เพิ่มรถคันแรกเพื่อเริ่มต้นใช้งาน',
              actionLabel: 'เพิ่มรถใหม่',
              actionIcon: Icons.add_rounded,
              onAction: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('ยังไม่มีข้อมูลรถ'), findsOneWidget);
      expect(find.text('เพิ่มรถใหม่'), findsOneWidget);

      await tester.tap(find.text('เพิ่มรถใหม่'));
      await tester.pump();
      expect(tapped, isTrue);
    },
  );
}
