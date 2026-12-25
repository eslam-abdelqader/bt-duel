import 'package:bt_duel/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'match_controller_test.dart';

void main() {
  testWidgets('HomeScreen renders Arabic RTL duel title and all 8 mini-games', (tester) async {
    final transport = FakeP2pTransport();
    await tester.pumpWidget(BtDuelApp(transport: transport));
    await tester.pumpAndSettle();

    expect(find.text('مبارزة البلوتوث'), findsOneWidget);
    expect(find.text('ابدأ مبارزة البلوتوث'), findsOneWidget);
    expect(find.text('نفس الجهاز'), findsOneWidget);
    expect(find.text('ضد البوت'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    for (final title in [
      'سرعة البرق',
      'الحساب السريع',
      'شد الحبل',
      'ذاكرة الألوان',
      'الألوان المخادعة',
      'اصطياد الهدف',
      'أسرع ترتيب',
      'أكبر قيمة',
    ]) {
      await tester.scrollUntilVisible(find.text(title), 180, scrollable: mainScrollable);
      expect(find.text(title), findsOneWidget);
    }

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

    await tester.pumpWidget(const SizedBox.shrink());
    transport.dispose();
  });
}
