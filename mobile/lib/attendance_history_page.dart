import 'package:material_ui/material_ui.dart';

import 'approved_leave_badge.dart';
import 'attendance_api.dart';
import 'attendance_format.dart';
import 'explanation_page.dart';

DateTime _currentMonth() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 7));
  return DateTime.utc(now.year, now.month);
}

class AttendanceHistoryPage extends StatefulWidget {
  const AttendanceHistoryPage({super.key, required this.session});

  final AttendanceSession session;

  @override
  State<AttendanceHistoryPage> createState() => _AttendanceHistoryPageState();
}

class _AttendanceHistoryPageState extends State<AttendanceHistoryPage> {
  DateTime _month = _currentMonth();
  List<AttendanceHistoryShift> _history = [];
  bool _loading = false;
  bool _includeMissing = false;
  String? _error;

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
      _history = [];
    });

    try {
      final history = await widget.session.attendanceHistory(
        _month.year,
        _month.month,
        includeMissing: _includeMissing,
      );
      if (mounted) setState(() => _history = history);
    } on ApiFailure catch (error) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (error.status == 401) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeMonth(int step) {
    if (_loading) return;
    _month = DateTime.utc(_month.year, _month.month + step);
    _load();
  }

  Future<void> _explanations([AttendanceHistoryShift? entry]) async {
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExplanationPage(session: widget.session, entry: entry),
      ),
    );
    if (mounted && expired == true) Navigator.of(context).pop(true);
  }

  bool _canExplain(AttendanceHistoryShift entry) {
    final shift = entry.shift;
    final end = DateTime.tryParse('${shift.date}T${shift.end}+07:00');
    return entry.id != null &&
        !shift.isOnLeave &&
        (entry.checkIn == null || entry.checkOut == null) &&
        end != null &&
        !end.isAfter(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch sử chấm công'),
        actions: [
          IconButton(
            onPressed: () => _explanations(),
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
            FilterChip(
              label: const Text('Hiện ca chưa chấm công'),
              selected: _includeMissing,
              onSelected: _loading
                  ? null
                  : (value) {
                      _includeMissing = value;
                      _load();
                    },
            ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: _history.isEmpty ? 1 : _history.length,
                  itemBuilder: (context, index) {
                    if (_loading) return const SizedBox.shrink();
                    if (_error case final String message) {
                      return Column(
                        children: [
                          Text(
                            message,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Thử lại'),
                          ),
                        ],
                      );
                    }
                    if (_history.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          'Chưa có lượt chấm công hoặc ca nghỉ phép trong tháng này.',
                          textAlign: TextAlign.center,
                        ),
                      );
                    }
                    final entry = _history[index];
                    final showDate =
                        index == 0 ||
                        entry.shift.date != _history[index - 1].shift.date;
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
                          onExplain: _canExplain(entry)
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
