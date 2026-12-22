import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/attendance_history_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('keeps monthly totals fixed while filtering shifts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 850);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});

    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final previous = DateTime.utc(now.year, now.month - 1);
    final prefix = previous.toIso8601String().substring(0, 7);
    final balanceYears = <int>[];
    var historyReads = 0;
    Map<String, Object> punch(
      String date,
      String time,
      String status, [
      int late = 0,
    ]) => {
      'status': status,
      'checkTime': '${date}T$time:00Z',
      'lateMinutes': late,
    };
    Map<String, Object?> shift(
      int id,
      String name,
      int day, {
      bool onLeave = false,
      String? inTime,
      String? outTime,
      int late = 0,
      bool early = false,
    }) {
      final date = '$prefix-${day.toString().padLeft(2, '0')}';
      return {
        'id': id,
        'workDate': date,
        'shiftName': name,
        'startTime': '08:00:00',
        'endTime': '17:00:00',
        'locationName': 'Văn phòng chính',
        'isOnLeave': onLeave,
        'checkIn': inTime == null
            ? null
            : punch(date, inTime, late > 0 ? 'Late' : 'OnTime', late),
        'checkOut': outTime == null
            ? null
            : punch(date, outTime, early ? 'EarlyLeave' : 'OnTime'),
      };
    }

    http.Response response(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final client = MockClient((request) async {
      final params = request.url.queryParameters;
      switch (request.url.path) {
        case '/api/auth/login':
          return response({'accessToken': 'access', 'refreshToken': 'refresh'});
        case '/api/auth/me':
          return response({'username': 'nv01', 'role': 'EMPLOYEE'});
        case '/api/me/attendance/history':
          expect(params['includeMissing'], 'true');
          historyReads++;
          if (historyReads == 1) return response([]);
          expect(params['year'], '${previous.year}');
          expect(params['month'], '${previous.month}');
          return response([
            shift(6, 'Ca vắng', 5),
            shift(
              5,
              'Ca nghỉ phép',
              4,
              onLeave: true,
              inTime: '02:00',
              outTime: '10:00',
              late: 60,
            ),
            shift(4, 'Ca thiếu giờ ra', 3, inTime: '01:20', late: 20),
            shift(3, 'Ca sai thứ tự', 2, inTime: '01:00', outTime: '00:58'),
            shift(
              2,
              'Ca về sớm',
              1,
              inTime: '05:00',
              outTime: '09:00',
              early: true,
            ),
            shift(1, 'Ca đủ giờ', 1, inTime: '01:00', outTime: '04:00'),
          ]);
        case '/api/me/leave-balance':
          final year = int.parse(params['year']!);
          balanceYears.add(year);
          if (balanceYears.length == 1) return response({}, 503);
          return response({
            'year': year,
            'allocated': true,
            'totalDays': 12,
            'usedDays': 4.5,
            'pendingDays': 1,
            'remainingDays': 7.5,
            'availableDays': 6.5,
          });
        default:
          fail('Unexpected route ${request.url.path}');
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
    expect(find.text('0 ngày'), findsOneWidget);
    expect(find.text('Lỗi tải'), findsOneWidget);

    await tester.tap(find.byTooltip('Tháng trước'));
    await tester.pumpAndSettle();
    expect(balanceYears, [now.year, previous.year]);
    expect(find.text('Quỹ phép còn lại ${previous.year}'), findsOneWidget);
    expect(find.text('1 ngày'), findsOneWidget);
    expect(find.text('20 phút'), findsOneWidget);
    expect(find.text('7,5 ngày'), findsOneWidget);
    expect(find.text('Ca vắng'), findsNothing);

    Future<void> choose(String status) async {
      await tester.tap(find.text('Trạng thái chấm công'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(status).last);
      await tester.pumpAndSettle();
    }

    await choose('Vắng');
    expect(find.text('Ca vắng'), findsOneWidget);
    expect(find.text('Ca thiếu giờ ra'), findsNothing);
    await choose('Đi trễ');
    expect(find.text('Ca thiếu giờ ra'), findsOneWidget);
    expect(find.text('Ca nghỉ phép'), findsNothing);
    await choose('Đúng giờ');
    expect(find.text('Ca đủ giờ'), findsOneWidget);
    expect(find.text('Ca sai thứ tự'), findsNothing);
    await choose('Về sớm');
    expect(find.text('Ca về sớm'), findsOneWidget);
    await choose('Nghỉ phép');
    expect(find.text('Ca nghỉ phép'), findsOneWidget);
    expect(find.text('1 ngày'), findsOneWidget);
    expect(find.text('20 phút'), findsOneWidget);
    expect(find.text('7,5 ngày'), findsOneWidget);
    expect(historyReads, 2);
  });
}
