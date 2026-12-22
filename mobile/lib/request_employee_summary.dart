import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';

class RequestEmployeeSummary extends StatelessWidget {
  const RequestEmployeeSummary({super.key, required this.profile});

  final EmployeeProfile profile;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final code = profile.employeeCode?.trim();
    final department = profile.departmentName?.trim();
    final fields = [
      ('Họ và tên', profile.displayName),
      ('Mã nhân viên', code == null || code.isEmpty ? 'Chưa có mã' : code),
      (
        'Phòng ban',
        department == null || department.isEmpty
            ? 'Chưa phân phòng ban'
            : department,
      ),
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final (label, value) in fields)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: styles.bodySmall),
                  Text(value, style: styles.bodyMedium),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
