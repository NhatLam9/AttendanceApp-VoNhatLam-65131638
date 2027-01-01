import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'auth_appearance.dart';
import 'password_page.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({
    super.key,
    required this.session,
    required this.onSignedIn,
    this.notice,
  });
  final AttendanceSession session;
  final ValueChanged<EmployeeProfile> onSignedIn;
  final String? notice;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;
  DateTime? _loginAvailableAt;
  int? _cooldownStatus;
  Timer? _cooldownTimer;

  int get _retrySeconds {
    final availableAt = _loginAvailableAt;
    if (availableAt == null) return 0;
    final milliseconds = availableAt.difference(DateTime.now()).inMilliseconds;
    return milliseconds > 0 ? (milliseconds + 999) ~/ 1000 : 0;
  }

  void _startCooldown(int seconds, int? status) {
    _cooldownTimer?.cancel();
    setState(() {
      _loginAvailableAt = DateTime.now().add(Duration(seconds: seconds));
      _cooldownStatus = status;
    });
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        if (_retrySeconds == 0) {
          _loginAvailableAt = null;
          _cooldownStatus = null;
          timer.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || _retrySeconds > 0 || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final profile = await widget.session.signIn(
        _username.text.trim(),
        _password.text,
      );
      if (mounted) widget.onSignedIn(profile);
    } catch (error) {
      if (!mounted) return;
      if (error case ApiFailure(
        retryAfterSeconds: final int seconds,
        :final status,
      )) {
        _startCooldown(seconds, status);
      } else {
        setState(
          () => _error = error is ApiFailure
              ? error.message
              : 'Không thể lưu phiên đăng nhập trên thiết bị.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recoverPassword() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PasswordPage(
          session: widget.session,
          email: _username.text.contains('@') ? _username.text.trim() : '',
        ),
      ),
    );
    if (mounted && result != null) {
      _password.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(passwordChangedMessage(result))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final retrySeconds = _retrySeconds;
    final cooldownReason = _cooldownStatus == 423
        ? 'Tài khoản tạm khóa đăng nhập.'
        : 'Quá nhiều yêu cầu đăng nhập.';
    final message = retrySeconds > 0
        ? '$cooldownReason Hãy thử lại sau $retrySeconds giây.'
        : _error ?? widget.notice;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        title: const Text('Chấm công', style: AuthAppearance.appTitleStyle),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AuthAppearance.tint,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.check_circle_outline_rounded,
                            color: AuthAppearance.primary,
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Đăng nhập nhân viên',
                        textAlign: TextAlign.center,
                        style: AuthAppearance.headingStyle,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Hệ thống chấm công nội bộ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: AuthAppearance.muted,
                        ),
                      ),
                      const SizedBox(height: 28),
                      if (message != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer.withValues(
                              alpha: 0.35,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            message,
                            style: TextStyle(
                              color: theme.colorScheme.error,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        controller: _username,
                        enabled: !_busy,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        maxLength: 150,
                        decoration: InputDecoration(
                          labelText: 'Tên đăng nhập hoặc email',
                          hintText: 'Nhập tên đăng nhập hoặc email',
                          prefixIcon: const Icon(Icons.person_outline),
                          border: AuthAppearance.inputBorder,
                          enabledBorder: AuthAppearance.inputBorder,
                          focusedBorder: AuthAppearance.focusedBorder,
                          counterText: '',
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập tên đăng nhập hoặc email.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _password,
                        enabled: !_busy,
                        obscureText: _hidePassword,
                        autofillHints: const [AutofillHints.password],
                        maxLength: 128,
                        onFieldSubmitted: (_) => _signIn(),
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: AuthAppearance.inputBorder,
                          enabledBorder: AuthAppearance.inputBorder,
                          focusedBorder: AuthAppearance.focusedBorder,
                          counterText: '',
                          suffixIcon: IconButton(
                            tooltip: _hidePassword
                                ? 'Hiện mật khẩu'
                                : 'Ẩn mật khẩu',
                            onPressed: () =>
                                setState(() => _hidePassword = !_hidePassword),
                            icon: Icon(
                              _hidePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) => value == null || value.isEmpty
                            ? 'Nhập mật khẩu.'
                            : null,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        style: AuthAppearance.primaryButton,
                        onPressed: _busy || retrySeconds > 0 ? null : _signIn,
                        child: Text(
                          _busy
                              ? 'Đang đăng nhập…'
                              : retrySeconds > 0
                              ? 'Thử lại sau ${retrySeconds}s'
                              : 'Đăng nhập',
                        ),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _recoverPassword,
                        child: const Text('Quên mật khẩu'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
