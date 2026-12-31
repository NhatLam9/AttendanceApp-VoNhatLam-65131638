import 'package:material_ui/material_ui.dart';
import 'attendance_api.dart';
import 'attendance_format.dart';
import 'explanation_eligibility.dart';

class ExplanationShiftPickerPage extends StatefulWidget {
  const ExplanationShiftPickerPage({super.key, required this.session});
  final AttendanceSession session;

  @override
  State<ExplanationShiftPickerPage> createState() => _ExplanationShiftPickerPageState();
}

class _ExplanationShiftPickerPageState extends State<ExplanationShiftPickerPage> {
  DateTime _month = DateTime.now().toUtc().add(const Duration(hours: 7));
  List<AttendanceHistoryShift> _rows = [];
  Set<int> _pending = {};
  bool _loading = false;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; _rows = []; });
    try {
      final history = await widget.session.attendanceHistory(_month.year, _month.month, includeMissing: true);
      final pending = await widget.session.pendingExplanationAssignments();
      if (!mounted) return;
      setState(() { _rows = history.where(canExplainShift).toList(); _pending = pending; });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      if (error.status == 401) { Navigator.of(context).pop(true); return; }
      setState(() => _error = error.message);
    } finally { if (mounted) setState(() => _loading = false); }
  }

  void _move(int delta) {
    if (_loading) return;
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  String _problem(AttendanceHistoryShift row) => [
    if (row.checkIn == null) 'Thiếu giờ vào' else if (needsExplanationIn(row)) 'Đi trễ ${formatLateDuration(row.checkIn!.lateMinutes)}',
    if (row.checkOut == null) 'Thiếu giờ ra' else if (needsExplanationOut(row)) 'Về sớm',
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final nextEnabled = _month.year < now.year || (_month.year == now.year && _month.month < now.month);
    return Scaffold(
      appBar: AppBar(title: const Text('Ca cần giải trình')),
      body: SafeArea(child: RefreshIndicator(onRefresh: _load,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton(tooltip: 'Tháng trước', onPressed: _loading ? null : () => _move(-1), icon: const Icon(Icons.chevron_left)),
            Text('Tháng ${_month.month}/${_month.year}', style: Theme.of(context).textTheme.titleMedium),
            IconButton(tooltip: 'Tháng sau', onPressed: _loading || !nextEnabled ? null : () => _move(1), icon: const Icon(Icons.chevron_right)),
          ]),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ...[Text(_error!), TextButton(onPressed: _load, child: const Text('Tải lại'))],
          if (!_loading && _error == null && _rows.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('Không có ca đã kết thúc cần giải trình trong tháng này.')),
          for (final row in _rows)
            Card(child: ListTile(
              leading: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
              title: Text('${row.shift.date.split('-').reversed.join('/')} · ${row.shift.name}'),
              subtitle: Text([
                'Ca: ${row.shift.start.substring(0, 5)} – ${row.shift.end.substring(0, 5)}',
                _problem(row),
                'IN: ${row.checkIn == null ? "Chưa có" : formatVietnamTime(row.checkIn!.checkTime)} · OUT: ${row.checkOut == null ? "Chưa có" : formatVietnamTime(row.checkOut!.checkTime)}',
                if (_pending.contains(row.id)) 'Đã có đơn chờ duyệt',
              ].join('\n')),
              enabled: !_pending.contains(row.id),
              trailing: _pending.contains(row.id) ? const Icon(Icons.hourglass_top) : const Icon(Icons.chevron_right),
              onTap: _pending.contains(row.id) ? null : () => Navigator.of(context).pop(row),
            )),
        ]),
      )),
    );
  }
}
