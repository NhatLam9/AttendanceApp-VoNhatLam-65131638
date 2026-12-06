import 'package:attendance_mobile/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens the attendance app', (tester) async {
    await tester.pumpWidget(const AttendanceApp());

    expect(find.text('Chấm công'), findsOneWidget);
  });
}
