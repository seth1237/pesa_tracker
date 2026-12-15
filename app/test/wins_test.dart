import 'package:flutter_test/flutter_test.dart';
import 'package:pesa_tracker/wins.dart';

void main() {
  test('medianInt handles odd/even/empty', () {
    expect(medianInt([]), isNull);
    expect(medianInt([3]), 3);
    expect(medianInt([1, 3, 2]), 2);
    expect(medianInt([1, 2, 3, 4]), 3);
  });

  test('day and week keys are Monday-based', () {
    final wed = DateTime(2026, 12, 16); // Wednesday
    expect(dayKeyOf(wed), '2026-12-16');
    expect(weekKeyOf(wed), '2026-12-14'); // Monday
    expect(mondayOf(wed), DateTime(2026, 12, 14));
  });

  test('ringProgress clamps', () {
    expect(ringProgress(0, 10000), 0);
    expect(ringProgress(5000, 10000), 0.5);
    expect(ringProgress(20000, 10000), 1.0);
    expect(ringProgress(1, 0), 0);
  });
}
