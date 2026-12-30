import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'attendance_history_page.dart';
import 'employee_profile_page.dart';
import 'requests_menu_page.dart';
import 'review_notifications_page.dart';
import 'leave_push.dart';
import 'schedule_page.dart';

class EmployeeHomePage extends StatelessWidget {
  const EmployeeHomePage({
    super.key,
    required this.session,
    required this.profile,
    required this.onSignedOut,
    required this.onOpenClock,
  });

  final AttendanceSession session;
  final EmployeeProfile profile;
  final ValueChanged<String?> onSignedOut;
  final VoidCallback onOpenClock;

  static const _blue = Color(0xFF086BAA);
  static const _ink = Color(0xFF152B42);

  Future<void> _open(BuildContext context, WidgetBuilder builder) async {
    final result = await Navigator.of(context)
        .push<Object>(MaterialPageRoute(builder: builder));
    if (!context.mounted) return;
    if (result == true) {
      onSignedOut('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
    } else if (result case (notice: final String? message)) {
      onSignedOut(message);
    }
  }

  void _schedule(BuildContext context) => _open(
    context,
    (routeContext) => SchedulePage(
      session: session,
      onSessionExpired: () => Navigator.of(routeContext).pop(true),
    ),
  );

  void _profile(BuildContext context) => _open(
    context,
    (routeContext) => EmployeeProfilePage(
      session: session,
      profile: profile,
      onSignedOut: (message) =>
          Navigator.of(routeContext).pop((notice: message)),
    ),
  );

  void _leave(BuildContext context) =>
      _open(context, (_) => RequestsMenuPage(session: session, profile: profile));

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final compact = size.width < 380 || size.height < 680;
    final inset = compact ? 14.0 : 20.0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5FA),
        bottomNavigationBar: NavigationBar(
          backgroundColor: Colors.white,
          labelBehavior: size.width < 320 * textScale
              ? NavigationDestinationLabelBehavior.onlyShowSelected
              : NavigationDestinationLabelBehavior.alwaysShow,
          indicatorColor: const Color(0xFFDDEFFB),
          selectedIndex: 0,
          onDestinationSelected: (index) {
            switch (index) {
              case 1:
                _schedule(context);
              case 2:
                _leave(context);
              case 3:
                _profile(context);
            }
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded, color: _blue),
              label: 'Trang chủ',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              label: 'Lịch',
            ),
            NavigationDestination(
              icon: Icon(Icons.description_outlined),
              label: 'Đơn từ',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              label: 'Tài khoản',
            ),
          ],
        ),
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF104D79), Color(0xFF087AB9)],
                  ),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(28),
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: inset,
                          vertical: compact ? 16 : 24,
                        ),
                        child: _header(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      inset,
                      compact ? 12 : 20,
                      inset,
                      24,
                    ),
                    child: _shortcuts(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final title = Theme.of(context).textTheme.titleLarge;
    final unread = ReviewNoticeScope.unreadOf(context);
    final profileLine =
        profile.positionName ?? profile.departmentName ?? 'Nhân viên';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            EmployeeAvatar(profile: profile, onBlue: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.displayName,
                    style: title?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    profileLine,
                    style: const TextStyle(color: Color(0xFFDDEFFB)),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('home-notifications'),
              tooltip: 'Thông báo',
              onPressed: () => _open(context, (_) => ReviewNotificationsPage(session: session,
                onRead: () => ReviewNoticeScope.readOne(context),
                onReadAll: () => ReviewNoticeScope.clearUnread(context))),
              icon: Stack(clipBehavior: Clip.none, children: [
                const Icon(Icons.notifications_none_rounded, color: Colors.white, size: 30),
                if (unread > 0)
                  Positioned(right: -5, top: -5, child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(12)),
                    child: Text(unread > 99 ? '99+' : '$unread',
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                  )),
              ]),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 360;
            final primary = FilledButton.icon(
              key: const ValueKey('home-clock'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF074C7A),
                minimumSize: Size(0, compact ? 48 : 54),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              onPressed: onOpenClock,
              icon: const Icon(Icons.fingerprint_rounded),
              label: const Text('Chấm công'),
            );
            final history = OutlinedButton.icon(
              key: const ValueKey('home-history'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: const Color(0xFF1A6799),
                side: const BorderSide(color: Color(0xFF78B6DA)),
                minimumSize: Size(0, compact ? 48 : 54),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              onPressed: () => _open(
                context,
                (_) => AttendanceHistoryPage(session: session, profile: profile),
              ),
              icon: const Icon(Icons.history),
              label: const Text('Lịch sử'),
            );
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            if (constraints.maxWidth < 275 * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [primary, const SizedBox(height: 8), history],
              );
            }
            return Row(
              children: [
                Expanded(flex: 6, child: primary),
                const SizedBox(width: 10),
                Expanded(flex: 5, child: history),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _shortcuts(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Shortcut(
                  itemKey: const ValueKey('home-schedule'),
                  label: 'Lịch làm việc',
                  icon: Icons.calendar_today_outlined,
                  onTap: () => _schedule(context),
                ),
              ),
              const SizedBox(
                height: 52,
                child: VerticalDivider(width: 1, color: Color(0xFFE4EDF5)),
              ),
              Expanded(
                child: _Shortcut(
                  itemKey: const ValueKey('home-profile'),
                  label: 'Hồ sơ nhân viên',
                  icon: Icons.badge_outlined,
                  onTap: () => _profile(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ListTile(
            key: const ValueKey('home-leave'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 7,
            ),
            leading: const _ShortcutIcon(Icons.description_outlined),
            title: const Text(
              'Đơn từ',
              style: TextStyle(color: _ink, fontWeight: FontWeight.w700),
            ),
            trailing: const Icon(Icons.chevron_right, color: _blue),
            onTap: () => _leave(context),
          ),
        ),
      ],
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.itemKey,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final Key itemKey;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: itemKey,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(
          children: [
            _ShortcutIcon(icon),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: EmployeeHomePage._ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortcutIcon extends StatelessWidget {
  const _ShortcutIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFE2F1FB),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Icon(icon, size: 25, color: EmployeeHomePage._blue),
      ),
    );
  }
}
