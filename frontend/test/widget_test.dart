import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:synq/main.dart';

void main() {
  testWidgets('Synq renders static wallpapers across Dark/Light themes and screen sizes', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'is_dark_mode': true});

    final sizes = <Size>[
      const Size(390, 844),   // Mobile portrait
      const Size(768, 1024),  // Tablet
      const Size(1280, 800),  // Desktop
    ];

    for (final size in sizes) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const SynqApp());
      await tester.pump();

      // Verify Home Dark static wallpaper is present
      final darkImgFinder = find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/wallpapers/home_dark.jpg',
      );
      expect(darkImgFinder, findsOneWidget);

      // Toggle to Light Theme via the theme button
      await tester.tap(find.text('Dark Theme'));
      await tester.pump();

      // Verify Home Light static wallpaper is now active
      final lightImgFinder = find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/wallpapers/home_light.jpg',
      );
      expect(lightImgFinder, findsOneWidget);

      // Toggle back to Dark Theme for next size iteration
      await tester.tap(find.text('Light Theme'));
      await tester.pump();
    }
  });
}
