import 'package:material_ui/material_ui.dart';

abstract final class AuthAppearance {
  static const primary = Color(0xFF465B84);
  static const tint = Color(0xFFEBF1F8);
  static const ink = Color(0xFF1F2D46);
  static const muted = Color(0xFF64748B);

  static final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
  );

  static final focusedBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: primary, width: 1.5),
  );

  static final primaryButton = FilledButton.styleFrom(
    backgroundColor: primary,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(48),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );

  static const appTitleStyle = TextStyle(
    color: ink,
    fontWeight: FontWeight.w700,
  );

  static const headingStyle = TextStyle(
    color: ink,
    fontWeight: FontWeight.w700,
    fontSize: 22,
  );
}
