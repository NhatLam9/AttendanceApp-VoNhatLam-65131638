import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.status});
  final String message;
  final int? status;
}

typedef Tokens = ({String access, String refresh});

class WorkShift {
  const WorkShift({
    required this.date,
    required this.name,
    required this.start,
    required this.end,
    required this.location,
    this.address,
  });

  factory WorkShift.fromJson(Map<String, dynamic> json) => WorkShift(
    date: json['workDate'] as String,
    name: json['shiftName'] as String,
    start: json['startTime'] as String,
    end: json['endTime'] as String,
    location: json['locationName'] as String,
    address: json['address'] as String?,
  );

  final String date;
  final String name;
  final String start;
  final String end;
  final String location;
  final String? address;
}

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
    Map<String, String>? body,
    Map<String, String>? query,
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
          ..headers['Accept'] = 'application/json';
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
      throw const ApiFailure('Máy chủ phản hồi chậm. Hãy thử lại.');
    } on http.ClientException {
      throw const ApiFailure(
        'Không kết nối được máy chủ. Hãy kiểm tra backend và địa chỉ API.',
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    final message = switch (response.statusCode) {
      401 =>
        path == '/api/auth/login'
            ? 'Tên đăng nhập hoặc mật khẩu không đúng.'
            : 'Phiên đăng nhập đã hết hạn.',
      403 => 'Bạn không có quyền xem lịch làm việc.',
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

  Future<String> employeeName(String access) async =>
      _decode(await _request('GET', '/api/auth/me', access: access), (json) {
        final data = json as Map<String, dynamic>;
        if (data['role'] != 'EMPLOYEE') {
          throw const ApiFailure(
            'Ứng dụng lịch làm việc dành cho tài khoản Nhân viên.',
            status: 403,
          );
        }
        return data['username'] as String;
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

  Future<String> signIn(String username, String password) async {
    final tokens = await api.login(username, password);
    try {
      final name = await api.employeeName(tokens.access);
      await _store(tokens);
      return name;
    } catch (_) {
      try {
        await api.logout(tokens.refresh);
      } on ApiFailure {
        // The original failure determines the message shown on the sign-in page.
      }
      rethrow;
    }
  }

  Future<String?> restore() async {
    final saved = await storage.read(key: api.storageKey);
    if (saved == null) return null;
    try {
      final tokens = await api.refresh(saved);
      await _store(tokens);
      return await api.employeeName(tokens.access);
    } on ApiFailure catch (error) {
      if (error.status != 401 && error.status != 403) rethrow;
      await signOut();
      return null;
    }
  }

  Future<List<WorkShift>> schedule(String from, String to) async {
    final tokens = _current;
    if (tokens == null) {
      throw const ApiFailure('Phiên đăng nhập đã hết hạn.', status: 401);
    }
    try {
      return await api.schedule(tokens.access, from, to);
    } on ApiFailure catch (error) {
      if (error.status != 401) rethrow;
    }

    try {
      final fresh = await api.refresh(tokens.refresh);
      await _store(fresh);
      return await api.schedule(fresh.access, from, to);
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
