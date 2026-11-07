import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:loopin/main.dart';
import 'package:loopin/screens/splash.dart';

void main() {
  testWidgets('Loopin app boots', (WidgetTester tester) async {
    await tester.pumpWidget(const LoopinApp());
    await tester.pump();

    expect(find.byType(LoopinApp), findsOneWidget);
  });

  testWidgets('SplashScreen renders and handles interactive touches', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SplashScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Because one play is never enough.'), findsOneWidget);

    // Simulate interactive tap on the background
    await tester.tap(find.byType(SplashScreen));
    await tester.pump(const Duration(milliseconds: 100));
  });
}
