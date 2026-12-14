import 'package:material_ui/material_ui.dart';

import 'approved_leave_badge.dart';
import 'attendance_api.dart';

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
    required this.onSessionExpired,
  });
  final AttendanceSession session;
  final VoidCallback onSessionExpired;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  DateTime _anchor = _todayInVietnam();
  SchedulePeriod _period = SchedulePeriod.week;
  List<WorkShift> _shifts = [];
  bool _loading = false;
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
    if (_loading) return;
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
        if (ModalRoute.of(context)?.isCurrent == true) {
          widget.onSessionExpired();
        }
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

  @override
  Widget build(BuildContext context) {
    final busy = _loading;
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
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: 8,
                      overflowSpacing: 4,
                      overflowAlignment: OverflowBarAlignment.start,
                      children: [
                        SegmentedButton<SchedulePeriod>(
                          segments: const [
                            ButtonSegment(
                              value: SchedulePeriod.week,
                              label: Text('Tuần'),
                            ),
                            ButtonSegment(
                              value: SchedulePeriod.month,
                              label: Text('Tháng'),
                            ),
                          ],
                          selected: {_period},
                          showSelectedIcon: false,
                          style: ButtonStyle(
                            foregroundColor: const WidgetStatePropertyAll(
                              primarySlate,
                            ),
                            backgroundColor: WidgetStateProperty.resolveWith(
                              (states) => states.contains(WidgetState.selected)
                                  ? softIceTint
                                  : Colors.white,
                            ),
                            side: const WidgetStatePropertyAll(
                              BorderSide(color: borderColor),
                            ),
                            textStyle: const WidgetStatePropertyAll(
                              TextStyle(fontWeight: FontWeight.w600),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          onSelectionChanged: busy
                              ? null
                              : (selection) {
                                  if (_period == selection.single) return;
                                  _period = selection.single;
                                  _load();
                                },
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () {
                                  _anchor = _todayInVietnam();
                                  _load();
                                },
                          style: TextButton.styleFrom(
                            foregroundColor: primarySlate,
                          ),
                          child: const Text('Hôm nay'),
                        ),
                      ],
                    ),
                    const Divider(height: 5, color: borderColor),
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
                          icon: const Icon(
                            Icons.chevron_right,
                            color: textDark,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              if (_loading) ...[
                const SizedBox(height: 4),
                const LinearProgressIndicator(
                  color: primarySlate,
                  backgroundColor: softIceTint,
                ),
                const SizedBox(height: 12),
              ],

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
