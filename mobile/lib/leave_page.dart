import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'attendance_format.dart';
import 'request_employee_summary.dart';
import 'request_history_controls.dart';

String _dateLabel(String date) => date.split('-').reversed.join('/');
String _isoDate(DateTime date) => date.toIso8601String().split('T').first;

class LeavePage extends StatefulWidget {
  const LeavePage({super.key, required this.session, required this.profile});

  final AttendanceSession session;
  final EmployeeProfile profile;

  @override
  State<LeavePage> createState() => _LeavePageState();
}

class _LeavePageState extends State<LeavePage> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  DateTime? _from;
  DateTime? _to;
  List<LeaveRequest> _requests = [];
  RequestHistoryFilter _filter = const RequestHistoryFilter();

  void _filterHistory(RequestHistoryFilter filter) {
    if (_busy) return;
    setState(() {
      _filter = filter;
      _requests = [];
    });
    _load(refreshBalance: false);
  }
  LeaveBalance? _balance;
  String? _balanceError;
  LeaveRequestPreview? _preview;
  String? _previewError;
  bool get _rangeConfirmed =>
      _preview?.warning == null && (_preview?.scheduledDays ?? 0) > 0;
  int _balanceGeneration = 0;
  int get _balanceYear => _from?.year ?? DateTime.now().toUtc().add(const Duration(hours: 7)).year;

  Future<void> _loadBalance() async {
    final generation = ++_balanceGeneration;
    final year = _balanceYear;
    final from = _from;
    final to = _to;
    setState(() {
      _balance = null;
      _balanceError = null;
      _preview = null;
      _previewError = null;
    });
    if (from != null && to != null) {
      try {
        final preview = await widget.session.previewLeave(_isoDate(from), _isoDate(to));
        if (!mounted || generation != _balanceGeneration) return;
        setState(() => _preview = preview);
      } on ApiFailure catch (error) {
        if (!mounted || generation != _balanceGeneration || _sessionExpired(error)) return;
        setState(() => _previewError = error.message);
      }
    }
    try {
      final value = await widget.session.leaveBalance(year, month: from?.month);
      if (mounted && generation == _balanceGeneration) setState(() => _balance = value);
    } on ApiFailure catch (error) {
      if (mounted && generation == _balanceGeneration && !_sessionExpired(error)) {
        setState(() => _balanceError = error.message);
      }
    }
  }

  Widget _balanceCard(BuildContext context) {
    final value = _balance;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Quỹ phép đến tháng ${_from?.month ?? DateTime.now().toUtc().add(const Duration(hours: 7)).month}/$_balanceYear', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_balanceError != null) ...[
            Text(_balanceError!),
            TextButton(onPressed: _loadBalance, child: const Text('Tải lại quỹ phép')),
          ] else if (value == null)
            const LinearProgressIndicator()
          else if (!value.allocated)
            const Text('Bạn chưa được cấp quỹ phép cho năm này.')
          else ...[
            Text('Tổng số ngày phép: ${value.total} ngày'),
            Text('Đã sử dụng: ${value.used} ngày'),
            Text('Còn lại: ${value.remaining} ngày'),
            Text('Đang chờ duyệt: ${value.pending} ngày'),
            Text('Có thể đăng ký: ${value.available} ngày',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ]),
      ),
    );
  }
  bool _loading = false;
  bool _submitting = false;
  int? _pdfRequestId;
  int? _cancelRequestId;

  bool get _busy =>
      _loading ||
      _submitting ||
      _pdfRequestId != null ||
      _cancelRequestId != null;
  String? _listError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool _sessionExpired(ApiFailure error) {
    if (error.status != 401) return false;
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
    return true;
  }

  Future<void> _load({bool refreshBalance = true}) async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _listError = null;
    });
    try {
      final requests = await widget.session.leaveRequests(filter: _filter);
      if (mounted) {
        setState(() => _requests = requests);
        if (refreshBalance) await _loadBalance();
      }
    } on ApiFailure catch (error) {
      if (mounted && !_sessionExpired(error)) {
        setState(() => _listError = error.message);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final today = DateTime(now.year, now.month, now.day);
    final first = start ? DateTime(1) : _from!;
    final last = DateTime(start ? 9999 : first.year, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _from ?? today : _to ?? first,
      firstDate: first,
      lastDate: last,
      currentDate: today,
      helpText: start ? 'Chọn ngày bắt đầu' : 'Chọn ngày kết thúc',
      cancelText: 'Hủy',
      confirmText: 'Chọn',
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (start) {
        _from = picked;
        if (_to == null || _to!.isBefore(picked) || _to!.year != picked.year) {
          _to = picked;
        }
      } else {
        _to = picked;
      }
    });
    await _loadBalance();
  }

  Future<void> _submit() async {
    if (_busy || !_rangeConfirmed || !_form.currentState!.validate()) return;
    final from = _from;
    final to = _to;
    if (from == null || to == null) {
      setState(() => _submitError = 'Chọn khoảng ngày xin nghỉ.');
      return;
    }
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    var refreshHistory = false;
    try {
      final request = await widget.session.submitLeave(
        _isoDate(from),
        _isoDate(to),
        _reason.text.trim(),
      );
      if (!mounted) return;
      refreshHistory = !_filter.isEmpty;
      setState(() {
        if (!refreshHistory) {
          _requests = [request, ..._requests.where((item) => item.id != request.id)];
        }
        _from = null;
        _to = null;
        _preview = null;
        _reason.clear();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã gửi đơn nghỉ phép.')));
      await _loadBalance();
    } on ApiFailure catch (error) {
      if (mounted && !_sessionExpired(error)) {
        setState(() => _submitError = error.message);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
    if (mounted && refreshHistory) await _load(refreshBalance: false);
  }

  Future<void> _downloadPdf(LeaveRequest leave, Rect? origin) async {
    if (_busy) return;
    setState(() => _pdfRequestId = leave.id);
    try {
      final bytes = await widget.session.downloadLeavePdf(leave.id);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

      final filename = 'don-nghi-phep-${leave.id}.pdf';
      await shareRequestPdf(bytes, filename, 'Đơn nghỉ phép ${leave.code}', origin);
    } catch (error) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (error is ApiFailure && _sessionExpired(error)) return;
      _showNotice(
        error is ApiFailure
            ? error.message
            : 'Không thể mở tệp PDF trên thiết bị. Hãy thử lại.',
      );
    } finally {
      if (mounted) setState(() => _pdfRequestId = null);
    }
  }

  Future<void> _cancelLeave(LeaveRequest leave) async {
    if (_busy || leave.status != 'Pending') return;
    final confirmed = await confirmRequestCancellation(context, 'Hủy đơn nghỉ phép?', leave.code);
    if (!mounted || confirmed != true || _busy) return;

    setState(() => _cancelRequestId = leave.id);
    var refresh = false;
    try {
      final cancelled = await widget.session.cancelLeave(leave.id);
      if (!mounted) return;
      setState(() {
        _requests = [
          for (final request in _requests)
            if (request.id != cancelled.id) request
            else if (_filter.status == null) cancelled,
        ];
      });
      _showNotice('Đã hủy đơn ${cancelled.code}.');
      await _loadBalance();
    } on ApiFailure catch (error) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (_sessionExpired(error)) return;
      refresh = error.status == 409 || error.status == 404;
      _showNotice(error.message);
    } finally {
      if (mounted) setState(() => _cancelRequestId = null);
    }
    if (mounted && refresh) await _load();
  }

  void _showNotice(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _rangeStatus(BuildContext context) {
    final preview = _preview;
    final error = _previewError;
    final warning = preview?.warning ?? error;
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (preview == null && error == null)
            const Text('Đang kiểm tra số ngày đã phân ca…'),
          if (preview != null)
            Text(
              'Số ngày đã phân ca: ${preview.scheduledDays} ngày'
              '${preview.availableDays == null ? '' : ' · Có thể đăng ký: ${preview.availableDays} ngày'}',
              style: theme.textTheme.bodySmall,
            ),
          if (warning != null)
            Text(warning, style: TextStyle(color: theme.colorScheme.error)),
          if (error != null)
            TextButton(
              onPressed: _busy ? null : _loadBalance,
              child: const Text('Kiểm tra lại khoảng nghỉ'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = _busy;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Xin nghỉ phép'),
        actions: [
          IconButton(
            onPressed: busy ? null : _load,
            tooltip: 'Tải lại đơn nghỉ phép',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _balanceCard(context),
              const SizedBox(height: 12),
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RequestEmployeeSummary(profile: widget.profile),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _submitting
                          ? null
                          : () => _pickDate(start: true),
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text(
                        _from == null
                            ? 'Chọn ngày bắt đầu'
                            : 'Từ ngày ${_dateLabel(_isoDate(_from!))}',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _submitting || _from == null
                          ? null
                          : () => _pickDate(start: false),
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _to == null
                            ? 'Chọn ngày kết thúc'
                            : 'Đến ngày ${_dateLabel(_isoDate(_to!))}',
                      ),
                    ),
                    if (_from != null && _to != null) _rangeStatus(context),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _reason,
                      enabled: !_submitting,
                      maxLength: 500,
                      minLines: 3,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Lý do nghỉ phép',
                      ),
                      validator: (value) {
                        final length = (value ?? '').trim().length;
                        if (length == 0) return 'Nhập lý do nghỉ phép.';
                        if (length > 500) return 'Lý do tối đa 500 ký tự.';
                        return null;
                      },
                    ),
                    if (_submitError case final String message)
                      Text(
                        message,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    FilledButton(
                      onPressed: busy || !_rangeConfirmed ? null : _submit,
                      child: Text(_submitting ? 'Đang gửi…' : 'Gửi đơn'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text('Đơn đã gửi', style: theme.textTheme.titleMedium),
              RequestHistoryControls(filter: _filter, onChanged: busy ? null : _filterHistory),
              if (_loading) const LinearProgressIndicator(),
              if (_listError case final String message)
                Text(message, style: TextStyle(color: theme.colorScheme.error)),
              if (!_loading && _listError == null && _requests.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(_filter.isEmpty ? 'Bạn chưa có đơn nghỉ phép.' : 'Không tìm thấy đơn phù hợp.'),
                ),
              for (final request in _requests)
                _LeaveCard(
                  request: request,
                  downloading: _pdfRequestId == request.id,
                  cancelling: _cancelRequestId == request.id,
                  onCancel: busy ? null : () => _cancelLeave(request),
                  onDownload: busy
                      ? null
                      : (origin) => _downloadPdf(request, origin),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeaveCard extends StatelessWidget {
  const _LeaveCard({
    required this.request,
    required this.downloading,
    required this.cancelling,
    this.onDownload,
    this.onCancel,
  });

  final LeaveRequest request;
  final bool downloading;
  final bool cancelling;
  final ValueChanged<Rect?>? onDownload;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final status = requestStatusLabel(request.status);
    final days = request.days;
    final formattedDays = days == days.round()
        ? days.round().toString()
        : '$days';
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ListTile(
            title: Text(status),
            subtitle: Text(
              [
                request.code,
                '${_dateLabel(request.from)} – ${_dateLabel(request.to)} · $formattedDays ngày',
                request.reason,
                if (request.rejectReason case final String reason)
                  'Lý do từ chối: $reason',
              ].join('\n'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 4),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Builder(
                  builder: (buttonContext) => TextButton.icon(
                    key: ValueKey('leave-pdf-${request.id}'),
                    onPressed: onDownload == null
                        ? null
                        : () => onDownload!(requestButtonOrigin(buttonContext)),
                    icon: downloading
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: Text(downloading ? 'Đang tải…' : 'Tải PDF'),
                  ),
                ),
                if (request.status == 'Pending')
                  TextButton(
                    key: ValueKey('leave-cancel-${request.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: onCancel,
                    child: Text(cancelling ? 'Đang hủy…' : 'Hủy đơn'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
