import 'attendance_api.dart';

String formatVietnamTime(DateTime value) {
  final time = value.toUtc().add(const Duration(hours: 7));
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String attendanceStatusLabel(AttendancePunch punch) => switch (punch.status) {
  'Late' => 'Đi muộn (${punch.lateMinutes} phút)',
  'EarlyLeave' => 'Về sớm',
  'OnTime' => 'Đúng giờ',
  _ => 'Đã ghi nhận',
};

String requestStatusLabel(String status) => switch (status) {
  'Pending' => 'Chờ duyệt',
  'Approved' => 'Đã duyệt',
  'Rejected' => 'Từ chối',
  'Cancelled' => 'Đã hủy',
  _ => status,
};
