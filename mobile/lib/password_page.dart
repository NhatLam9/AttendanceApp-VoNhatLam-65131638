import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'auth_appearance.dart';

String passwordChangedMessage(bool emailQueued) => emailQueued
    ? 'Đã cập nhật mật khẩu. Hãy đăng nhập lại.'
    : 'Đã cập nhật mật khẩu. Email thông báo chưa được xếp hàng. Hãy đăng nhập lại.';

class PasswordPage extends StatefulWidget {
  const PasswordPage({
    super.key,
    required this.session,
    this.change = false,
    this.username = '',
  });

  final AttendanceSession session;
  final bool change;
  final String username;

  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  final _form = GlobalKey<FormState>();
  late final _username = TextEditingController(text: widget.username);
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _reset = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _username,
      _email,
      _code,
      _current,
      _password,
      _confirmation,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!widget.change && !_reset) {
        await widget.session.requestPasswordReset(
          _username.text.trim(),
          _email.text.trim(),
        );
        if (mounted) setState(() => _reset = true);
      } else {
        final emailQueued = widget.change
            ? await widget.session.changePassword(
                _current.text,
                _password.text,
                _confirmation.text,
              )
            : await widget.session.resetPassword(
                _username.text.trim(),
                _code.text.trim(),
                _password.text,
                _confirmation.text,
              );
        if (mounted) {
          setState(() => _busy = false);
          Navigator.of(context).pop(emailQueued);
        }
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Không thể xử lý yêu cầu lúc này. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller,
    String? Function(String) validate, {
    required IconData icon,
    int maxLength = 128,
    bool password = false,
    TextInputType? keyboardType,
    String? autofill,
  }) => TextFormField(
    key: ValueKey(label),
    controller: controller,
    enabled: !_busy,
    obscureText: password,
    keyboardType: keyboardType,
    autocorrect: false,
    enableSuggestions: !password && keyboardType != TextInputType.emailAddress,
    autofillHints: autofill == null ? null : [autofill],
    maxLength: maxLength,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      border: AuthAppearance.inputBorder,
      enabledBorder: AuthAppearance.inputBorder,
      focusedBorder: AuthAppearance.focusedBorder,
      counterText: '',
    ),
    validator: (value) => validate(value ?? ''),
  );

  @override
  Widget build(BuildContext context) {
    final title = widget.change
        ? 'Đổi mật khẩu'
        : _reset
        ? 'Đặt lại mật khẩu'
        : 'Quên mật khẩu';
    final askForCode = !widget.change && !_reset;
    final theme = Theme.of(context);
    final instructions = askForCode
        ? 'Nhập tên đăng nhập và email đã đăng ký để nhận mã đặt lại.'
        : widget.change
        ? null
        : 'Nếu thông tin khớp với hồ sơ, mã sẽ được gửi đến email đã đăng ký. Mã có hiệu lực 15 phút.';
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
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
                      spacing: 12,
                      children: [
                        Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: AuthAppearance.tint,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Icon(
                              askForCode
                                  ? Icons.mail_outline
                                  : Icons.lock_reset,
                              color: AuthAppearance.primary,
                              size: 32,
                            ),
                          ),
                        ),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: AuthAppearance.headingStyle,
                        ),
                        if (instructions != null)
                          Text(
                            instructions,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              color: AuthAppearance.muted,
                            ),
                          ),
                        const SizedBox(height: 4),
                        if (askForCode) ...[
                          _field(
                            'Tên đăng nhập',
                            _username,
                            (value) => value.trim().isEmpty
                                ? 'Nhập tên đăng nhập.'
                                : null,
                            maxLength: 50,
                            autofill: AutofillHints.username,
                            icon: Icons.person_outline,
                          ),
                          _field(
                            'Email đăng ký',
                            _email,
                            (value) => value.trim().contains('@')
                                ? null
                                : 'Nhập email đăng ký hợp lệ.',
                            maxLength: 150,
                            keyboardType: TextInputType.emailAddress,
                            autofill: AutofillHints.email,
                            icon: Icons.mail_outline,
                          ),
                        ] else ...[
                          if (widget.change)
                            _field(
                              'Mật khẩu hiện tại',
                              _current,
                              (value) => value.isEmpty
                                  ? 'Nhập mật khẩu hiện tại.'
                                  : null,
                              password: true,
                              autofill: AutofillHints.password,
                              icon: Icons.lock_outline,
                            )
                          else ...[
                            _field(
                              'Mã đặt lại',
                              _code,
                              (value) =>
                                  RegExp(r'^[a-fA-F0-9]{64}$')
                                      .hasMatch(value.trim())
                                  ? null
                                  : 'Nhập mã gồm 64 ký tự từ email.',
                              maxLength: 80,
                              autofill: AutofillHints.oneTimeCode,
                              icon: Icons.pin_outlined,
                            ),
                          ],
                          _field(
                            'Mật khẩu mới',
                            _password,
                            (value) => value.length < 8 || value.trim().isEmpty
                                ? 'Mật khẩu mới phải có ít nhất 8 ký tự.'
                                : null,
                            password: true,
                            autofill: AutofillHints.newPassword,
                            icon: Icons.lock_outline,
                          ),
                          _field(
                            'Xác nhận mật khẩu mới',
                            _confirmation,
                            (value) => value == _password.text
                                ? null
                                : 'Xác nhận mật khẩu không khớp.',
                            password: true,
                            autofill: AutofillHints.newPassword,
                            icon: Icons.lock_outline,
                          ),
                        ],
                        if (_error case final String error)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.errorContainer
                                  .withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              error,
                              style: TextStyle(
                                color: theme.colorScheme.error,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          style: AuthAppearance.primaryButton,
                          child: Text(
                            _busy
                                ? 'Đang xử lý…'
                                : askForCode
                                ? 'Gửi mã'
                                : 'Lưu mật khẩu',
                          ),
                        ),
                        if (_reset)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                    _reset = false;
                                    _error = null;
                                    _code.clear();
                                  }),
                            child: const Text('Yêu cầu mã mới'),
                          ),
                      ],
                    ),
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
