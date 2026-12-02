import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mtaxi/admin/crm/admin_crm_workspace.dart';
import 'package:mtaxi/backend/backend_session.dart';

void main() {
  testWidgets('CRM confirms incident changes and opens filtered finance',
      (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'MTaxi',
        packageName: 'mtaxi',
        version: '1.3.4',
        buildNumber: '72',
        buildSignature: 'test');
    SharedPreferences.setMockInitialValues(
        {mtaxiBackendAccessTokenPrefsKey: 'crm-test-token'});
    Map request = {};
    Map finance = {};
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        locale: Locale('ru'),
        supportedLocales: [Locale('ru')],
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: AdminCrmWorkspace(),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Канал недоступен'), findsOneWidget);
      await tester.tap(find.text('Канал недоступен'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Статус и ответственный'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Проверяем подключение');
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(request['note'], 'Проверяем подключение');
      expect(request['id'], 'problem');
      await tester.tap(find.text('Сверка'));
      await tester.pumpAndSettle();
      expect(find.text('Скачать таблицу'), findsOneWidget);
      await tester.tap(find.text('Сегодня'));
      await tester.pumpAndSettle();
      final from = DateTime.parse(finance['from']);
      final to = DateTime.parse(finance['to']);
      expect(to.difference(from).inHours, 23);
      expect(tester.takeException(), isNull);
    },
        () => MockClient((r) async {
              final method = r.url.pathSegments.last;
              final payload = jsonDecode(r.body) as Map;
              final data = switch (method) {
                'adminCrmAccess' => {
                    'permissions': ['view', 'moderation']
                  },
                'adminCrmIncidents' => {
                    'admins': [
                      {'id': 'a', 'name': 'Администратор'}
                    ],
                    'incidents': [
                      {
                        'id': 'problem',
                        'title': 'Канал недоступен',
                        'status': 'open',
                        'version': '',
                        'count': 2,
                        'critical': true,
                        'type': 'WHATSAPP_DISCONNECTED'
                      }
                    ],
                  },
                'adminCrmUpdateIncident' => request = payload,
                'adminCrmFinance' => {
                    'count': 0,
                    'rows': [],
                    'cities': [],
                    'methods': [],
                    'totals': {
                      'cash': 0,
                      'mismatches': 0,
                      'unknown': 0,
                      'payments': 0,
                      'withdrawals': 0
                    },
                  },
                _ => <String, dynamic>{},
              };
              if (method == 'adminCrmFinance') finance = payload;
              return http.Response(jsonEncode({...data, 'success': true}), 200,
                  headers: {'content-type': 'application/json'});
            }));
  });
}
