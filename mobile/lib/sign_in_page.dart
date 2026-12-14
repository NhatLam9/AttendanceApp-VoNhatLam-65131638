import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';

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

    const primarySlate = Color(0xFF465B84);
    const softIceTint = Color(0xFFEBF1F8);
    const textDark = Color(0xFF1F2D46);
    const textMuted = Color(0xFF64748B);
    const borderColor = Color(0xFFE2E8F0);

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: borderColor),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: primarySlate, width: 1.5),
    );

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        title: const Text(
          'Chấm công',
          style: TextStyle(color: textDark, fontWeight: FontWeight.w700),
        ),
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
                            color: softIceTint,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.check_circle_outline_rounded,
                            color: primarySlate,
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Đăng nhập nhân viên',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: textDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Hệ thống chấm công nội bộ',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: textMuted),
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
                        maxLength: 50,
                        decoration: InputDecoration(
                          labelText: 'Tên đăng nhập',
                          hintText: 'Nhập tên đăng nhập',
                          prefixIcon: const Icon(Icons.person_outline),
                          border: inputBorder,
                          enabledBorder: inputBorder,
                          focusedBorder: focusedBorder,
                          counterText: '',
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập tên đăng nhập.'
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
                          border: inputBorder,
                          enabledBorder: inputBorder,
                          focusedBorder: focusedBorder,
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
                        style: FilledButton.styleFrom(
                          backgroundColor: primarySlate,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _busy || retrySeconds > 0 ? null : _signIn,
                        child: Text(
                          _busy
                              ? 'Đang đăng nhập…'
                              : retrySeconds > 0
                              ? 'Thử lại sau ${retrySeconds}s'
                              : 'Đăng nhập',
                        ),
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
