import 'package:material_ui/material_ui.dart';
import 'attendance_api.dart';

class ReviewNotificationsPage extends StatefulWidget {
  const ReviewNotificationsPage({super.key, required this.session, this.onRead, this.onReadAll});
  final AttendanceSession session;
  final VoidCallback? onRead;
  final VoidCallback? onReadAll;

  @override
  State<ReviewNotificationsPage> createState() => _ReviewNotificationsPageState();
}

class _ReviewNotificationsPageState extends State<ReviewNotificationsPage> {
  List<ReviewNotification> _items = [];
  final Set<int> _read = {};
  int _page = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _markingAll = false;
  String? _error;

  @override
  void initState() { super.initState(); _load(1); }

  void _failure(ApiFailure error) {
    if (!mounted) return;
    if (error.status == 401 && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _error = error.message);
  }

  Future<void> _load(int page) async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.session.reviewNotifications(page);
      if (!mounted) return;
      setState(() {
        _page = page;
        _items = page == 1 ? data.items : [..._items,
          ...data.items.where((item) => !_items.any((old) => old.id == item.id))];
        _hasMore = data.hasMore;
      });
    } on ApiFailure catch (error) { _failure(error); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _markAllRead() async {
    if (_loading || _markingAll) return;
    setState(() { _markingAll = true; _error = null; });
    try {
      await widget.session.markAllReviewNotificationsRead();
      if (!mounted) return;
      setState(() => _read.addAll(_items.map((item) => item.id)));
      widget.onReadAll?.call();
      await _load(1);
    } on ApiFailure catch (error) {
      _failure(error);
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  String _date(DateTime value) {
    final at = value.toUtc().add(const Duration(hours: 7));
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(at.day)}/${pad(at.month)}/${at.year} · ${pad(at.hour)}:${pad(at.minute)}';
  }

  Future<void> _open(ReviewNotification item) async {
    if (_markingAll) return;
    if (!item.isRead && !_read.contains(item.id)) {
      try {
        await widget.session.markReviewNotificationRead(item.id);
        if (!mounted) return;
        setState(() => _read.add(item.id));
        widget.onRead?.call();
      } on ApiFailure catch (error) { _failure(error); return; }
    }
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(item.title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (item.requestCode != null) Text('Mã đơn: ${item.requestCode}'),
        Text(item.content), const SizedBox(height: 8), Text(_date(item.created)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Đóng'))],
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thông báo')),
    body: SafeArea(child: RefreshIndicator(
      onRefresh: () async { if (!_markingAll) await _load(1); },
      child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const ValueKey('review-read-all'),
            onPressed: _loading || _markingAll || _items.isEmpty ||
              (!_hasMore && _items.every((item) => item.isRead || _read.contains(item.id)))
                ? null : _markAllRead,
            icon: const Icon(Icons.done_all),
            label: const Text('Đọc tất cả'),
          ),
        ),
        if (_loading || _markingAll) const LinearProgressIndicator(),
        if (_error != null) ...[Text(_error!), TextButton(onPressed: _markingAll ? null : () => _load(1), child: const Text('Tải lại'))],
        if (!_loading && _error == null && _items.isEmpty)
          const Center(child: Text('Bạn chưa có thông báo.')),
        for (final item in _items)
          Card(child: ListTile(
            leading: Icon(item.isRead || _read.contains(item.id) ? Icons.notifications_none : Icons.notifications_active,
              color: item.isRead || _read.contains(item.id) ? null : Theme.of(context).colorScheme.primary),
            title: Text(item.title, style: TextStyle(fontWeight: item.isRead || _read.contains(item.id)
              ? FontWeight.normal : FontWeight.bold)),
            subtitle: Text([item.content, if (item.requestCode != null) item.requestCode!, _date(item.created)].join('\n')),
            trailing: item.isRead || _read.contains(item.id) ? null :
              Icon(Icons.circle, size: 10, color: Theme.of(context).colorScheme.primary),
            onTap: _markingAll ? null : () => _open(item),
          )),
        if (_hasMore) TextButton(onPressed: _loading || _markingAll ? null : () => _load(_page + 1),
          child: const Text('Xem thêm')),
      ]),
    )),
  );
}
