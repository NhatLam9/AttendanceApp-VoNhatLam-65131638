import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'attendance_api.dart';
import 'schedule_page.dart';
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
  http.Client? _client;
  late final AttendanceSession _session;
  String? _username;
  String? _notice;
  String? _restoreError;
  bool _restoring = true;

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
    _restore();
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final username = await _session.restore();
      if (mounted) setState(() => _username = username);
    } catch (error) {
      if (mounted) {
        setState(
          () => _restoreError = error is ApiFailure
              ? error.message
              : 'Không thể đọc phiên đăng nhập trên thiết bị.',
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _signedOut(String? message) {
    setState(() {
      _username = null;
      _notice = message;
    });
  }

  Future<void> _clearStoredSession() async {
    setState(() => _restoring = true);
    try {
      final revoked = await _session.signOut();
      if (mounted) {
        setState(() {
          _restoreError = null;
          _notice = revoked ? null : 'Đã xóa phiên trên thiết bị.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _restoreError = 'Không thể xóa phiên trên thiết bị. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chấm công',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1677FF)),
      ),
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_restoring || _restoreError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chấm công')),
        body: Center(
          child: _restoring
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_restoreError!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          setState(() {
                            _restoreError = null;
                            _restoring = true;
                          });
                          _restore();
                        },
                        child: const Text('Thử lại'),
                      ),
                      TextButton(
                        onPressed: _clearStoredSession,
                        child: const Text('Đăng nhập lại'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }
    if (_username case final String username) {
      return SchedulePage(
        session: _session,
        username: username,
        onSignedOut: _signedOut,
      );
    }
    return SignInPage(
      session: _session,
      notice: _notice,
      onSignedIn: (username) => setState(() {
        _username = username;
        _notice = null;
      }),
    );
  }
}
