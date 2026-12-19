import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tancarplay/main.dart';

void main() {
  testWidgets('TanCarPlay renders all views in Galaxy A30 Landscape cleanly', (
    tester,
  ) async {
    // Matches Galaxy A30 logical landscape size (~780x360)
    tester.view.physicalSize = const Size(780, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TanCarPlayApp());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('KECEPATAN'), findsOneWidget);

    // Switch to Maps
    await tester.tap(find.byIcon(CupertinoIcons.location_fill).first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Cari'), findsOneWidget);

    // Switch to Media (previously overflowed by 38px on 360dp height)
    await tester.tap(find.byIcon(CupertinoIcons.music_note_2).first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Lirik'), findsOneWidget);

    // Switch to Phone
    await tester.tap(find.byIcon(CupertinoIcons.phone_fill).first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Kontak Cepat'), findsOneWidget);

    // Horizontal swipe left from Phone -> Menu (Apps)
    await tester.fling(
      find.text('Kontak Cepat'),
      const Offset(-220, 0),
      900,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Liquid Glass & Performa'), findsOneWidget);

    // Horizontal swipe right from Menu -> Phone
    await tester.fling(
      find.text('Liquid Glass & Performa'),
      const Offset(220, 0),
      900,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Kontak Cepat'), findsOneWidget);
  });

  testWidgets('TanCarPlay renders Dashboard and Apps in Portrait cleanly', (
    tester,
  ) async {
    // Matches Galaxy A30 logical portrait size (360x780)
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TanCarPlayApp());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('KECEPATAN'), findsOneWidget);

    // Switch to Menu/Settings
    await tester.tap(find.text('Menu'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Liquid Glass & Performa'), findsOneWidget);

    // Open WhatsApp CarPlay view from the App Grid
    await tester.tap(find.text('WhatsApp'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('WhatsApp CarPlay'), findsOneWidget);

    // Return to Menu and open YouTube view
    await tester.tap(find.text('Menu'));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('YouTube'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('YouTube Embedded Player'), findsOneWidget);

    // Open Tan! AI Voice Overlay at narrow 360dp portrait width — zero header overflow!
    await tester.tap(find.byIcon(CupertinoIcons.mic_fill));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tan! AI'), findsOneWidget);
  });
}
