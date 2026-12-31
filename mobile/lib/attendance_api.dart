import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.status, this.retryAfterSeconds});
  final String message;
  final int? status;
  final int? retryAfterSeconds;
}

typedef Tokens = ({String access, String refresh});

typedef LeaveRequestPreview = ({
  int scheduledDays,
  num? availableDays,
  String? warning,
});

class EmployeeProfile {
  EmployeeProfile.fromJson(Map<String, dynamic> json)
    : username = json['username'] as String,
      employeeId = json['employeeId']?.toString(),
      fullName = json['fullName'] as String?,
      employeeCode = json['employeeCode'] as String?,
      positionName = json['positionName'] as String?,
      departmentName = json['departmentName'] as String?;

  final String username;
  final String? employeeId;
  final String? fullName;
  final String? employeeCode;
  final String? positionName;
  final String? departmentName;

  String get displayName {
    final name = fullName?.trim();
    return name == null || name.isEmpty ? username : name;
  }
}

class WorkShift {
  const WorkShift({
    required this.date,
    required this.name,
    required this.start,
    required this.end,
    required this.location,
    this.address,
    this.isOnLeave = false,
  });

  factory WorkShift.fromJson(Map<String, dynamic> json) => WorkShift(
    date: json['workDate'] as String,
    name: json['shiftName'] as String,
    start: json['startTime'] as String,
    end: json['endTime'] as String,
    location: json['locationName'] as String,
    address: json['address'] as String?,
    isOnLeave: json['isOnLeave'] == true,
  );

  final String date;
  final String name;
  final String start;
  final String end;
  final String location;
  final String? address;
  final bool isOnLeave;
}

enum PunchType { checkIn, checkOut }

class AttendancePunch {
  const AttendancePunch(
    this.status,
    this.checkTime,
    this.lateMinutes, {
    this.isAdjusted = false,
  });

  factory AttendancePunch.fromJson(Map<String, dynamic> json) =>
      AttendancePunch(
        json['status'] as String,
        DateTime.parse(json['checkTime'] as String),
        json['lateMinutes'] as int,
        isAdjusted: json['isAdjusted'] == true,
      );

  final String status;
  final DateTime checkTime;
  final int lateMinutes;
  final bool isAdjusted;

  static AttendancePunch? read(Object? value) => value == null
      ? null
      : AttendancePunch.fromJson(value as Map<String, dynamic>);
}

class AttendanceHistoryShift {
  AttendanceHistoryShift.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int?,
      shift = WorkShift.fromJson(json),
      checkIn = AttendancePunch.read(json['checkIn']),
      checkOut = AttendancePunch.read(json['checkOut']);

  final int? id;
  final WorkShift shift;
  final AttendancePunch? checkIn;
  final AttendancePunch? checkOut;
}

class AttendanceShift {
  AttendanceShift.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      name = json['shiftName'] as String,
      start = json['startTime'] as String,
      end = json['endTime'] as String,
      location = json['locationName'] as String,
      address = json['address'] as String?,
      locationLatitude = (json['locationLatitude'] as num).toDouble(),
      locationLongitude = (json['locationLongitude'] as num).toDouble(),
      locationRadiusMeters = json['locationRadiusMeters'] as int,
      checkInOpen = json['checkInOpen'] as bool,
      isOnLeave = json['isOnLeave'] == true,
      checkIn = AttendancePunch.read(json['checkIn']),
      checkOut = AttendancePunch.read(json['checkOut']);

  final int id;
  final String name;
  final String start;
  final String end;
  final String location;
  final String? address;
  final double locationLatitude;
  final double locationLongitude;
  final int locationRadiusMeters;
  final bool checkInOpen;
  final bool isOnLeave;
  AttendancePunch? checkIn;
  AttendancePunch? checkOut;
}

class AttendanceToday {
  AttendanceToday.fromJson(Map<String, dynamic> json)
    : date = json['workDate'] as String,
      requiresQr = json['requiresQr'] as bool,
      shifts = (json['shifts'] as List<dynamic>)
          .map((row) => AttendanceShift.fromJson(row as Map<String, dynamic>))
          .toList();

