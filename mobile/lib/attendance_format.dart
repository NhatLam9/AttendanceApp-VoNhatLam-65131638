import 'attendance_api.dart';

String formatVietnamTime(DateTime value) {
  final time = value.toUtc().add(const Duration(hours: 7));
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _formatLateDuration(int totalMinutes) {
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) return '$minutes phút';
  if (minutes == 0) return '${hours}h';
  return '${hours}h $minutes phút';
}

String attendanceStatusLabel(AttendancePunch punch) => switch (punch.status) {
  'Late' => 'Đi muộn (${_formatLateDuration(punch.lateMinutes)})',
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
