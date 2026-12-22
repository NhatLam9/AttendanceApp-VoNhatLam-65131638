import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'password_page.dart';

class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar({super.key, required this.profile, this.onBlue = false});

  final EmployeeProfile profile;
  final bool onBlue;

  @override
  Widget build(BuildContext context) {
    final words = profile.displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);
    final initials = words.map((word) => word.characters.first).toList();
    final label = switch (initials) {
      [] => '?',
      [final only] => only,
      _ => '${initials.first}${initials.last}',
    };
    return CircleAvatar(
      radius: 26,
      backgroundColor: onBlue
          ? const Color(0xFFBFE4FA)
          : const Color(0xFFE2F1FB),
      foregroundColor: const Color(0xFF074C7A),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class EmployeeProfilePage extends StatefulWidget {
  const EmployeeProfilePage({
    super.key,
    required this.session,
    required this.profile,
    required this.onSignedOut,
  });

  final AttendanceSession session;
  final EmployeeProfile profile;
  final ValueChanged<String?> onSignedOut;

  @override
  State<EmployeeProfilePage> createState() => _EmployeeProfilePageState();
}

class _EmployeeProfilePageState extends State<EmployeeProfilePage> {
  bool _signingOut = false;
  String? _error;

  Future<void> _logout() async {
    if (_signingOut) return;
    setState(() {
      _signingOut = true;
      _error = null;
    });
    try {
      final revoked = await widget.session.signOut();
      if (mounted) {
        widget.onSignedOut(
          revoked
              ? null
              : 'Đã đăng xuất trên thiết bị. Máy chủ chưa xác nhận đóng phiên.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không thể xóa phiên đăng nhập. Hãy thử lại.');
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _changePassword() async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PasswordPage(session: widget.session, change: true),
    ));
    if (mounted && result != null) widget.onSignedOut(passwordChangedMessage(result));
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_signingOut,
      child: Scaffold(
        appBar: AppBar(title: const Text('Hồ sơ nhân viên')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: EmployeeAvatar(profile: profile),
                      title: Text(profile.displayName),
                      subtitle: Text(profile.positionName ?? 'Nhân viên'),
                    ),
                    ListTile(
                      title: const Text('Tên đăng nhập'),
                      subtitle: Text(profile.username),
                    ),
                    if (profile.employeeCode case final String code)
                      ListTile(
                        title: const Text('Mã nhân viên'),
                        subtitle: Text(code),
                      ),
                    if (profile.departmentName case final String department)
                      ListTile(
                        title: const Text('Phòng ban'),
                        subtitle: Text(department),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: _signingOut ? null : _changePassword,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Đổi mật khẩu'),
              ),
              OutlinedButton.icon(
                onPressed: _signingOut ? null : _logout,
                icon: const Icon(Icons.logout),
                label: Text(_signingOut ? 'Đang đăng xuất…' : 'Đăng xuất'),
              ),
              if (_error case final String message)
                Text(message, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ),
        ),
      ),
    );
  }
}
