import 'dart:async';
import 'dart:convert';

import 'package:attendance_mobile/attendance_api.dart';
import 'package:attendance_mobile/main.dart';
import 'package:flutter/services.dart';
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
            return jsonResponse({
              'username': 'nv01',
              'role': 'EMPLOYEE',
              'fullName': 'Lê Văn Một',
              'employeeCode': 'NV001',
              'positionName': 'Nhân viên kỹ thuật',
              'departmentName': 'Phòng Công nghệ thông tin',
            });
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
                'isOnLeave': true,
              },
            ]);
          case '/api/me/attendance':
            expect(request.headers['Authorization'], 'Bearer access-2');
            return jsonResponse({
              'workDate': '2026-12-09',
              'requiresQr': false,
              'shifts': [
                {
                  'id': 12,
                  'shiftName': 'Ca hành chính',
                  'startTime': '08:00:00',
                  'endTime': '17:00:00',
                  'locationName': 'Văn phòng chính',
                  'address': 'Nha Trang',
                  'locationLatitude': 10.776889,
                  'locationLongitude': 106.700806,
                  'locationRadiusMeters': 100,
                  'checkInOpen': true,
                  'checkIn': {
                    'status': 'Late',
                    'checkTime': '2026-12-09T03:57:30Z',
                    'lateMinutes': 178,
                  },
                },
                {
                  'id': 15,
                  'shiftName': 'Ca tối',
                  'startTime': '18:00:00',
                  'endTime': '21:00:00',
                  'locationName': 'Chi nhánh',
                  'locationLatitude': 12.24,
                  'locationLongitude': 109.19,
                  'locationRadiusMeters': 75,
                  'checkInOpen': true,
                },
              ],
            });
          case '/api/me/attendance/history':
            expect(request.headers['Authorization'], 'Bearer access-2');
            final history = requests.where(
              (item) => item.url.path == '/api/me/attendance/history',
            );
            final query = request.url.queryParameters;
            expect(query.keys.toSet(), {'year', 'month', 'includeMissing'});
            expect(query['includeMissing'], 'true');
            if (history.length > 1) {
              final first = history.first.url.queryParameters;
              final previous = DateTime(
                int.parse(first['year']!),
                int.parse(first['month']!) - 1,
              );
              expect(query, {
                'year': '${previous.year}',
                'month': '${previous.month}',
                'includeMissing': 'true',
              });
              return jsonResponse([]);
            }
            return jsonResponse([
              {
                'workDate':
                    "${query['year']}-${query['month']!.padLeft(2, '0')}-02",
                'shiftName': 'Ca nghỉ đã duyệt',
                'startTime': '08:00:00',
                'endTime': '17:00:00',
                'locationName': 'Văn phòng chính',
                'isOnLeave': true,
                'checkIn': null,
                'checkOut': null,
              },
              {
                'workDate':
                    "${query['year']}-${query['month']!.padLeft(2, '0')}-01",
                'shiftName': 'Ca hành chính',
                'startTime': '08:00:00',
                'endTime': '17:00:00',
                'locationName': 'Văn phòng chính',
                'checkIn': {
                  'status': 'Late',
                  'checkTime': '2026-12-09T01:15:30Z',
                  'lateMinutes': 16,
                },
                'checkOut': null,
              },
            ]);
          case '/api/me/leave-balance':
            return jsonResponse({'year': int.parse(request.url.queryParameters['year']!),
              'allocated': true, 'totalDays': 12, 'usedDays': 2, 'pendingDays': 0,
              'remainingDays': 10, 'availableDays': 10});
          case '/api/requests/leave':
            expect(request.headers['Authorization'], 'Bearer access-2');
            return jsonResponse([]);
          case '/api/me/review-notifications/summary':
            expect(request.method, 'GET');
            expect(
              request.headers['Authorization'],
              isIn(['Bearer access-1', 'Bearer access-2']),
            );
            return jsonResponse({'unread': 0, 'latest': null});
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
    expect(find.byKey(const ValueKey('home-clock')), findsOneWidget);
    expect(find.text('Lê Văn Một'), findsOneWidget);
    expect(find.text('Nhân viên kỹ thuật'), findsOneWidget);
    expect(
      requests.where((request) => request.url.path == '/api/me/schedule'),
      isEmpty,
    );

    await tester.tap(find.byKey(const ValueKey('home-schedule')));
    await tester.pumpAndSettle();
    expect(find.text('Lịch làm việc'), findsOneWidget);
    expect(find.byTooltip('Đăng xuất'), findsNothing);
    expect(find.text('Xin nghỉ phép'), findsNothing);
    expect(find.text('Lịch sử chấm công'), findsNothing);
    expect(find.text('Chấm công'), findsNothing);
    expect(find.text('nv01'), findsNothing);
    expect(find.text('Hôm nay'), findsOneWidget);
    expect(find.text('Ca hành chính'), findsOneWidget);
    expect(find.text('08:00 – 17:00'), findsOneWidget);
    expect(find.text('Nghỉ phép'), findsOneWidget);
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

    await tester.tap(find.byTooltip('Kỳ sau'));
    await tester.pumpAndSettle();
    final nextMonthFrom = DateTime(monthFrom.year, monthFrom.month + 1);
    expect(
      DateTime.parse(requests.last.url.queryParameters['from']!),
      nextMonthFrom,
    );
    await tester.tap(find.text('Hôm nay'));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters, monthQuery);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-history')));
    await tester.pumpAndSettle();
    expect(find.text('Vào 08:15 · Đi muộn (16 phút)'), findsOneWidget);
    expect(find.text('Ra · Chưa ghi nhận'), findsOneWidget);
    expect(find.text('Nghỉ phép'), findsOneWidget);
    expect(find.text('Vào · Chưa ghi nhận'), findsNothing);
    await tester.tap(find.byTooltip('Tháng trước'));
    await tester.pumpAndSettle();
    expect(
      find.text('Chưa có lượt chấm công hoặc ca nghỉ phép trong tháng này.'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-clock')));
    await tester.pumpAndSettle();
    expect(find.text('Vào 10:57 · Đi muộn (2h 58 phút)'), findsOneWidget);
    expect(find.text('Chấm công vào'), findsNothing);
    expect(find.text('Chấm công ra'), findsOneWidget);
    expect(find.text('Vị trí chấm công'), findsOneWidget);
    const geolocator = MethodChannel('flutter.baseflow.com/geolocator');
    final messenger = tester.binding.defaultBinaryMessenger;
    final permission = Completer<int>();
    var permissionGranted = false;
    var latitude = 10.778889;
    messenger.setMockMethodCallHandler(geolocator, (call) async {
      switch (call.method) {
        case 'isLocationServiceEnabled':
          return true;
        case 'checkPermission':
          return permissionGranted ? 2 : 0;
        case 'getCurrentPosition':
          return {
            'latitude': latitude,
            'longitude': 106.700806,
            'accuracy': 7.0,
            'timestamp': DateTime.utc(
              2026,
              12,
              9,
              1,
              20,
            ).millisecondsSinceEpoch,
          };
        case 'requestPermission':
          return permission.future;
        default:
          throw StateError('Unexpected location call ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(geolocator, null));

    await tester.tap(find.text('Chấm công ra'));
    await tester.pump();
    expect(find.text('Đang chờ bạn cấp quyền vị trí…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 26));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa nhận được quyền vị trí'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Chấm công ra'),
          )
          .onPressed,
      isNotNull,
    );

    permission.complete(2);
    await tester.pump();
    expect(
      requests.where((r) => r.url.path == '/api/me/attendance/12'),
      isEmpty,
    );

    permissionGranted = true;
    await tester.ensureVisible(find.text('Lấy vị trí'));
    await tester.tap(find.text('Lấy vị trí'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ngoài vùng chấm công'));
    expect(find.text('Cách điểm 222 m'), findsOneWidget);
    expect(find.textContaining('Bán kính'), findsNothing);

    latitude = 10.776889;
    await tester.ensureVisible(find.text('Lấy lại vị trí'));
    await tester.tap(find.text('Lấy lại vị trí'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Trong vùng chấm công'));
    expect(find.text('Cách điểm 0 m'), findsOneWidget);
    expect(
      requests.where((r) => r.url.path == '/api/me/attendance/12'),
      isEmpty,
    );

    final shiftSelector = find.byType(DropdownButton<int>);
    await tester.ensureVisible(shiftSelector);
    find.byType(DropdownButton<int>);
    await tester.ensureVisible(shiftSelector);
    await tester.pumpAndSettle(); // dòng thêm mới
    await tester.tap(shiftSelector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ca tối · 18:00 – 21:00').last);
    await tester.pumpAndSettle();
    await tester.tap(shiftSelector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ca tối · 18:00 – 21:00').last);
    await tester.pumpAndSettle();
    expect(find.text('Chi nhánh'), findsOneWidget);
    expect(find.text('Chấm công vào'), findsOneWidget);
    expect(find.text('Chấm công ra'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-leave')));
    await tester.pumpAndSettle();
    expect(find.text('Đơn nghỉ phép'), findsOneWidget);
    expect(find.text('Đơn giải trình'), findsOneWidget);
    await tester.tap(find.text('Đơn nghỉ phép'));
    await tester.pumpAndSettle();
    expect(find.text('Xin nghỉ phép'), findsOneWidget);
    expect(find.text('Lê Văn Một'), findsOneWidget);
    expect(find.text('NV001'), findsOneWidget);
    expect(find.text('Phòng Công nghệ thông tin'), findsOneWidget);
    expect(find.text('Còn lại: 10 ngày'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-profile')));
    await tester.pumpAndSettle();
    expect(find.text('NV001'), findsOneWidget);
    await tester.tap(find.text('Đăng xuất'));
    await tester.pumpAndSettle();
    expect(find.text('Đăng nhập nhân viên'), findsOneWidget);
    expect(await session.storage.read(key: api.storageKey), isNull);
  });

  testWidgets(
    'opens on login even with a refresh token from a previous launch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        switch (request.url.path) {
          case '/api/auth/login':
            expect(jsonDecode(request.body), {
              'username': 'nv01@example.test',
              'password': 'demo-password',
            });
            return http.Response(
              jsonEncode({
                'accessToken': 'new-access',
                'refreshToken': 'new-refresh',
              }),
              200,
            );
          case '/api/auth/me':
            expect(request.headers['Authorization'], 'Bearer new-access');
            return http.Response(
              jsonEncode({'username': 'nv01', 'role': 'EMPLOYEE'}),
              200,
            );
          case '/api/auth/logout':
            expect(jsonDecode(request.body), {'refreshToken': 'old-refresh'});
            return http.Response('', 204);
          case '/api/me/review-notifications/summary':
            expect(request.method, 'GET');
            expect(request.headers['Authorization'], 'Bearer new-access');
            return http.Response(
              jsonEncode({'unread': 0, 'latest': null}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          default:
            throw StateError('Unexpected route ${request.url.path}');
        }
      });
      addTearDown(client.close);
      final api = AttendanceApi(
        endpoint: 'https://attendance.test',
        client: client,
      );
      FlutterSecureStorage.setMockInitialValues({
        api.storageKey: 'old-refresh',
      });
      final session = AttendanceSession(api);
      await tester.pumpWidget(AttendanceApp(session: session));
      await tester.pumpAndSettle();

      expect(paths, isEmpty);
      expect(find.text('Đăng nhập nhân viên'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-clock')), findsNothing);

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'nv01@example.test',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'demo-password');
      await tester.ensureVisible(find.text('Đăng nhập'));
      await tester.tap(find.text('Đăng nhập'));
      await tester.pumpAndSettle();

      expect(paths, [
        '/api/auth/login',
        '/api/auth/me',
        '/api/auth/logout',
        '/api/me/review-notifications/summary',
      ]);
      expect(await session.storage.read(key: api.storageKey), 'new-refresh');
      expect(find.byKey(const ValueKey('home-clock')), findsOneWidget);
      expect(find.text('Đăng nhập nhân viên'), findsNothing);
    },
  );

  test(
    'punch sends GPS and assignment only, and exposes geofence errors',
    () async {
      const detail = 'Bạn đang ngoài vùng chấm công.';
      final api = AttendanceApi(
        endpoint: 'https://attendance.test',
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/me/attendance/12');
          expect(request.headers['Authorization'], 'Bearer employee-access');
          expect(jsonDecode(request.body), {
            'checkType': 'OUT',
            'latitude': 10.776889,
            'longitude': 106.700806,
            'isMockLocation': false,
          });
          return http.Response(
            jsonEncode({'detail': detail}),
            422,
            headers: {
              'content-type': 'application/problem+json; charset=utf-8',
            },
          );
        }),
      );
      await expectLater(
        api.punch(
          'employee-access',
          12,
          PunchType.checkOut,
          latitude: 10.776889,
          longitude: 106.700806,
          isMocked: false,
        ),
        throwsA(
          isA<ApiFailure>()
              .having((error) => error.status, 'status', 422)
              .having((error) => error.message, 'message', detail),
        ),
      );
    },
  );
}
