import 'package:flutter_test/flutter_test.dart';

import 'package:loopin/main.dart';

void main() {
  testWidgets('Loopin app boots', (WidgetTester tester) async {
    await tester.pumpWidget(const LoopinApp());
    await tester.pump();

    expect(find.byType(LoopinApp), findsOneWidget);
  });
}
