import 'attendance_api.dart';

bool needsExplanationIn(AttendanceHistoryShift row) =>
    row.checkIn == null || (row.checkIn!.status == 'Late' && !row.checkIn!.isAdjusted);
bool needsExplanationOut(AttendanceHistoryShift row) =>
    row.checkOut == null || (row.checkOut!.status == 'EarlyLeave' && !row.checkOut!.isAdjusted);
bool canExplainShift(AttendanceHistoryShift row) {
  final shift = row.shift;
  final end = DateTime.tryParse('${shift.date}T${shift.end}+07:00');
  return row.id != null && !shift.isOnLeave && end != null && !end.isAfter(DateTime.now()) &&
      (needsExplanationIn(row) || needsExplanationOut(row));
}
