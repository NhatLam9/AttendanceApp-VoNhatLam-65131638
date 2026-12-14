import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'attendance_api.dart';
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
  http.Client? _client;
  late final AttendanceSession _session;
  EmployeeProfile? _profile;
  String? _notice;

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
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  void _signedOut(String? message) {
    setState(() {
      _profile = null;
      _notice = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chấm công',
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
        ),
      );
    }
    return SignInPage(
      session: _session,
      notice: _notice,
      onSignedIn: (profile) => setState(() {
        _profile = profile;
        _notice = null;
      }),
    );
  }
}
