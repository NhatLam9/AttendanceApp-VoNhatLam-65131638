import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum NotificationStatusType {
  rejected('Từ chối', Color(0xFFD6453A), Color(0xFFF6DDD8)),
  approved('Đã duyệt', Color(0xFF1E8E3E), Color(0xFFE0F2E5)),
  pending('Chờ duyệt', Color(0xFFD97706), Color(0xFFFEF0D9)),
  info('Thông tin', Color(0xFF1E449B), Color(0xFFE3EAF8));

  const NotificationStatusType(this.label, this.accent, this.softBackground);

  final String label;
  final Color accent;
  final Color softBackground;

  static NotificationStatusType fromReviewMessage(String message) {
    final text = message.toLowerCase();
    if (text.contains('bị từ chối')) return rejected;
    if (text.contains('đã được duyệt') || text.contains('đã được phê duyệt')) {
      return approved;
    }
    if (text.contains('chờ duyệt')) return pending;
    return info;
  }
}

class StatusNotificationDialog extends StatelessWidget {
  const StatusNotificationDialog({
    super.key,
    required this.type,
    required this.title,
    required this.message,
    this.code,
    this.messageIcon = Icons.info_outline,
  });

  final NotificationStatusType type;
  final String title;
  final String message;
  final String? code;
  final IconData messageIcon;

  static Future<void> show(
    BuildContext context, {
    required NotificationStatusType type,
    required String title,
    required String message,
    String? code,
    IconData messageIcon = Icons.info_outline,
  }) => showDialog<void>(
    context: context,
    builder: (_) => StatusNotificationDialog(
      type: type,
      title: title,
      message: message,
      code: code,
      messageIcon: messageIcon,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = MediaQuery.sizeOf(context).width < 380 ? 16.0 : 28.0;
    final requestCode = code?.trim();
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: inset, vertical: 20),
      constraints: const BoxConstraints(maxWidth: 400),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 27,
              backgroundColor: type.softBackground,
              foregroundColor: type.accent,
              child: const Icon(Icons.notifications_active_outlined, size: 28),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: type.softBackground,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Text(
                  type.label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: type.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(messageIcon, color: type.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(message, style: theme.textTheme.bodyMedium),
                ),
              ],
            ),
            if (requestCode != null && requestCode.isNotEmpty) ...[
              const SizedBox(height: 14),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  border: Border.all(color: const Color(0xFFD1D5DB)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 2),
                  child: Row(
                    children: [
                      Expanded(child: Text('Mã đơn: $requestCode')),
                      IconButton(
                        tooltip: 'Sao chép mã đơn',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: requestCode),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Đã sao chép mã đơn')),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Xem lại tại biểu tượng chuông thông báo trên Trang chủ.',
                style: theme.textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1E449B),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Đóng'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