  final String date;
  final bool requiresQr;
  final List<AttendanceShift> shifts;
}

class RequestHistoryFilter {
  const RequestHistoryFilter({this.keyword = '', this.status, this.from, this.to});

  final String keyword;
  final String? status;
  final String? from;
  final String? to;

  bool get isEmpty => keyword.isEmpty && status == null && from == null && to == null;

  Map<String, String> get query => {
    if (keyword.isNotEmpty) 'keyword': keyword,
    'status': ?status,
    'from': ?from,
    'to': ?to,
  };
}

class LeaveRequest {
  LeaveRequest.fromJson(Map<String, dynamic> json, {String? submittedReason})
    : id = json['id'] as int,
      code = json['requestCode'] as String,
      from = json['fromDate'] as String,
      to = json['toDate'] as String,
      days = json['leaveDays'] as num,
      reason = submittedReason ?? json['reason'] as String,
      status = json['status'] as String,
      rejectReason = json['rejectReason'] as String?;

  final int id;
  final String code;
  final String from;
  final String to;
  final num days;
  final String reason;
  final String status;
  final String? rejectReason;
}

class ExplanationRequest {
  ExplanationRequest.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      code = json['requestCode'] as String,
      workDate = json['workDate'] as String,
      shiftName = json['shiftName'] as String?,
      checkType = json['checkType'] as String,
      requested = DateTime.parse(json['requestedUtc'] as String),
      requestedOut = json['requestedOutUtc'] == null
          ? null
          : DateTime.parse(json['requestedOutUtc'] as String),
      reason = json['reason'] as String,
      status = json['status'] as String,
      rejectReason = json['rejectReason'] as String?;

  final int id;
  final String code;
  final String workDate;
  final String? shiftName;
  final String checkType;
  final DateTime requested;
  final DateTime? requestedOut;
  final String reason;
  final String status;
  final String? rejectReason;
}

class ReviewNotification {
  ReviewNotification.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      title = json['title'] as String,
      content = json['content'] as String,
      created = DateTime.parse(json['createdUtc'] as String),
      isRead = json['isRead'] == true,
      requestCode = json['requestCode'] as String?,
      isShiftReminder =
          json['refType'] == 'shift-reminder' ||
          json['refType'] == 'shift-checkout-reminder';
  final int id;
  final String title;
  final String content;
  final DateTime created;
  final bool isRead;
  final String? requestCode;
  final bool isShiftReminder;
}

typedef ReviewNotificationPage = ({
  List<ReviewNotification> items,
  bool hasMore,
});
typedef ReviewNotificationSummary = ({int unread, ReviewNotification? latest});

typedef LeaveBalance = ({
  int year,
  bool allocated,
  num total,
  num used,
  num pending,
  num remaining,
  num available,
});

typedef ExplanationPageData = ({List<ExplanationRequest> items, int total});
const _explanationPath = '/api/me/explanations';

const _leavePath = '/api/requests/leave';

class AttendanceApi {
  AttendanceApi({required this._client, required this._endpoint});

  final http.Client _client;
  final String _endpoint;

  String get storageKey =>
      'attendance.mobile.refresh.${base64Url.encode(utf8.encode(_endpoint))}';

  static String get configuredEndpoint {
    const endpoint = String.fromEnvironment('API_BASE_URL');
    if (endpoint.isNotEmpty) return endpoint;
    if (!kDebugMode) return '';
    return defaultTargetPlatform == TargetPlatform.android
        ? 'http://10.0.2.2:5175'
        : 'http://127.0.0.1:5175';
  }

