import 'package:material_ui/material_ui.dart';

import 'approved_leave_badge.dart';
import 'attendance_api.dart';
import 'attendance_format.dart';
import 'explanation_page.dart';
import 'explanation_eligibility.dart';

DateTime _currentMonth() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 7));
  return DateTime.utc(now.year, now.month);
}

enum _HistoryStatus {
  all('Tất cả trạng thái'),
  onTime('Đúng giờ'),
  late('Đi trễ'),
  earlyLeave('Về sớm'),
  absent('Vắng'),
  missing('Thiếu IN/OUT'),
  onLeave('Nghỉ phép');

  const _HistoryStatus(this.label);

  final String label;
}

bool _hasCompletedPunches(AttendanceHistoryShift entry) {
  final checkIn = entry.checkIn;
  final checkOut = entry.checkOut;
  return checkIn != null &&
      checkOut != null &&
      checkIn.checkTime.isBefore(checkOut.checkTime);
}

bool _isEnded(AttendanceHistoryShift entry, DateTime now) {
  final shift = entry.shift;
  final end = DateTime.tryParse('${shift.date}T${shift.end}+07:00');
  return end != null && !end.isAfter(now);
}

class AttendanceHistoryPage extends StatefulWidget {
  const AttendanceHistoryPage({
    super.key,
    required this.session,
    required this.profile,
  });

  final AttendanceSession session;
  final EmployeeProfile profile;

  @override
  State<AttendanceHistoryPage> createState() => _AttendanceHistoryPageState();
}

class _AttendanceHistoryPageState extends State<AttendanceHistoryPage> {
  DateTime _month = _currentMonth();
  List<AttendanceHistoryShift>? _history;
  LeaveBalance? _balance;
  bool _loading = false;
  bool _includeMissing = false;
  _HistoryStatus _status = _HistoryStatus.all;
  String? _error;
  bool _balanceFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    final month = _month;
    setState(() {
      _loading = true;
      _error = null;
      _history = null;
      _balance = null;
      _balanceFailed = false;
    });

