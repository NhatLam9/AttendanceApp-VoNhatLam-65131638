import 'package:material_ui/material_ui.dart';

import 'approved_leave_badge.dart';
import 'attendance_api.dart';
import 'attendance_history_page.dart';
import 'clock_page.dart';
import 'leave_page.dart';

enum SchedulePeriod { week, month }

DateTime _todayInVietnam() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 7));
  return DateTime.utc(now.year, now.month, now.day);
}

String _iso(DateTime date) => date.toIso8601String().split('T').first;
String _display(String date) => date.split('-').reversed.join('/');

class SchedulePage extends StatefulWidget {
  const SchedulePage({
    super.key,
    required this.session,
    required this.username,
    required this.onSignedOut,
  });
  final AttendanceSession session;
  final String username;
  final ValueChanged<String?> onSignedOut;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  DateTime _anchor = _todayInVietnam();
  SchedulePeriod _period = SchedulePeriod.week;
  List<WorkShift> _shifts = [];
  bool _loading = false;
  bool _signingOut = false;
  String? _error;

  ({DateTime from, DateTime to}) get _range {
    if (_period == SchedulePeriod.month) {
      return (
        from: DateTime.utc(_anchor.year, _anchor.month),
        to: DateTime.utc(_anchor.year, _anchor.month + 1, 0),
      );
    }
    final from = _anchor.subtract(
      Duration(days: _anchor.weekday - DateTime.monday),
    );
    return (from: from, to: from.add(const Duration(days: 6)));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading || _signingOut) return;
    setState(() {
      _loading = true;
      _error = null;
      _shifts = [];
    });
    final range = _range;
    try {
      final shifts = await widget.session.schedule(
        _iso(range.from),
        _iso(range.to),
      );
      if (mounted) setState(() => _shifts = shifts);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiFailure && error.status == 401) {
        widget.onSignedOut(
          'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        );
      } else {
        setState(
          () => _error = error is ApiFailure
              ? error.message
              : 'Không thể tải lịch làm việc.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _navigate(int step) {
    _anchor = _period == SchedulePeriod.week
        ? _anchor.add(Duration(days: 7 * step))
        : DateTime.utc(_anchor.year, _anchor.month + step);
    _load();
  }

  Future<void> _openEmployeePage(Widget page) async {
    final expired = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => page));
    if (mounted && expired == true) {
      widget.onSignedOut('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
    }
  }

  Future<void> _logout() async {
    setState(() => _signingOut = true);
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
        setState(
          () => _error =
              'Không thể xóa phiên đăng nhập trên thiết bị. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Widget _buildPeriodTab({
    required String label,
    required bool selected,
    required bool busy,
    required VoidCallback onTap,
  }) {
    const primarySlate = Color(0xFF465B84);
    const softIceTint = Color(0xFFEBF1F8);
    const textMuted = Color(0xFF64748B);

    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? softIceTint : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check, size: 15, color: primarySlate),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? primarySlate : textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _signingOut;
    final range = _range;
    final theme = Theme.of(context);

    const primarySlate = Color(0xFF465B84);
    const softIceTint = Color(0xFFEBF1F8);
    const textDark = Color(0xFF1F2D46);
    const textMuted = Color(0xFF64748B);
    const borderColor = Color(0xFFE2E8F0);
    const subtleBg = Color(0xFFF8FAFC);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        title: const Text(
          'Lịch làm việc',
          style: TextStyle(color: textDark, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            onPressed: busy ? null : _logout,
            tooltip: 'Đăng xuất',
            icon: const Icon(Icons.logout, color: primarySlate),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              // Mã nhân viên và thao tác nhanh
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.person_outline,
                          size: 16,
                          color: textMuted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.username,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: textDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => _openEmployeePage(
                                AttendanceHistoryPage(session: widget.session),
                              ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: textDark,
                          side: const BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.history, size: 16),
                        label: const Text(
                          'Lịch sử chấm công',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => _openEmployeePage(
                                LeavePage(session: widget.session),
                              ),
                        icon: const Icon(Icons.event_busy_outlined, size: 16),
                        label: const Text('Xin nghỉ phép'),
                      ),
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => _openEmployeePage(
                                ClockPage(session: widget.session),
                              ),
                        style: FilledButton.styleFrom(
                          backgroundColor: primarySlate,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.fingerprint, size: 16),
                        label: const Text(
                          'Chấm công',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Bộ lọc Tuần | Tháng và nút Hôm nay
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildPeriodTab(
                          label: 'Tuần',
                          selected: _period == SchedulePeriod.week,
                          busy: busy,
                          onTap: () {
                            if (_period != SchedulePeriod.week) {
                              _period = SchedulePeriod.week;
                              _load();
                            }
                          },
                        ),
                        _buildPeriodTab(
                          label: 'Tháng',
                          selected: _period == SchedulePeriod.month,
                          busy: busy,
                          onTap: () {
                            if (_period != SchedulePeriod.month) {
                              _period = SchedulePeriod.month;
                              _load();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () {
                            _anchor = _todayInVietnam();
                            _load();
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primarySlate,
                      side: const BorderSide(color: borderColor),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Hôm nay',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Điều hướng khoảng ngày
              Row(
                children: [
                  IconButton(
                    onPressed: busy ? null : () => _navigate(-1),
                    tooltip: 'Kỳ trước',
                    icon: const Icon(Icons.chevron_left, color: textDark),
                  ),
                  Expanded(
                    child: Text(
                      '${_display(_iso(range.from))} – ${_display(_iso(range.to))}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: textDark,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: busy ? null : () => _navigate(1),
                    tooltip: 'Kỳ sau',
                    icon: const Icon(Icons.chevron_right, color: textDark),
                  ),
                ],
              ),

              if (_loading) ...[
                const SizedBox(height: 4),
                const LinearProgressIndicator(
                  color: primarySlate,
                  backgroundColor: softIceTint,
                ),
                const SizedBox(height: 12),
              ] else
                const SizedBox(height: 8),

              if (_error case final String message) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withValues(
                      alpha: 0.35,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: busy ? null : _load,
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              ] else if (!_loading && _shifts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: Text(
                      'Không có ca làm việc trong khoảng này.',
                      style: TextStyle(color: textMuted),
                    ),
                  ),
                ),

              // Danh sách thẻ ca làm việc
              for (final shift in _shifts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _display(shift.date),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: textMuted,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: softIceTint,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${shift.start.substring(0, 5)} – ${shift.end.substring(0, 5)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: primarySlate,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              shift.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: textDark,
                              ),
                            ),
                            if (shift.isOnLeave) const ApprovedLeaveBadge(),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Icon(
                                Icons.location_on_outlined,
                                size: 16,
                                color: textMuted,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    shift.location,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: textDark,
                                    ),
                                  ),
                                  if (shift.address case final String address
                                      when address.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      address,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: textMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
