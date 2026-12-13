import 'package:echo_shelf/app/echo_shelf_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders EchoShelfApp and switches GlassDock tabs', (tester) async {
    await tester.pumpWidget(const EchoShelfApp());
    await tester.pumpAndSettle();

    expect(find.text('回声书架'), findsOneWidget);
    expect(find.text('书架还是空的'), findsOneWidget);

    IndexedStack stack() =>
        tester.widget<IndexedStack>(find.byType(IndexedStack));

    expect(stack().index, 0);

    await tester.tap(find.text('音源'));
    await tester.pumpAndSettle();
    expect(stack().index, 2);
    expect(find.text('音源订阅'), findsOneWidget);
    expect(find.text('EchoShelf Official Sources'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(stack().index, 3);
    expect(find.text('设置与关于'), findsOneWidget);
  });
}