    try {
      try {
        final history = await widget.session.attendanceHistory(
          month.year,
          month.month,
          includeMissing: true,
        );
        if (!mounted) return;
        setState(() => _history = history);
      } on ApiFailure catch (error) {
        if (!mounted || _sessionExpired(error)) return;
        setState(() => _error = error.message);
      }

      // The session rotates refresh tokens, so finish the first request before
      // making the second authenticated request.
      try {
        final balance = await widget.session.leaveBalance(month.year, month: month.month);
        if (mounted) setState(() => _balance = balance);
      } on ApiFailure catch (error) {
        if (!mounted || _sessionExpired(error)) return;
        setState(() => _balanceFailed = true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _sessionExpired(ApiFailure error) {
    if (error.status != 401) return false;
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
    return true;
  }

  bool _matchesStatus(AttendanceHistoryShift entry, DateTime now) {
    final hasIn = entry.checkIn != null;
    final hasOut = entry.checkOut != null;
    if (_status == _HistoryStatus.all) {
      return _includeMissing || entry.shift.isOnLeave || hasIn || hasOut;
    }
    if (entry.shift.isOnLeave) return _status == _HistoryStatus.onLeave;

    return switch (_status) {
      _HistoryStatus.onTime =>
        _hasCompletedPunches(entry) &&
            entry.checkIn?.status == 'OnTime' &&
            entry.checkOut?.status == 'OnTime',
      _HistoryStatus.late => entry.checkIn?.status == 'Late',
      _HistoryStatus.earlyLeave => entry.checkOut?.status == 'EarlyLeave',
      _HistoryStatus.absent => !hasIn && !hasOut && _isEnded(entry, now),
      _HistoryStatus.missing => hasIn != hasOut && _isEnded(entry, now),
      _HistoryStatus.all || _HistoryStatus.onLeave => false,
    };
  }

  void _changeMonth(int step) {
    if (_loading) return;
    _month = DateTime.utc(_month.year, _month.month + step);
    _load();
  }

  Future<void> _explanations([AttendanceHistoryShift? entry]) async {
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExplanationPage(
          session: widget.session,
          profile: widget.profile,
          entry: entry,
        ),
      ),
    );
    if (!mounted) return;
    if (expired == true) {
      Navigator.of(context).pop(true);
    } else {
      await _load();
    }
  }

  Widget _summary(BuildContext context) {
    final history = _history;
    final balance = _balance;
    final (workedDays, lateMinutes) = history == null
        ? (null, null)
        : _attendanceTotals(history);
    var leaveValue = _balanceFailed ? 'Lỗi tải' : '—';
    if (balance != null) {
      final remaining = balance.remaining
          .toString()
          .replaceFirst(RegExp(r'\.0$'), '')
          .replaceAll('.', ',');
      leaveValue = balance.allocated ? '$remaining ngày' : 'Chưa cấp';
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 12.0;
            final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final columns =
                ((constraints.maxWidth + spacing) / (108 * textScale + spacing))
                    .floor()
                    .clamp(1, 3);
            final width =
                (constraints.maxWidth - (columns - 1) * spacing) / columns;
            final metrics = [
              ('Công thực tế', workedDays == null ? '—' : '$workedDays ngày'),
              (
                'Tổng đi trễ',
                lateMinutes == null ? '—' : formatLateDuration(lateMinutes),
              ),
              ('Quỹ phép còn lại ${_month.year}', leaveValue),
            ];
            return Wrap(
              spacing: spacing,
              runSpacing: 12,
              children: [
                for (final (label, value) in metrics)
                  SizedBox(width: width, child: _metric(context, label, value)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _metric(BuildContext context, String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 4),
      Text(value, style: Theme.of(context).textTheme.titleMedium),
    ],
  );

  (int, int) _attendanceTotals(List<AttendanceHistoryShift> history) {
    final workedDays = <String>{};
    var lateMinutes = 0;
    for (final entry in history) {
      if (entry.shift.isOnLeave) continue;
      if (_hasCompletedPunches(entry)) workedDays.add(entry.shift.date);
      final checkIn = entry.checkIn;
      if (checkIn?.status == 'Late') lateMinutes += checkIn!.lateMinutes;
    }
    return (workedDays.length, lateMinutes);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final inset = width < 380 ? 12.0 : 16.0;
    final compactTitle = width - 152 < 160 * textScale;
    final now = DateTime.now();
    final rows =
        _history?.where((entry) => _matchesStatus(entry, now)).toList() ?? [];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          compactTitle ? 'Lịch sử' : 'Lịch sử chấm công',
          semanticsLabel: 'Lịch sử chấm công',
          style: theme.textTheme.titleMedium,
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : () => _explanations(),
            tooltip: 'Đơn giải trình',
            icon: const Icon(Icons.assignment_outlined),
          ),
          IconButton(
            onPressed: _loading ? null : _load,
            tooltip: 'Tải lại lịch sử',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: inset, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _loading || _month == DateTime.utc(1, 1)
                        ? null
                        : () => _changeMonth(-1),
                    tooltip: 'Tháng trước',
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      'Tháng ${_month.month}/${_month.year}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: _loading || !_month.isBefore(_currentMonth())
                        ? null
                        : () => _changeMonth(1),
                    tooltip: 'Tháng sau',
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(inset, 8, inset, 24),
                  itemCount: rows.isEmpty ? 2 : rows.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _summary(context),
                          DropdownButtonFormField<_HistoryStatus>(
                            initialValue: _status,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Trạng thái chấm công',
                            ),
                            items: [
                              for (final status in _HistoryStatus.values)
                                DropdownMenuItem(
                                  value: status,
                                  child: Text(status.label),
                                ),
                            ],
                            onChanged: _loading
                                ? null
                                : (status) {
                                    if (status != null) {
                                      setState(() => _status = status);
                                    }
                                  },
                          ),
                          if (_status == _HistoryStatus.all)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilterChip(
                                label: const Text('Hiện ca chưa chấm công'),
                                selected: _includeMissing,
                                onSelected: _loading
                                    ? null
                                    : (value) => setState(
                                        () => _includeMissing = value,
                                      ),
                              ),
                            ),
                        ],
                      );
                    }
                    if (_error case final String message) {
                      return Column(
                        children: [
                          Text(
                            message,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                          TextButton(
                            onPressed: _loading ? null : _load,
                            child: const Text('Thử lại'),
                          ),
                        ],
                      );
                    }
                    if (rows.isEmpty) {
                      if (_loading) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          _status == _HistoryStatus.all
                              ? 'Chưa có lượt chấm công hoặc ca nghỉ phép trong tháng này.'
                              : 'Không có ca phù hợp với trạng thái đã chọn.',
                          textAlign: TextAlign.center,
                        ),
                      );
                    }
                    final entry = rows[index - 1];
                    final showDate =
                        index == 1 ||
                        entry.shift.date != rows[index - 2].shift.date;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showDate)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                            child: Text(
                              entry.shift.date.split('-').reversed.join('/'),
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        _HistoryCard(
                          entry: entry,
                          onExplain: !_loading && canExplainShift(entry)
                              ? () => _explanations(entry)
                              : null,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry, this.onExplain});

  final AttendanceHistoryShift entry;
  final VoidCallback? onExplain;

  String _punchLine(String label, AttendancePunch? punch) => punch == null
      ? '$label · Chưa ghi nhận'
      : '$label ${formatVietnamTime(punch.checkTime)} · ${attendanceStatusLabel(punch)}${punch.isAdjusted ? ' · Bù công' : ''}';

  @override
  Widget build(BuildContext context) {
    final shift = entry.shift;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(shift.name, style: theme.textTheme.titleMedium),
                if (shift.isOnLeave) const ApprovedLeaveBadge(),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${shift.start.substring(0, 5)} – ${shift.end.substring(0, 5)}',
            ),
            Text(shift.location),
            if (!shift.isOnLeave ||
                entry.checkIn != null ||
                entry.checkOut != null) ...[
              const Divider(height: 22),
              Text(_punchLine('Vào', entry.checkIn)),
              const SizedBox(height: 4),
              Text(_punchLine('Ra', entry.checkOut)),
            ],
            if (onExplain != null)
              TextButton(
                onPressed: onExplain,
                child: const Text('Giải trình ca này'),
              ),
          ],
        ),
      ),
    );
  }
}
