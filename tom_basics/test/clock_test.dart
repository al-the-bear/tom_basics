import 'package:test/test.dart';
import 'package:tom_basics/tom_basics.dart';

class _FixedClock extends TomClock {
  _FixedClock(this.at);
  final DateTime at;
  @override
  DateTime now() => at;
}

void main() {
  tearDown(TomClock.reset);

  test('the system clock answers the current time in UTC', () {
    final before = DateTime.now().toUtc();
    final now = TomClock.system.now();
    expect(now.isUtc, isTrue);
    expect(now.isBefore(before), isFalse);
    expect(now.difference(before), lessThan(const Duration(seconds: 1)));
  });

  test('current is the system clock until replaced, and replaceable at any '
      'time', () {
    expect(TomClock.current, same(TomClock.system));
    final fixed = _FixedClock(DateTime.utc(2030, 1, 2, 3, 4, 5));
    TomClock.current = fixed;
    expect(tomNow(), DateTime.utc(2030, 1, 2, 3, 4, 5));
    expect(
      tomSystemNow().difference(DateTime.now().toUtc()).abs(),
      lessThan(const Duration(seconds: 1)),
      reason: 'the system clock does not move with current',
    );
    TomClock.reset();
    expect(TomClock.current, same(TomClock.system));
  });
}
