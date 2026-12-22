import 'package:material_ui/material_ui.dart';
import 'attendance_api.dart';
import 'leave_page.dart';
import 'explanation_page.dart';

class RequestsMenuPage extends StatelessWidget {
  const RequestsMenuPage({super.key, required this.session, required this.profile});
  final AttendanceSession session;
  final EmployeeProfile profile;

  Future<void> _open(BuildContext context, Widget page) async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => page));
    if (context.mounted && result == true) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Đơn từ')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child: ListTile(
            leading: const Icon(Icons.event_busy_outlined),
            title: const Text('Đơn nghỉ phép'),
            subtitle: const Text('Quỹ phép, tạo đơn và lịch sử nghỉ phép'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(context, LeavePage(session: session, profile: profile)),
          )),
          Card(child: ListTile(
            leading: const Icon(Icons.assignment_outlined),
            title: const Text('Đơn giải trình'),
            subtitle: const Text('Tạo đơn theo ca, ảnh minh chứng và lịch sử xử lý'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(context, ExplanationPage(session: session, profile: profile)),
          )),
        ],
      ),
    ),
  );
}
