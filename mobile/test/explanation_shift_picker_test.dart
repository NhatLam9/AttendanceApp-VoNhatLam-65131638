import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/explanation_shift_picker_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('lists only completed problem shifts and blocks pending requests', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    Map<String, dynamic> shift(int id, String name, {String date = '2026-01-15',
      bool onLeave = false, Map<String, dynamic>? checkIn, Map<String, dynamic>? checkOut}) => {
      'id': id, 'workDate': date, 'shiftName': name,
      'startTime': '08:00:00', 'endTime': '17:00:00', 'locationName': 'Văn phòng',
      'isOnLeave': onLeave, 'checkIn': checkIn, 'checkOut': checkOut,
    };
    final late = {'status': 'Late', 'checkTime': '2026-01-15T01:20:00Z', 'lateMinutes': 20};
    final validIn = {'status': 'OnTime', 'checkTime': '2026-01-15T01:00:00Z', 'lateMinutes': 0};
    final validOut = {'status': 'OnTime', 'checkTime': '2026-01-15T10:00:00Z', 'lateMinutes': 0};
    http.Response response(Object data) => http.Response(jsonEncode(data), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/login':
          return response({'accessToken': 'access', 'refreshToken': 'refresh'});
        case '/api/auth/me':
          return response({'username': 'nv01', 'role': 'EMPLOYEE'});
        case '/api/me/attendance/history':
          expect(request.url.queryParameters['includeMissing'], 'true');
          return response([
            shift(1, 'Ca thiếu'),
            shift(2, 'Ca trễ', checkIn: late, checkOut: validOut),
            shift(3, 'Ca hợp lệ', checkIn: validIn, checkOut: validOut),
            shift(4, 'Ca nghỉ', onLeave: true),
            shift(5, 'Ca tương lai', date: '2099-01-15'),
            shift(6, 'Ca đã gửi'),
            shift(7, 'Ca đã chỉnh', checkIn: {...late, 'isAdjusted': true}, checkOut: validOut),
          ]);
        case '/api/me/explanations/pending-assignments':
          return response([6]);
        default:
          fail('Unexpected request: ${request.method} ${request.url.path}');
      }
    });
    addTearDown(client.close);
    final session = AttendanceSession(AttendanceApi(client: client, endpoint: 'https://attendance.test'));
    await session.signIn('nv01', 'demo-password');
    await tester.pumpWidget(MaterialApp(home: ExplanationShiftPickerPage(session: session)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ca thiếu'), findsOneWidget);
    expect(find.textContaining('Ca trễ'), findsOneWidget);
    expect(find.textContaining('Đi trễ 20 phút'), findsOneWidget);
    expect(find.textContaining('Ca hợp lệ'), findsNothing);
    expect(find.textContaining('Ca nghỉ'), findsNothing);
    expect(find.textContaining('Ca tương lai'), findsNothing);
    expect(find.textContaining('Ca đã chỉnh'), findsNothing);
    final pending = tester.widget<ListTile>(find.ancestor(
      of: find.textContaining('Ca đã gửi'), matching: find.byType(ListTile)));
    expect(pending.enabled, isFalse);
  });
}
