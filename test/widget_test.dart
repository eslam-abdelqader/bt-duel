import 'package:bt_duel/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'match_controller_test.dart';

void main() {
  testWidgets('HomeScreen renders Arabic RTL duel title and all 4 mini-games', (tester) async {
    final transport = FakeP2pTransport();
    await tester.pumpWidget(BtDuelApp(transport: transport));
    await tester.pumpAndSettle();

    expect(find.text('مبارزة البلوتوث'), findsOneWidget);
    expect(find.text('ابدأ مبارزة البلوتوث'), findsOneWidget);
    expect(find.text('نفس الجهاز'), findsOneWidget);
    expect(find.text('ضد البوت'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('سرعة البرق'), 200, scrollable: mainScrollable);
    expect(find.text('سرعة البرق'), findsOneWidget);
    expect(find.text('الحساب السريع'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('شد الحبل'), 200, scrollable: mainScrollable);
    expect(find.text('شد الحبل'), findsOneWidget);
    expect(find.text('ذاكرة الألوان'), findsOneWidget);

    transport.dispose();
  });

  testWidgets('Tapping Same Device starts countdown arena cleanly', (tester) async {
    final transport = FakeP2pTransport();
    await tester.pumpWidget(BtDuelApp(transport: transport));
    await tester.pumpAndSettle();

    await tester.tap(find.text('نفس الجهاز'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('الجولة 1'), findsOneWidget);

    // Unmount widget cleanly so active timers are cancelled in dispose()
    await tester.pumpWidget(const SizedBox.shrink());
    transport.dispose();
  });
}
