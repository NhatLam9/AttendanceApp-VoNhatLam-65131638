import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'attendance_format.dart';
import 'explanation_eligibility.dart';
import 'explanation_shift_picker_page.dart';

String _dateLabel(String value) => value.split('-').reversed.join('/');

class ExplanationPage extends StatefulWidget {
  const ExplanationPage({super.key, required this.session, this.entry});

  final AttendanceSession session;
  final AttendanceHistoryShift? entry;

  @override
  State<ExplanationPage> createState() => _ExplanationPageState();
}

class _ExplanationPageState extends State<ExplanationPage> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  TimeOfDay? _time;
  TimeOfDay? _outTime;

  TimeOfDay _planned(String value) {
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  String _clock(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  bool _bothMissing(AttendanceHistoryShift entry) => needsExplanationIn(entry) && needsExplanationOut(entry);

  bool _choosing = false;

  Future<void> _chooseShift() async {
    if (_choosing) return;
    setState(() => _choosing = true);
    try {
      final selected = await Navigator.of(context).push<Object>(MaterialPageRoute(
        builder: (_) => ExplanationShiftPickerPage(session: widget.session),
      ));
      if (!mounted) return;
      if (selected == true) { Navigator.of(context).pop(true); return; }
      if (selected is! AttendanceHistoryShift) return;
      final result = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ExplanationPage(session: widget.session, entry: selected)));
      if (!mounted) return;
      if (result == true) { Navigator.of(context).pop(true); return; }
      await _load(1);
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }
  Uint8List? _evidence;
  bool _picking = false;

  Future<void> _pickEvidence() async {
    if (_picking || _sending) return;
    setState(() => _picking = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 85,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 2097152) {
        if (mounted) setState(() => _error = 'Ảnh minh chứng tối đa 2 MB.');
        return;
      }
      final bytes = await file.readAsBytes();
      final png = bytes.length >= 12 && bytes[0] == 137 && bytes[1] == 80 &&
          bytes[2] == 78 && bytes[3] == 71 && bytes[4] == 13 && bytes[5] == 10 && bytes[6] == 26 && bytes[7] == 10;
      final jpg = bytes.length >= 12 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255 &&
          bytes[bytes.length - 2] == 255 && bytes.last == 217;
      if (!mounted) return;
      if (bytes.length > 2097152 || (!png && !jpg)) {
        setState(() => _error = 'Chỉ chấp nhận ảnh JPG hoặc PNG tối đa 2 MB.');
        return;
      }
      setState(() { _evidence = bytes; _error = null; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Không thể mở hoặc đọc ảnh. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }
  List<ExplanationRequest> _rows = [];
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  bool _sending = false;
  bool _sent = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    if (entry != null) {
      _time = _planned(needsExplanationIn(entry) ? entry.shift.start : entry.shift.end);
      if (_bothMissing(entry)) _outTime = _planned(entry.shift.end);
    }
    _load(1);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _failed(ApiFailure error) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (error.status == 401) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _error = error.message);
  }

  Future<void> _load(int page) async {
    if (_loading || _sending) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.session.explanations(page);
      if (!mounted) return;
      setState(() {
        _rows = page == 1 ? data.items : [..._rows, ...data.items];
        _page = page;
        _total = data.total;
      });
    } on ApiFailure catch (error) {
      _failed(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _checkType(AttendanceHistoryShift entry) =>
      needsExplanationIn(entry) ? 'IN' : 'OUT';

  Future<void> _send(AttendanceHistoryShift entry) async {
    if (_loading || _sending || !_form.currentState!.validate()) return;
    final time = _time;
    final id = entry.id;
    if (time == null || id == null) {
      setState(() => _error = 'Chọn giờ đề nghị cho lượt chấm công còn thiếu.');
      return;
    }

    final evidence = _evidence;
    if (evidence == null) {
      setState(() => _error = 'Bạn phải đính kèm ảnh minh chứng.');
      return;
    }

    final out = _outTime;
    if (_bothMissing(entry) && (out == null || out.hour * 60 + out.minute <= time.hour * 60 + time.minute)) {
      setState(() => _error = 'Giờ ra phải sau giờ vào.');
      return;
    }
    final requested = '${_clock(time)}:00';
    setState(() {
      _sending = true;
      _error = null;
    });
    var refresh = false;
    try {
      final saved = await widget.session.submitExplanation(
        id,
        _checkType(entry),
        requested,
        _reason.text.trim(),
        base64Encode(evidence),
        requestedOutTime: _bothMissing(entry) ? '${_clock(out!)}:00' : null,
      );
      if (!mounted) return;
      setState(() {
        _sent = true;
        _rows = [saved, ..._rows];
      });
      refresh = true;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đã gửi đơn giải trình.')));
    } on ApiFailure catch (error) {
      _failed(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (mounted && refresh) await _load(1);
  }

  Widget _timeButton(String label, TimeOfDay value, ValueChanged<TimeOfDay> onChange) =>
      OutlinedButton.icon(
        onPressed: _sending ? null : () async {
          final picked = await showTimePicker(context: context, initialTime: value,
            helpText: label, confirmText: 'Chọn', cancelText: 'Quay lại',
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context)
              .copyWith(alwaysUse24HourFormat: true), child: child!));
          if (mounted && picked != null) onChange(picked);
        },
        icon: const Icon(Icons.access_time),
        label: Text('$label: ${_clock(value)}'),
      );

  Widget _requestForm(AttendanceHistoryShift entry) {
    final type = _checkType(entry);
    final both = _bothMissing(entry);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${entry.shift.name} · ${_dateLabel(entry.shift.date)}',
            style: Theme.of(context).textTheme.titleMedium),
          Text('Ca được phân: ${entry.shift.start.substring(0, 5)} – ${entry.shift.end.substring(0, 5)}'),
          Text('Lượt cần giải trình: ${both ? 'IN và OUT' : type}'),
          Text('Thực tế IN: ${entry.checkIn == null ? "Chưa có" : formatVietnamTime(entry.checkIn!.checkTime)}'
            ' · OUT: ${entry.checkOut == null ? "Chưa có" : formatVietnamTime(entry.checkOut!.checkTime)}'),
          const Text('Giờ được điền sẵn theo ca; chỉnh lại nếu khác thực tế.'),
          _timeButton(type == 'IN' ? 'Giờ vào đề nghị' : 'Giờ ra đề nghị', _time!,
            (value) => setState(() => _time = value)),
          if (both)
            _timeButton('Giờ ra đề nghị', _outTime!, (value) => setState(() => _outTime = value)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _reason,
            enabled: !_sending,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Lý do giải trình'),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Nhập lý do giải trình.' : null,
          ),
          OutlinedButton.icon(
            onPressed: _sending || _picking ? null : _pickEvidence,
            icon: const Icon(Icons.image),
            label: Text(_picking ? 'Đang đọc ảnh…' : _evidence == null
                ? 'Chọn ảnh minh chứng (bắt buộc)' : 'Đổi ảnh minh chứng'),
          ),
          const Text('JPG hoặc PNG • tối đa 2 MB'),
          if (_evidence != null) ...[
            Image.memory(_evidence!, height: 180, fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Text('Không hiển thị được ảnh. Hãy chọn ảnh khác.')),
            TextButton(onPressed: _sending || _picking ? null : () => setState(() => _evidence = null),
              child: const Text('Xóa ảnh')),
          ],
          FilledButton(
            onPressed: _sending || _loading || _picking ? null : () => _send(entry),
            child: Text(_sending ? 'Đang gửi…' : 'Gửi giải trình'),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('Đơn giải trình')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(1),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (!_sent && widget.entry != null) _requestForm(widget.entry!),
              if (widget.entry == null)
                FilledButton.icon(onPressed: _choosing || _sending ? null : _chooseShift, icon: const Icon(Icons.add),
                  label: const Text('Tạo đơn giải trình')),

              if (_error case final String message) ...[
                Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                if (!_loading && !_sending)
                  TextButton(
                    onPressed: () => _load(1),
                    child: const Text('Tải lại danh sách'),
                  ),
              ],
              Text('Giải trình đã gửi', style: heading),
              if (_loading) const LinearProgressIndicator(),
              if (!_loading && _error == null && _rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Bạn chưa có đơn giải trình.'),
                ),
              for (final row in _rows)
                Card(
                  child: ListTile(
                    title: Text(
                      '${row.code} · ${requestStatusLabel(row.status)}',
                    ),
                    subtitle: Text(
                      [
                        '${_dateLabel(row.workDate)} · ${row.shiftName ?? 'Ca làm việc'}',
                        '${row.checkType} đề nghị: ${formatVietnamTime(row.requested)}',
                        if (row.requestedOut case final DateTime out)
                          'OUT đề nghị: ${formatVietnamTime(out)}',
                        row.reason,
                        if (row.rejectReason case final String reason)
                          'Lý do từ chối: $reason',
                      ].join('\n'),
                    ),
                  ),
                ),
              if (_rows.length < _total)
                TextButton(
                  onPressed: _loading || _sending
                      ? null
                      : () => _load(_page + 1),
                  child: const Text('Xem thêm'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
