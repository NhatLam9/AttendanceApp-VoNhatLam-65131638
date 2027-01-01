import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/sign_in_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('recovers with registered email and returns to sign-in after reset', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var requested = false;
    var reset = false;
    final code = '012345';
    final client = MockClient((request) async {
      final body = jsonDecode(request.body);
      if (request.url.path == '/api/auth/password/forgot') {
        expect(body, {'email': 'nv01@example.test'});
        requested = true;
        return http.Response('', 202);
      }
      expect(request.url.path, '/api/auth/password/reset');
      expect(body, {
        'email': 'nv01@example.test',
        'code': code,
        'newPassword': 'NewPassword12!',
        'confirmPassword': 'NewPassword12!',
      });
      reset = true;
      return http.Response('{"emailQueued":true}', 200);
    });
    addTearDown(client.close);
    final session = AttendanceSession(
      AttendanceApi(client: client, endpoint: 'https://attendance.test'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SignInPage(session: session, onSignedIn: (_) {}),
      ),
    );
    await tester.tap(find.text('Quên mật khẩu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('Tên đăng nhập')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('Email đăng ký')), 'nv01@');
    await tester.tap(find.text('Gửi mã'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập email đăng ký hợp lệ.'), findsOneWidget);
    expect(requested, isFalse);
    await tester.enterText(
      find.byKey(const ValueKey('Email đăng ký')),
      'nv01@example.test',
    );
    await tester.tap(find.text('Gửi mã'));
    await tester.pumpAndSettle();
    expect(requested, isTrue);
    expect(find.text('Đặt lại mật khẩu'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('Mã đặt lại')), code);
    await tester.enterText(
      find.byKey(const ValueKey('Mật khẩu mới')),
      'NewPassword12!',
    );
    await tester.enterText(
      find.byKey(const ValueKey('Xác nhận mật khẩu mới')),
      'Different12!',
    );
    await tester.tap(find.text('Lưu mật khẩu'));
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận mật khẩu không khớp.'), findsOneWidget);
    expect(reset, isFalse);
    await tester.enterText(
      find.byKey(const ValueKey('Xác nhận mật khẩu mới')),
      'NewPassword12!',
    );
    await tester.tap(find.text('Lưu mật khẩu'));
    await tester.pumpAndSettle();
    expect(reset, isTrue);
    expect(find.text('Đăng nhập nhân viên'), findsOneWidget);
    expect(
      find.text('Đã cập nhật mật khẩu. Hãy đăng nhập lại.'),
      findsOneWidget,
    );
  });
}
