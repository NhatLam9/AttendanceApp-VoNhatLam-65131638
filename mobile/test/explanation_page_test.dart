import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/attendance_history_page.dart';
import 'package:attendance_mobile/explanation_page.dart';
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
          return response({
            'username': 'nv01',
            'role': 'EMPLOYEE',
            'fullName': 'Lê Văn Một',
            'employeeCode': 'NV001',
            'departmentName': 'Phòng Công nghệ thông tin',
          });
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
        case '/api/me/leave-balance':
          return response({'year': int.parse(request.url.queryParameters['year']!),
            'allocated': false, 'totalDays': 0, 'usedDays': 0, 'pendingDays': 0,
            'remainingDays': 0, 'availableDays': 0});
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
    final profile = await session.signIn('nv01', 'demo-password');
    await tester.pumpWidget(
      MaterialApp(home: AttendanceHistoryPage(session: session, profile: profile)),
    );
    await tester.pumpAndSettle();
    expect(showMissing, isTrue);
    expect(find.text('Ca hành chính'), findsNothing);

    await tester.tap(find.text('Hiện ca chưa chấm công'));
    await tester.pumpAndSettle();
    expect(find.text('Ca hành chính'), findsOneWidget);
    await tester.tap(find.text('Giải trình ca này'));
    await tester.pumpAndSettle();
    expect(find.text('Lê Văn Một'), findsOneWidget);
    expect(find.text('NV001'), findsOneWidget);
    expect(find.text('Phòng Công nghệ thông tin'), findsOneWidget);
    expect(find.text('Lượt cần giải trình: IN và OUT'), findsOneWidget);
    expect(find.text('Giờ vào đề nghị: 08:00'), findsOneWidget);
    expect(find.text('Giờ ra đề nghị: 17:00'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Quên chấm công vào');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Gửi giải trình'));
    await tester.pumpAndSettle();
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

  testWidgets('filters explanations and confirms cancellation without hiding the PDF', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final row = {
      'id': 91,
      'requestCode': 'GT-91',
      'workDate': '2026-01-15',
      'shiftName': 'Ca hành chính',
      'checkType': 'IN',
      'requestedUtc': '2026-01-15T01:00:00Z',
      'reason': 'Quên chấm công',
      'status': 'Pending',
    };
    var cancels = 0;
    final queries = <Map<String, String>>[];
    http.Response response(Object data, [int status = 200]) => http.Response(
      jsonEncode(data), status, headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/login':
          return response({'accessToken': 'access', 'refreshToken': 'refresh'});
        case '/api/auth/me':
          return response({'username': 'nv01', 'role': 'EMPLOYEE'});
        case '/api/me/explanations':
          expect(request.headers['Authorization'], 'Bearer access');
          queries.add(request.url.queryParameters);
          return response({'items': [row], 'total': 1});
        case '/api/me/explanations/91/cancel':
          expect(request.headers['Authorization'], 'Bearer access');
          expect(request.method, 'POST');
          expect(request.body, isEmpty);
          cancels++;
          row['status'] = 'Cancelled';
          return response(row);
        case '/api/me/explanations/91/pdf':
          expect(request.headers['Accept'], contains('application/pdf'));
          expect(request.headers['Authorization'], 'Bearer access');
          return http.Response('%PDF-1.7', 200, headers: {'content-type': 'application/pdf'});
        default:
          fail('Unexpected request: ${request.method} ${request.url.path}');
      }
    });
    addTearDown(client.close);
    final session = AttendanceSession(AttendanceApi(client: client, endpoint: 'https://attendance.test'));
    final profile = await session.signIn('nv01', 'demo-password');
    await tester.pumpWidget(MaterialApp(home: ExplanationPage(session: session, profile: profile)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lọc đơn đã gửi'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'GT-91');
    await tester.tap(find.text('Áp dụng'));
    await tester.pumpAndSettle();
    expect(queries.last, {'page': '1', 'keyword': 'GT-91'});

    final cancelButton = find.byKey(const ValueKey('explanation-cancel-91'));
    await tester.tap(cancelButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quay lại'));
    await tester.pumpAndSettle();
    expect(cancels, 0);
    await tester.tap(cancelButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận hủy'));
    await tester.pumpAndSettle();
    expect(cancels, 1);
    expect(find.text('GT-91 · Đã hủy'), findsOneWidget);
    expect(cancelButton, findsNothing);
    expect(find.byKey(const ValueKey('explanation-pdf-91')), findsOneWidget);
    expect(ascii.decode(await session.downloadExplanationPdf(91)), '%PDF-1.7');
  });

}
