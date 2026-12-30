import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'attendance_api.dart';
import 'clock_page.dart';
import 'employee_home_page.dart';
import 'leave_push.dart';
import 'sign_in_page.dart';

void main() {
  runApp(const AttendanceApp());
}

class AttendanceApp extends StatefulWidget {
  const AttendanceApp({super.key, this.session});
  final AttendanceSession? session;

  @override
  State<AttendanceApp> createState() => _AttendanceAppState();
}

class _AttendanceAppState extends State<AttendanceApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _navigator = GlobalKey<NavigatorState>();
  http.Client? _client;
  late final AttendanceSession _session;
  EmployeeProfile? _profile;
  String? _notice;
  String? _pendingQrEmployeeId;
  bool _clockOpen = false;
  StreamSubscription<RemoteMessage>? _openedPush;
  StreamSubscription<RemoteMessage>? _foregroundPush;

  @override
  void initState() {
    super.initState();
    _session =
        widget.session ??
        AttendanceSession(
          AttendanceApi(
            client: _client = http.Client(),
            endpoint: AttendanceApi.configuredEndpoint,
          ),
        );
    if (supportsAttendanceFcm) unawaited(_connectQrNotifications());
  }

  @override
  void dispose() {
    unawaited(_openedPush?.cancel());
    unawaited(_foregroundPush?.cancel());
    _client?.close();
    super.dispose();
  }

  void _signedOut(String? message) {
    _pendingQrEmployeeId = null;
    setState(() {
      _profile = null;
      _notice = message;
    });
  }

  Future<void> _connectQrNotifications() async {
    try {
      await initializeAttendanceFirebase();
      if (!mounted) return;
      _openedPush = FirebaseMessaging.onMessageOpenedApp.listen(
        _handleQrTap,
        onError: (Object _) {},
      );
      _foregroundPush = FirebaseMessaging.onMessage.listen(
        _showQrNotice,
        onError: (Object _) {},
      );
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (mounted && message != null) _handleQrTap(message);
    } catch (_) {
      // Attendance still opens from the home screen when push is unavailable.
    }
  }

  String? _qrEmployeeId(RemoteMessage message) {
    if (message.data['type'] != 'qr-attendance') return null;
    return switch (message.data['employeeId']) {
      final String id when id.isNotEmpty => id,
      _ => null,
    };
  }

  void _handleQrTap(RemoteMessage message) {
    final employeeId = _qrEmployeeId(message);
    if (!mounted || employeeId == null) return;
    if (_profile == null) {
      _pendingQrEmployeeId = employeeId;
    } else if (_profile!.employeeId == employeeId) {
      unawaited(_openClock());
    }
  }

  void _showQrNotice(RemoteMessage message) {
    final employeeId = _qrEmployeeId(message);
    if (!mounted ||
        employeeId == null ||
        employeeId != _profile?.employeeId ||
        _clockOpen) {
      return;
    }
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          message.notification?.body ?? 'Điểm chấm công đã phát mã QR.',
        ),
        action: SnackBarAction(
          label: 'Chấm công',
          onPressed: () {
            if (_profile?.employeeId == employeeId) unawaited(_openClock());
          },
        ),
      ),
    );
  }

  void _signedIn(EmployeeProfile profile) {
    final pending = _pendingQrEmployeeId;
    _pendingQrEmployeeId = null;
    setState(() {
      _profile = profile;
      _notice = null;
    });
    if (pending != null && pending == profile.employeeId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_profile, profile)) unawaited(_openClock());
      });
    }
  }

  Future<void> _openClock() async {
    final profile = _profile;
    final navigator = _navigator.currentState;
    if (profile == null || navigator == null || _clockOpen) return;
    _clockOpen = true;
    try {
      final expired = await navigator.push<bool>(
        MaterialPageRoute(builder: (_) => ClockPage(session: _session)),
      );
      if (mounted && expired == true && identical(_profile, profile)) {
        _signedOut('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
      }
    } finally {
      _clockOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chấm công',
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1677FF)),
      ),
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_profile case final EmployeeProfile profile) {
      return LeavePush(
        key: ValueKey(profile.username),
        session: _session,
        onMessage: () => _messenger.currentState?.showSnackBar(
          const SnackBar(
            content: Text(
              'Đơn nghỉ phép đã được xử lý. Xem trong mục Xin nghỉ phép.',
            ),
          ),
        ),
        child: EmployeeHomePage(
          session: _session,
          profile: profile,
          onSignedOut: _signedOut,
          onOpenClock: _openClock,
        ),
      );
    }
    return SignInPage(
      session: _session,
      notice: _notice,
      onSignedIn: _signedIn,
    );
  }
}
