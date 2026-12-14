import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'attendance_history_page.dart';
import 'clock_page.dart';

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

  Future<void> _openAttendancePage(Widget page) async {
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

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _signingOut;
    final range = _range;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch làm việc'),
        actions: [
          TextButton(
            onPressed: busy
                ? null
                : () => _openAttendancePage(ClockPage(session: widget.session)),
            child: const Text('Chấm công'),
          ),
          IconButton(
            onPressed: busy ? null : _logout,
            tooltip: 'Đăng xuất',
            icon: const Icon(Icons.logout),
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
              Text(widget.username, style: theme.textTheme.titleMedium),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => _openAttendancePage(
                          AttendanceHistoryPage(session: widget.session),
                        ),
                  icon: const Icon(Icons.history),
                  label: const Text('Lịch sử chấm công'),
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Tuần'),
                    selected: _period == SchedulePeriod.week,
                    onSelected: busy
                        ? null
                        : (selected) {
                            if (selected) {
                              _period = SchedulePeriod.week;
                              _load();
                            }
                          },
                  ),
                  ChoiceChip(
                    label: const Text('Tháng'),
                    selected: _period == SchedulePeriod.month,
                    onSelected: busy
                        ? null
                        : (selected) {
                            if (selected) {
                              _period = SchedulePeriod.month;
                              _load();
                            }
                          },
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () {
                            _anchor = _todayInVietnam();
                            _load();
                          },
                    child: const Text('Hôm nay'),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: busy ? null : () => _navigate(-1),
                    tooltip: 'Kỳ trước',
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      '${_display(_iso(range.from))} – ${_display(_iso(range.to))}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    onPressed: busy ? null : () => _navigate(1),
                    tooltip: 'Kỳ sau',
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_error case final String message) ...[
                const SizedBox(height: 12),
                Text(message, style: TextStyle(color: theme.colorScheme.error)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: busy ? null : _load,
                    child: const Text('Thử lại'),
                  ),
                ),
              ] else if (!_loading && _shifts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('Không có ca làm việc trong khoảng này.'),
                ),
              for (final shift in _shifts)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _display(shift.date),
                          style: theme.textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(shift.name, style: theme.textTheme.titleMedium),
                        Text(
                          '${shift.start.substring(0, 5)} – ${shift.end.substring(0, 5)}',
                        ),
                        const SizedBox(height: 4),
                        Text(shift.location),
                        if (shift.address case final String address
                            when address.isNotEmpty)
                          Text(address, style: theme.textTheme.bodySmall),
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