  Future<http.Response> _request(
    String method,
    String path, {
    String? access,
    Map<String, Object>? body,
    Map<String, String>? query,
    String accept = 'application/json',
  }) async {
    final base = Uri.tryParse(_endpoint);
    if (base == null ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        (base.scheme != 'https' && !(kDebugMode && base.scheme == 'http'))) {
      throw const ApiFailure('Địa chỉ API chưa được cấu hình đúng.');
    }
    final request =
        http.Request(method, base.resolve(path).replace(queryParameters: query))
          ..followRedirects = false
          ..headers['Accept'] = accept;
    if (access != null) request.headers['Authorization'] = 'Bearer $access';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    late final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      if (method == 'POST' && path.startsWith('/api/me/attendance/')) {
        throw const ApiFailure(
          'Chưa nhận được xác nhận chấm công. Hãy tải lại để kiểm tra kết quả trước khi thử lại.',
        );
      }
      if (method == 'POST' &&
          (path.startsWith('$_leavePath/') || path.startsWith('$_explanationPath/')) &&
          path.endsWith('/cancel')) {
        throw const ApiFailure(
          'Chưa nhận được xác nhận hủy đơn. Hãy tải lại danh sách để kiểm tra.',
        );
      }
      if (method == 'POST' && path == _leavePath) {
        throw const ApiFailure(
          'Chưa nhận được xác nhận gửi đơn. Hãy tải lại danh sách để kiểm tra.',
        );
      }
      throw const ApiFailure('Máy chủ phản hồi chậm. Hãy thử lại.');
    } on http.ClientException {
      throw const ApiFailure(
        'Không kết nối được máy chủ. Hãy kiểm tra backend và địa chỉ API.',
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    if ((path.startsWith('/api/me/attendance') ||
            path.startsWith('/api/auth/password/') ||
            path == _explanationPath ||
            path.startsWith('$_explanationPath/') ||
            path == _leavePath ||
            path.startsWith('$_leavePath/')) &&
        const {400, 404, 409, 422, 503}.contains(response.statusCode)) {
      String? detail;
      try {
        final problem = jsonDecode(utf8.decode(response.bodyBytes));
        if (problem is Map<String, dynamic> && problem['detail'] is String) {
          detail = problem['detail'] as String;
        } else if (path.startsWith('/api/auth/password/') &&
            problem is Map<String, dynamic> &&
            problem['errors'] is Map<String, dynamic>) {
          final errors = problem['errors'] as Map<String, dynamic>;
          for (final value in errors.values) {
            if (value is List && value.isNotEmpty && value.first is String) {
              detail = value.first as String;
              break;
            }
          }
        }
      } on FormatException {
        // A proxy or older backend may return a response without a JSON body.
      }
      if (detail != null && detail.isNotEmpty) {
        throw ApiFailure(detail, status: response.statusCode);
      }
    }
    if (path == '/api/auth/login') {
      final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
      final seconds = retryAfter != null && retryAfter > 0 ? retryAfter : null;
      if (response.statusCode == 423 && seconds != null) {
        throw ApiFailure(
          'Tài khoản tạm khóa đăng nhập. Hãy thử lại sau $seconds giây.',
          status: response.statusCode,
          retryAfterSeconds: seconds,
        );
      }
      if (response.statusCode == 429) {
        throw ApiFailure(
          seconds != null
              ? 'Quá nhiều yêu cầu đăng nhập. Hãy thử lại sau $seconds giây.'
              : 'Quá nhiều yêu cầu đăng nhập. Hãy chờ một lúc rồi thử lại.',
          status: response.statusCode,
          retryAfterSeconds: seconds,
        );
      }
    }
    final message = switch (response.statusCode) {
      401 =>
        path == '/api/auth/login'
            ? 'Tên đăng nhập hoặc mật khẩu không đúng.'
            : 'Phiên đăng nhập đã hết hạn.',
      403 => 'Tài khoản không có quyền sử dụng chức năng này.',
      423 => 'Tài khoản đang bị khóa. Vui lòng liên hệ quản trị viên.',
      _ => 'Máy chủ không thể xử lý yêu cầu. Hãy thử lại.',
    };
    throw ApiFailure(message, status: response.statusCode);
  }

  T _decode<T>(http.Response response, T Function(dynamic) read) {
    try {
      return read(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw const ApiFailure('Dữ liệu từ máy chủ không hợp lệ.');
    } on TypeError {
      throw const ApiFailure('Dữ liệu từ máy chủ không hợp lệ.');
    }
  }

  Tokens _tokens(http.Response response) => _decode(response, (json) {
    final data = json as Map<String, dynamic>;
    final access = data['accessToken'] as String;
    final refresh = data['refreshToken'] as String;
    if (access.isEmpty || refresh.isEmpty) throw const FormatException();
    return (access: access, refresh: refresh);
  });

  Future<Tokens> login(String username, String password) async => _tokens(
    await _request(
      'POST',
      '/api/auth/login',
      body: {'username': username, 'password': password},
    ),
  );

  Future<Tokens> refresh(String token) async => _tokens(
    await _request('POST', '/api/auth/refresh', body: {'refreshToken': token}),
  );

  Future<void> requestPasswordReset(String username, String email) async {
    await _request('POST', '/api/auth/password/forgot', body: {'username': username, 'email': email});
  }

  Future<bool> resetPassword(String username, String code, String password, String confirmation) async =>
      _decode(await _request('POST', '/api/auth/password/reset', body: {
        'username': username, 'code': code, 'newPassword': password, 'confirmPassword': confirmation,
      }), (json) => json['emailQueued'] == true);

  Future<bool> changePassword(String access, String current, String password, String confirmation) async =>
      _decode(await _request('POST', '/api/auth/password/change', access: access, body: {
        'currentPassword': current, 'newPassword': password, 'confirmPassword': confirmation,
      }), (json) => json['emailQueued'] == true);

  Future<EmployeeProfile> employeeProfile(String access) async =>
      _decode(await _request('GET', '/api/auth/me', access: access), (json) {
        final data = json as Map<String, dynamic>;
        if (!const {'EMPLOYEE', 'MANAGER', 'HR'}.contains(data['role'])) {
          throw const ApiFailure(
            'Tài khoản này chưa được phép sử dụng ứng dụng chấm công.',
            status: 403,
          );
        }
        return EmployeeProfile.fromJson(data);
      });

  Future<List<WorkShift>> schedule(
    String access,
    String from,
    String to,
  ) async => _decode(
    await _request(
      'GET',
      '/api/me/schedule',
      access: access,
      query: {'from': from, 'to': to},
    ),
    (json) => (json as List<dynamic>)
        .map((row) => WorkShift.fromJson(row as Map<String, dynamic>))
        .toList(),
  );

  Future<AttendanceToday> attendanceToday(String access) async => _decode(
    await _request('GET', '/api/me/attendance', access: access),
    (json) => AttendanceToday.fromJson(json as Map<String, dynamic>),
  );

  Future<List<AttendanceHistoryShift>> attendanceHistory(
    String access,
    int year,
    int month, {
    bool includeMissing = false,
  }) async => _decode(
    await _request(
      'GET',
      '/api/me/attendance/history',
      access: access,
      query: {
        'year': '$year',
        'month': '$month',
        if (includeMissing) 'includeMissing': 'true',
      },
    ),
    (json) => (json as List<dynamic>)
        .map(
          (row) => AttendanceHistoryShift.fromJson(row as Map<String, dynamic>),
        )
        .toList(),
  );

  Future<Set<int>> pendingExplanationAssignments(String access) async =>
      _decode(
        await _request(
          'GET',
          '$_explanationPath/pending-assignments',
          access: access,
        ),
        (json) => (json as List<dynamic>).cast<int>().toSet(),
      );

  Future<ReviewNotificationPage> reviewNotifications(
    String access,
    int page,
  ) async => _decode(
    await _request(
      'GET',
      '/api/me/review-notifications',
      access: access,
      query: {'page': '$page'},
    ),
    (json) {
      final row = json as Map<String, dynamic>;
      return (
        items: (row['items'] as List<dynamic>)
            .map(
              (item) =>
                  ReviewNotification.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
        hasMore: row['hasMore'] == true,
      );
    },
  );

  Future<ReviewNotificationSummary> reviewNotificationSummary(
    String access,
  ) async => _decode(
    await _request(
      'GET',
      '/api/me/review-notifications/summary',
      access: access,
    ),
    (json) {
      final row = json as Map<String, dynamic>;
      return (
        unread: row['unread'] as int,
        latest: row['latest'] == null
            ? null
            : ReviewNotification.fromJson(
                row['latest'] as Map<String, dynamic>,
              ),
      );
    },
  );

  Future<void> markReviewNotificationRead(String access, int id) async {
    _decode(
      await _request(
        'POST',
        '/api/me/review-notifications/$id/read',
        access: access,
      ),
      (_) => true,
    );
  }

  Future<void> markAllReviewNotificationsRead(String access) async {
    _decode(
      await _request(
        'POST',
        '/api/me/review-notifications/read-all',
        access: access,
      ),
      (_) => true,
    );
  }

  Future<int> explanationReviewNotice(String access) async => _decode(
    await _request('GET', '$_explanationPath/review-notice', access: access),
    (json) => (json as Map<String, dynamic>)['id'] as int,
  );

  Future<LeaveBalance> leaveBalance(String access, int year, {int? month}) async => _decode(
    await _request(
      'GET',
      '/api/me/leave-balance',
      access: access,
      query: {'year': '$year', if (month != null) 'month': '$month'},
    ),
    (json) {
      final row = json as Map<String, dynamic>;
      return (
        year: row['year'] as int,
        allocated: row['allocated'] as bool,
        total: row['totalDays'] as num,
        used: row['usedDays'] as num,
        pending: row['pendingDays'] as num,
        remaining: row['remainingDays'] as num,
        available: row['availableDays'] as num,
      );
    },
  );

  Future<ExplanationPageData> explanations(
    String access,
    int page, {
    RequestHistoryFilter filter = const RequestHistoryFilter(),
  }) async =>
      _decode(
        await _request(
          'GET',
          _explanationPath,
          access: access,
          query: {'page': '$page', ...filter.query},
        ),
        (json) {
          final data = json as Map<String, dynamic>;
          return (
            items: (data['items'] as List<dynamic>)
                .map(
                  (item) =>
                      ExplanationRequest.fromJson(item as Map<String, dynamic>),
                )
                .toList(),
            total: data['total'] as int,
          );
        },
      );

  Future<ExplanationRequest> submitExplanation(
    String access,
    int assignmentId,
    String checkType,
    String requestedTime,
    String reason,
    String evidenceBase64, {
    String? requestedOutTime,
  }) async => _decode(
    await _request(
      'POST',
      _explanationPath,
      access: access,
      body: {
        'assignmentId': assignmentId,
        'checkType': checkType,
        'requestedTime': requestedTime,
        'reason': reason,
        'evidenceBase64': evidenceBase64,
        'requestedOutTime': ?requestedOutTime,
      },
    ),
    (json) => ExplanationRequest.fromJson(json as Map<String, dynamic>),
  );

  Future<AttendancePunch> punch(
    String access,
    int assignmentId,
    PunchType type, {
    required double latitude,
    required double longitude,
    required bool isMocked,
    String? qrCode,
  }) async => _decode(
    await _request(
      'POST',
      '/api/me/attendance/$assignmentId',
      access: access,
      body: {
        'checkType': type == PunchType.checkIn ? 'IN' : 'OUT',
        'latitude': latitude,
        'longitude': longitude,
        'isMockLocation': isMocked,
        'qrCode': ?qrCode,
      },
    ),
    (json) => AttendancePunch.fromJson(json as Map<String, dynamic>),
  );

  Future<Uint8List> downloadLeavePdf(String access, int requestId) =>
      _downloadRequestPdf(access, '$_leavePath/$requestId/pdf');

  Future<Uint8List> downloadExplanationPdf(String access, int requestId) =>
      _downloadRequestPdf(access, '$_explanationPath/$requestId/pdf');

  Future<Uint8List> _downloadRequestPdf(String access, String path) async {
    final response = await _request(
      'GET',
      path,
      access: access,
      accept: 'application/pdf, application/problem+json',
    );
    final bytes = response.bodyBytes;
    if (response.headers['content-type']?.split(';').first.trim() !=
            'application/pdf' ||
        bytes.length < 5 ||
        ascii.decode(bytes.take(5).toList(), allowInvalid: true) != '%PDF-') {
      throw const ApiFailure('Tệp PDF từ máy chủ không hợp lệ.');
    }
    return bytes;
  }

  Future<LeaveRequest> cancelLeave(String access, int requestId) async =>
      _decode(
        await _request('POST', '$_leavePath/$requestId/cancel', access: access),
        (json) => LeaveRequest.fromJson(json as Map<String, dynamic>),
      );

  Future<ExplanationRequest> cancelExplanation(String access, int requestId) async =>
      _decode(
        await _request('POST', '$_explanationPath/$requestId/cancel', access: access),
        (json) => ExplanationRequest.fromJson(json as Map<String, dynamic>),
      );

  Future<List<LeaveRequest>> leaveRequests(
    String access, {
    RequestHistoryFilter filter = const RequestHistoryFilter(),
  }) async => _decode(
    await _request('GET', _leavePath, access: access, query: filter.isEmpty ? null : filter.query),
    (json) => (json as List<dynamic>)
        .map((row) => LeaveRequest.fromJson(row as Map<String, dynamic>))
        .toList(),
  );

  Future<LeaveRequestPreview> previewLeave(String access, String from, String to) async =>
      _decode(
        await _request('GET', '$_leavePath/preview', access: access,
          query: {'fromDate': from, 'toDate': to}),
        (json) {
          final row = json as Map<String, dynamic>;
          return (
            scheduledDays: row['scheduledDays'] as int,
            availableDays: row['availableDays'] as num?,
            warning: row['warning'] as String?,
          );
        },
      );

  Future<LeaveRequest> submitLeave(
    String access,
    String from,
    String to,
    String reason,
  ) async => _decode(
    await _request(
      'POST',
      _leavePath,
      access: access,
      body: {'fromDate': from, 'toDate': to, 'reason': reason},
    ),
    (json) => LeaveRequest.fromJson(
      json as Map<String, dynamic>,
      submittedReason: reason,
    ),
  );

  Future<void> registerPushDevice(
    String access,
    String installationId,
    String platform,
  ) async {
    await _request(
      'PUT',
      '/api/me/push-device',
      access: access,
      body: {'installationId': installationId, 'platform': platform},
    );
  }

  Future<void> logout(String token) async {
    await _request('POST', '/api/auth/logout', body: {'refreshToken': token});
  }
}

class AttendanceSession {
  AttendanceSession(this.api, {this.storage = const FlutterSecureStorage()});
  final AttendanceApi api;
  final FlutterSecureStorage storage;
  Tokens? _current;

  Future<void> _store(Tokens tokens) async {
    await storage.write(key: api.storageKey, value: tokens.refresh);
    _current = tokens;
  }

  Future<EmployeeProfile> signIn(String username, String password) async {
    final tokens = await api.login(username, password);
    try {
      final profile = await api.employeeProfile(tokens.access);
      final previous = await storage.read(key: api.storageKey);
      await _store(tokens);
      if (previous != null && previous != tokens.refresh) {
        unawaited(_revokeBestEffort(previous));
      }
      return profile;
    } catch (_) {
      await _revokeBestEffort(tokens.refresh);
      rethrow;
    }
  }

  Future<void> _revokeBestEffort(String refresh) async {
    try {
      await api.logout(refresh);
    } on ApiFailure {
      // A failed revocation does not change the result of the new login.
    }
  }

  Future<List<WorkShift>> schedule(String from, String to) =>
      _authorized((access) => api.schedule(access, from, to));

  Future<AttendanceToday> attendanceToday() => _authorized(api.attendanceToday);

  Future<List<AttendanceHistoryShift>> attendanceHistory(
    int year,
    int month, {
    bool includeMissing = false,
  }) => _authorized(
    (access) => api.attendanceHistory(
      access,
      year,
      month,
      includeMissing: includeMissing,
    ),
  );

  Future<Set<int>> pendingExplanationAssignments() =>
      _authorized(api.pendingExplanationAssignments);
  Future<ReviewNotificationPage> reviewNotifications(int page) =>
      _authorized((access) => api.reviewNotifications(access, page));
  Future<ReviewNotificationSummary> reviewNotificationSummary() =>
      _authorized(api.reviewNotificationSummary);
  Future<void> markReviewNotificationRead(int id) =>
      _authorized((access) => api.markReviewNotificationRead(access, id));
  Future<void> markAllReviewNotificationsRead() =>
      _authorized(api.markAllReviewNotificationsRead);
  Future<int> explanationReviewNotice() =>
      _authorized(api.explanationReviewNotice);

  Future<LeaveBalance> leaveBalance(int year, {int? month}) =>
      _authorized((access) => api.leaveBalance(access, year, month: month));

  Future<ExplanationPageData> explanations(
    int page, {
    RequestHistoryFilter filter = const RequestHistoryFilter(),
  }) => _authorized((access) => api.explanations(access, page, filter: filter));

  Future<ExplanationRequest> submitExplanation(
    int assignmentId,
    String checkType,
    String requestedTime,
    String reason,
    String evidenceBase64, {
    String? requestedOutTime,
  }) => _authorized(
    (access) => api.submitExplanation(
      access,
      assignmentId,
      checkType,
      requestedTime,
      reason,
      evidenceBase64,
      requestedOutTime: requestedOutTime,
    ),
  );

  Future<AttendancePunch> punch(
    int assignmentId,
    PunchType type, {
    required double latitude,
    required double longitude,
    required bool isMocked,
    String? qrCode,
  }) => _authorized(
    (access) => api.punch(
      access,
      assignmentId,
      type,
      latitude: latitude,
      longitude: longitude,
      isMocked: isMocked,
      qrCode: qrCode,
    ),
  );

  Future<Uint8List> downloadLeavePdf(int requestId) =>
      _authorized((access) => api.downloadLeavePdf(access, requestId));

  Future<LeaveRequest> cancelLeave(int requestId) =>
      _authorized((access) => api.cancelLeave(access, requestId));

  Future<Uint8List> downloadExplanationPdf(int requestId) =>
      _authorized((access) => api.downloadExplanationPdf(access, requestId));

  Future<ExplanationRequest> cancelExplanation(int requestId) =>
      _authorized((access) => api.cancelExplanation(access, requestId));

  Future<List<LeaveRequest>> leaveRequests({
    RequestHistoryFilter filter = const RequestHistoryFilter(),
  }) => _authorized((access) => api.leaveRequests(access, filter: filter));

  Future<LeaveRequest> submitLeave(String from, String to, String reason) =>
      _authorized((access) => api.submitLeave(access, from, to, reason));

  Future<LeaveRequestPreview> previewLeave(String from, String to) =>
      _authorized((access) => api.previewLeave(access, from, to));

  Future<void> registerPushDevice(String installationId, String platform) =>
      _authorized(
        (access) => api.registerPushDevice(access, installationId, platform),
      );

  Future<void> requestPasswordReset(String username, String email) =>
      api.requestPasswordReset(username, email);

  Future<bool> resetPassword(String username, String code, String password, String confirmation) =>
      api.resetPassword(username, code, password, confirmation);

  Future<bool> changePassword(String current, String password, String confirmation) async {
    final queued = await _authorized((access) => api.changePassword(access, current, password, confirmation));
    await signOut();
    return queued;
  }

  Future<T> _authorized<T>(Future<T> Function(String access) request) async {
    final tokens = _current;
    if (tokens == null) {
      throw const ApiFailure('Phiên đăng nhập đã hết hạn.', status: 401);
    }
    try {
      return await request(tokens.access);
    } on ApiFailure catch (error) {
      if (error.status != 401) rethrow;
    }

    try {
      final fresh = await api.refresh(tokens.refresh);
      await _store(fresh);
      return await request(fresh.access);
    } on ApiFailure catch (error) {
      if (error.status == 401 || error.status == 403) await signOut();
      rethrow;
    }
  }

  Future<bool> signOut() async {
    final refresh =
        _current?.refresh ?? await storage.read(key: api.storageKey);
    _current = null;
    await storage.delete(key: api.storageKey);
    if (refresh == null) return true;
    try {
      await api.logout(refresh);
      return true;
    } on ApiFailure {
      return false;
    }
  }
}
