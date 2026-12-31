import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/leave_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'keeps the form on conflict and confirms cancellation of a saved leave',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1200);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      Map<String, dynamic>? saved;
      var attempts = 0;
      var reads = 0;
      var pdfReads = 0;
      var cancellations = 0;
      var previewAvailable = 0;

      http.Response response(Object data, [int status = 200]) => http.Response(
        jsonEncode(data),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/auth/login':
            return response({
              'accessToken': 'access',
              'refreshToken': 'refresh',
            });
          case '/api/auth/me':
            return response({'role': 'EMPLOYEE', 'username': 'nv01'});
          case '/api/me/leave-balance':
            final pending = saved?['status'] == 'Pending' ? 1 : 0;
            return response({
              'year': int.parse(request.url.queryParameters['year']!),
              'allocated': true,
              'totalDays': 12,
              'usedDays': 2,
              'pendingDays': pending,
              'remainingDays': 10,
              'availableDays': 10 - pending,
            });
          case '/api/requests/leave/preview':
            expect(request.method, 'GET');
            expect(request.url.queryParameters['fromDate'],
                request.url.queryParameters['toDate']);
            return response({
              'scheduledDays': 1,
              'availableDays': previewAvailable,
              'warning': previewAvailable == 0
                  ? 'Số ngày xin nghỉ vượt quỹ phép có thể đăng ký.'
                  : null,
            });
          case '/api/requests/leave':
            expect(request.headers['Authorization'], 'Bearer access');
            if (request.method == 'GET') {
              reads++;
              return response(saved == null ? [] : [saved!]);
            }
            expect(request.method, 'POST');
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            expect(payload.keys.toSet(), {'fromDate', 'toDate', 'reason'});
            expect(payload['fromDate'], matches(r'^\d{4}-\d{2}-\d{2}$'));
            expect(payload['toDate'], payload['fromDate']);
            expect(payload['reason'], 'Việc gia đình');
            if (++attempts == 1) {
              return response({
                'detail': 'Quỹ phép còn khả dụng không đủ.',
              }, 409);
            }
            final result = {
              'id': 17,
              'requestCode': 'REQ-17',
              'fromDate': payload['fromDate'],
              'toDate': payload['toDate'],
              'leaveDays': 1,
              'status': 'Pending',
            };
            saved = {...result, 'reason': payload['reason']};
            return response(result, 201);
          case '/api/requests/leave/17/pdf':
            pdfReads++;
            expect(request.method, 'GET');
            expect(request.headers['Authorization'], 'Bearer access');
            expect(request.headers['Accept'], contains('application/pdf'));
            return response({'detail': 'Không tìm thấy đơn nghỉ phép.'}, 404);
          case '/api/requests/leave/17/cancel':
            expect(request.method, 'POST');
            expect(request.headers['Authorization'], 'Bearer access');
            expect(request.body, isEmpty);
            cancellations++;
            saved = {...saved!, 'status': 'Cancelled'};
            return response(saved!);
          default:
            fail('Unexpected request: ${request.method} ${request.url.path}');
        }
      });
      addTearDown(client.close);

      final session = AttendanceSession(
        AttendanceApi(client: client, endpoint: 'https://attendance.test'),
      );
      final profile = await session.signIn('nv01', 'test-password');
      await tester.pumpWidget(MaterialApp(home: LeavePage(session: session, profile: profile)));
      await tester.pumpAndSettle();
      expect(find.text('Tổng số ngày phép: 12 ngày'), findsOneWidget);
      expect(find.text('Còn lại: 10 ngày'), findsOneWidget);

      await tester.tap(find.text('Chọn ngày bắt đầu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn'));
      await tester.pumpAndSettle();
      expect(find.text('Số ngày xin nghỉ vượt quỹ phép có thể đăng ký.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Gửi đơn')).onPressed, isNull);
      expect(attempts, 0);
      previewAvailable = 1;
      await tester.tap(find.textContaining('Đến ngày '));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn'));
      await tester.pumpAndSettle();
      expect(find.text('Số ngày xin nghỉ vượt quỹ phép có thể đăng ký.'), findsNothing);
      await tester.ensureVisible(find.byType(TextFormField));
      await tester.enterText(find.byType(TextFormField), 'Việc gia đình');

      await tester.ensureVisible(find.text('Gửi đơn'));
      await tester.tap(find.text('Gửi đơn'));
      await tester.pumpAndSettle();
      expect(find.text('Quỹ phép còn khả dụng không đủ.'), findsOneWidget);
      expect(find.text('Việc gia đình'), findsOneWidget);

      await tester.ensureVisible(find.text('Gửi đơn'));
      await tester.tap(find.text('Gửi đơn'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Chờ duyệt'),
        160,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Chờ duyệt'), findsOneWidget);
      expect(find.textContaining('REQ-17'), findsOneWidget);
      expect(find.text('Chọn ngày bắt đầu'), findsOneWidget);

      await tester.tap(find.byTooltip('Tải lại đơn nghỉ phép'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Việc gia đình'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(LeavePage))).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('leave-pdf-17')));
      await tester.tap(find.byKey(const ValueKey('leave-pdf-17')));
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy đơn nghỉ phép.'), findsOneWidget);
      expect(find.textContaining('REQ-17'), findsOneWidget);
      expect(pdfReads, 1);
      expect(reads, 2);
      expect(attempts, 2);

      ScaffoldMessenger.of(tester.element(find.byType(LeavePage))).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      final cancel = find.byKey(const ValueKey('leave-cancel-17'));
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(find.text('Hủy đơn nghỉ phép?'), findsOneWidget);
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(cancellations, 0);
      expect(find.text('Chờ duyệt'), findsOneWidget);

      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận hủy'));
      await tester.pumpAndSettle();
      expect(cancellations, 1);
      expect(find.text('Đã hủy'), findsOneWidget);
      expect(cancel, findsNothing);
      expect(find.byKey(const ValueKey('leave-pdf-17')), findsOneWidget);
    },
  );
  test(
    'accepts PDF bytes and rejects an unexpected download response',
    () async {
      const content = '%PDF-1.7';
      final client = MockClient((request) async {
        final isPdf = request.url.path == '/api/requests/leave/5/pdf';
        return http.Response(
          isPdf ? content : '{}',
          200,
          headers: {
            'content-type': isPdf ? 'application/pdf' : 'application/json',
          },
        );
      });
      addTearDown(client.close);
      final api = AttendanceApi(
        client: client,
        endpoint: 'https://attendance.test',
      );

      expect(ascii.decode(await api.downloadLeavePdf('access', 5)), content);
      await expectLater(
        api.downloadLeavePdf('access', 6),
        throwsA(isA<ApiFailure>()),
      );
    },
  );
}
