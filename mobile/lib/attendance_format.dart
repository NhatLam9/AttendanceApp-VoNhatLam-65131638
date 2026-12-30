import 'attendance_api.dart';

String formatVietnamTime(DateTime value) {
  final time = value.toUtc().add(const Duration(hours: 7));
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String formatLateDuration(int totalMinutes) {
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) return '$minutes phút';
  if (minutes == 0) return '${hours}h';
  return '${hours}h $minutes phút';
}

String formatAttendanceDistance(double meters) {
  final roundedMeters = meters.round();
  if (roundedMeters < 1000) return '$roundedMeters m';
  final kilometers = (meters / 1000).toStringAsFixed(1);
  final value = kilometers.replaceFirst(RegExp(r'\.0$'), '');
  return "${value.replaceAll('.', ',')} km";
}

String attendanceStatusLabel(AttendancePunch punch) => switch (punch.status) {
  'Late' => 'Đi muộn (${formatLateDuration(punch.lateMinutes)})',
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
