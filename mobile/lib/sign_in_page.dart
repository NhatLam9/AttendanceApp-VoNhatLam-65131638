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
  final ValueChanged<String> onSignedIn;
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
      final username = await widget.session.signIn(
        _username.text.trim(),
        _password.text,
      );
      if (mounted) widget.onSignedIn(username);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Chấm công')),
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
                      Text(
                        'Đăng nhập nhân viên',
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 24),
                      if (message != null) ...[
                        Text(
                          message,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        controller: _username,
                        enabled: !_busy,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        maxLength: 50,
                        decoration: const InputDecoration(
                          labelText: 'Tên đăng nhập',
                          border: OutlineInputBorder(),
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
                          border: const OutlineInputBorder(),
                          counterText: '',
                          suffixIcon: IconButton(
                            tooltip: _hidePassword
                                ? 'Hiện mật khẩu'
                                : 'Ẩn mật khẩu',
                            onPressed: () =>
                                setState(() => _hidePassword = !_hidePassword),
                            icon: Icon(
                              _hidePassword
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                          ),
                        ),
                        validator: (value) => value == null || value.isEmpty
                            ? 'Nhập mật khẩu.'
                            : null,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy || retrySeconds > 0 ? null : _signIn,
                        child: Text(_busy ? 'Đang đăng nhập…' : 'Đăng nhập'),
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
