import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/review_notifications_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('reads every review notification with a single request', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    var read = false;
    var calls = 0;
    var badgeClears = 0;
    http.Response response(Object data) => http.Response(jsonEncode(data), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/login':
          return response({'accessToken': 'access', 'refreshToken': 'refresh'});
        case '/api/auth/me':
          return response({'username': 'nv01', 'role': 'EMPLOYEE'});
        case '/api/me/review-notifications':
          return response({
            'items': [
              {'id': 2, 'title': 'Đơn giải trình', 'content': 'Đã duyệt',
                'createdUtc': '2026-12-16T10:00:00Z', 'isRead': read, 'requestCode': 'GT-2'},
              {'id': 1, 'title': 'Đơn nghỉ phép', 'content': 'Đã từ chối',
                'createdUtc': '2026-12-16T09:00:00Z', 'isRead': read, 'requestCode': 'REQ-1'},
            ],
            'hasMore': false,
          });
        case '/api/me/review-notifications/read-all':
          expect(request.method, 'POST');
          expect(request.headers['Authorization'], 'Bearer access');
          calls++;
          read = true;
          return response({'updated': 2});
        default:
          fail('Unexpected request: ${request.method} ${request.url.path}');
      }
    });
    addTearDown(client.close);
    final session = AttendanceSession(AttendanceApi(client: client, endpoint: 'https://attendance.test'));
    await session.signIn('nv01', 'demo-password');
    await tester.pumpWidget(MaterialApp(home: ReviewNotificationsPage(
      session: session, onReadAll: () => badgeClears++,
    )));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_active), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('review-read-all')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(badgeClears, 1);
    expect(find.byIcon(Icons.notifications_active), findsNothing);
    expect(find.byIcon(Icons.notifications_none), findsNWidgets(2));
    final button = tester.widget<TextButton>(find.byKey(const ValueKey('review-read-all')));
    expect(button.onPressed, isNull);
  });
}
