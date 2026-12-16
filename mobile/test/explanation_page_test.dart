import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/attendance_history_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('finds an unrecorded shift and blocks sending without evidence', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    Map<String, dynamic>? saved;
    var showMissing = false;
    var posts = 0;
    http.Response response(Object data, [int status = 200]) => http.Response(
      jsonEncode(data),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/login':
          return response({'accessToken': 'access', 'refreshToken': 'refresh'});
        case '/api/auth/me':
          return response({'username': 'nv01', 'role': 'EMPLOYEE'});
        case '/api/me/attendance/history':
          showMissing = request.url.queryParameters['includeMissing'] == 'true';
          return response([
            if (showMissing)
              {
                'id': 45,
                'workDate': '2026-01-15',
                'shiftName': 'Ca hành chính',
                'startTime': '08:00:00',
                'endTime': '17:00:00',
                'locationName': 'Văn phòng chính',
                'isOnLeave': false,
              },
          ]);
        case '/api/me/explanations':
          expect(request.headers['Authorization'], 'Bearer access');
          if (request.method == 'GET') {
            return response({
              'items': saved == null ? [] : [saved!],
              'total': saved == null ? 0 : 1,
            });
          }
          expect(jsonDecode(request.body), {
            'assignmentId': 45,
            'checkType': 'IN',
            'requestedTime': '08:00:00',
            'requestedOutTime': '17:00:00',
            'reason': 'Quên chấm công vào',
            'evidenceBase64': 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jDfoAAAAASUVORK5CYII=',
          });
          posts++;
          saved = {
            'id': 91,
            'requestCode': 'GT-91',
            'workDate': '2026-01-15',
            'shiftName': 'Ca hành chính',
            'checkType': 'IN',
            'requestedUtc': '2026-01-15T01:00:00Z',
            'requestedOutUtc': '2026-01-15T10:00:00Z',
            'reason': 'Quên chấm công vào',
            'status': 'Pending',
          };
          return response(saved!, 201);
        default:
          fail('Unexpected request: ${request.method} ${request.url.path}');
      }
    });
    addTearDown(client.close);
    final session = AttendanceSession(
      AttendanceApi(client: client, endpoint: 'https://attendance.test'),
    );
    await session.signIn('nv01', 'demo-password');
    await tester.pumpWidget(
      MaterialApp(home: AttendanceHistoryPage(session: session)),
    );
    await tester.pumpAndSettle();
    expect(showMissing, isFalse);

    await tester.tap(find.text('Hiện ca chưa chấm công'));
    await tester.pumpAndSettle();
    expect(showMissing, isTrue);
    await tester.tap(find.text('Giải trình ca này'));
    await tester.pumpAndSettle();
    expect(find.text('Lượt cần giải trình: IN và OUT'), findsOneWidget);
    expect(find.text('Giờ vào đề nghị: 08:00'), findsOneWidget);
    expect(find.text('Giờ ra đề nghị: 17:00'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Quên chấm công vào');
    await tester.ensureVisible(find.text('Gửi giải trình'));
    await tester.tap(find.text('Gửi giải trình'));
    await tester.pumpAndSettle();
    expect(posts, 0);
    expect(find.text('Bạn phải đính kèm ảnh minh chứng.'), findsOneWidget);
    final accepted = await session.submitExplanation(45, 'IN', '08:00:00',
      'Quên chấm công vào',
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jDfoAAAAASUVORK5CYII=',
      requestedOutTime: '17:00:00');
    expect(posts, 1);
    expect(accepted.code, 'GT-91');
  });
}
