import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('signs in, refreshes the session and views personal shifts', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final requests = <http.Request>[];
    http.Response jsonResponse(Object data, [int status = 200]) =>
        http.Response(
          jsonEncode(data),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
    final api = AttendanceApi(
      endpoint: 'https://attendance.test',
      client: MockClient((request) async {
        requests.add(request);
        switch (request.url.path) {
          case '/api/auth/login':
            expect(jsonDecode(request.body), {
              'username': 'nv01',
              'password': 'demo-password',
            });
            return jsonResponse({
              'accessToken': 'access-1',
              'refreshToken': 'refresh-1',
            });
          case '/api/auth/me':
            return jsonResponse({'username': 'nv01', 'role': 'EMPLOYEE'});
          case '/api/auth/refresh':
            expect(jsonDecode(request.body)['refreshToken'], 'refresh-1');
            return jsonResponse({
              'accessToken': 'access-2',
              'refreshToken': 'refresh-2',
            });
          case '/api/me/schedule':
            final query = request.url.queryParameters;
            expect(query.keys.toSet(), {'from', 'to'});
            if (request.headers['Authorization'] == 'Bearer access-1') {
              return jsonResponse({}, 401);
            }
            expect(request.headers['Authorization'], 'Bearer access-2');
            return jsonResponse([
              {
                'workDate': query['from'],
                'shiftName': 'Ca hành chính',
                'startTime': '08:00:00',
                'endTime': '17:00:00',
                'locationName': 'Văn phòng chính',
                'address': 'Nha Trang',
              },
            ]);
          case '/api/auth/logout':
            expect(jsonDecode(request.body)['refreshToken'], 'refresh-2');
            return http.Response('', 204);
          default:
            throw StateError('Unexpected route ${request.url.path}');
        }
      }),
    );
    final session = AttendanceSession(api);
    await tester.pumpWidget(AttendanceApp(session: session));
    await tester.pumpAndSettle();
    expect(find.text('Đăng nhập nhân viên'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'nv01');
    await tester.enterText(find.byType(TextFormField).at(1), 'demo-password');
    await tester.tap(find.text('Đăng nhập'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch làm việc'), findsOneWidget);
    expect(find.text('Ca hành chính'), findsOneWidget);
    expect(find.text('08:00 – 17:00'), findsOneWidget);
    expect(await session.storage.read(key: api.storageKey), 'refresh-2');
    expect(
      requests.where((request) => request.url.path == '/api/auth/refresh'),
      hasLength(1),
    );

    await tester.tap(find.text('Tháng'));
    await tester.pumpAndSettle();
    final monthQuery = requests.last.url.queryParameters;
    final monthFrom = DateTime.parse(monthQuery['from']!);
    final monthTo = DateTime.parse(monthQuery['to']!);
    expect(monthFrom.day, 1);
    expect(monthTo, DateTime(monthFrom.year, monthFrom.month + 1, 0));
    await tester.tap(find.byTooltip('Đăng xuất'));
    await tester.pumpAndSettle();
    expect(find.text('Đăng nhập nhân viên'), findsOneWidget);
    expect(await session.storage.read(key: api.storageKey), isNull);
  });
}
