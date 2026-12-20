import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'attendance_api.dart';
import 'attendance_format.dart';

class RequestHistoryControls extends StatelessWidget {
  const RequestHistoryControls({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final RequestHistoryFilter filter;
  final ValueChanged<RequestHistoryFilter>? onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      OutlinedButton.icon(
        onPressed: onChanged == null
            ? null
            : () async {
                final result = await showDialog<RequestHistoryFilter>(
                  context: context,
                  builder: (_) => _FilterDialog(filter),
                );
                if (context.mounted && result != null) onChanged!(result);
              },
        icon: const Icon(Icons.filter_list),
        label: const Text('Lọc đơn đã gửi'),
      ),
      if (!filter.isEmpty)
        TextButton(
          onPressed: onChanged == null
              ? null
              : () => onChanged!(const RequestHistoryFilter()),
          child: const Text('Xóa bộ lọc'),
        ),
      if (filter.keyword.isNotEmpty) Text(filter.keyword),
      if (filter.status case final String status)
        Text(requestStatusLabel(status)),
      if ((filter.from, filter.to) case (final String from, final String to))
        Text('${_displayDate(from)} – ${_displayDate(to)}'),
    ],
  );
}

class _FilterDialog extends StatefulWidget {
  const _FilterDialog(this.filter);

  final RequestHistoryFilter filter;

  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late final _keyword = TextEditingController(text: widget.filter.keyword);
  late String _status = widget.filter.status ?? '';
  late DateTimeRange? _range =
      widget.filter.from == null || widget.filter.to == null
      ? null
      : DateTimeRange(
          start: DateTime.parse(widget.filter.from!),
          end: DateTime.parse(widget.filter.to!),
        );

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      initialDateRange: _range,
      helpText: 'Chọn khoảng ngày áp dụng',
      cancelText: 'Quay lại',
      saveText: 'Chọn',
    );
    if (mounted && picked != null) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    final range = _range;
    return AlertDialog(
      title: const Text('Lọc đơn đã gửi'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _keyword,
            maxLength: 150,
            decoration: const InputDecoration(labelText: 'Mã đơn'),
          ),
          DropdownButtonFormField<String>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Trạng thái'),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Tất cả trạng thái'),
              ),
              for (final status in [
                'Pending',
                'Approved',
                'Rejected',
                'Cancelled',
              ])
                DropdownMenuItem(
                  value: status,
                  child: Text(requestStatusLabel(status)),
                ),
            ],
            onChanged: (value) => setState(() => _status = value ?? ''),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range_outlined),
            label: Text(
              range == null
                  ? 'Chọn khoảng ngày'
                  : '${_displayDate(_isoDate(range.start))} – ${_displayDate(_isoDate(range.end))}',
            ),
          ),
          if (range != null)
            TextButton(
              onPressed: () => setState(() => _range = null),
              child: const Text('Bỏ khoảng ngày'),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            RequestHistoryFilter(
              keyword: _keyword.text.trim(),
              status: _status.isEmpty ? null : _status,
              from: range == null ? null : _isoDate(range.start),
              to: range == null ? null : _isoDate(range.end),
            ),
          ),
          child: const Text('Áp dụng'),
        ),
      ],
    );
  }
}

String _isoDate(DateTime value) => value.toIso8601String().split('T').first;
String _displayDate(String value) => value.split('-').reversed.join('/');

Future<bool?> confirmRequestCancellation(
  BuildContext context,
  String title,
  String code,
) => showDialog<bool>(
  context: context,
  builder: (dialogContext) {
    final colors = Theme.of(dialogContext).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: colors.error),
      title: Text(title),
      content: Text('Đơn $code sẽ chuyển sang Đã hủy và không thể duyệt.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Xác nhận hủy'),
        ),
      ],
    );
  },
);

Future<ShareResult> shareRequestPdf(
  Uint8List bytes,
  String filename,
  String subject,
  Rect? origin,
) => SharePlus.instance.share(
  ShareParams(
    files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
    fileNameOverrides: [filename],
    subject: subject,
    sharePositionOrigin: origin,
  ),
);

Rect? requestButtonOrigin(BuildContext context) {
  final render = context.findRenderObject();
  return render is RenderBox && render.hasSize
      ? render.localToGlobal(Offset.zero) & render.size
      : null;
}
