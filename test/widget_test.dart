import 'dart:convert';

import 'package:echo_shelf/app/app_controller.dart';
import 'package:echo_shelf/app/echo_shelf_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('renders EchoShelfApp, switches tabs, and changes accent color',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    final offlineClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'schemaVersion': 1,
          'repoName': 'EchoShelf 官方音源仓库',
          'repoUrl': 'https://github.com/MIKUKANO/echo-shelf-sources',
          'sources': [],
        }),
        200,
      );
    });

    final controller = AppController(
      httpClient: offlineClient,
      autoSyncOnInit: false,
    );

    await tester.pumpWidget(EchoShelfApp(controller: controller));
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
    expect(find.text('EchoShelf 官方音源仓库'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(stack().index, 3);
    expect(find.text('设置与关于'), findsOneWidget);
    expect(find.textContaining('mikufoxxx/Wenku8_Flutter'), findsOneWidget);

    await tester.tap(find.text('陶土'));
    await tester.pumpAndSettle();
    expect(controller.accentSeed, 0xFF9A5B47);
  });
}
