import 'package:carwash_pos/widgets/pin_pad.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('PinPad reports digits, backspace and clear', (tester) async {
    final digits = <String>[];
    var backspace = 0;
    var clear = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: PinPad(
              onDigit: digits.add,
              onBackspace: () => backspace++,
              onClear: () => clear++,
            ),
          ),
        ),
      ),
    );

    for (final digit in ['1', '2', '3', '4']) {
      await tester.tap(find.byKey(ValueKey('pin_key_$digit')));
    }
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.tap(find.byIcon(Icons.close_rounded));

    expect(digits, ['1', '2', '3', '4']);
    expect(backspace, 1);
    expect(clear, 1);

    // لوحة الأرقام تبقى بترتيب الهاتف (1 على اليسار) حتى داخل واجهة RTL.
    final one = tester.getCenter(find.byKey(const ValueKey('pin_key_1')));
    final three = tester.getCenter(find.byKey(const ValueKey('pin_key_3')));
    expect(one.dx, lessThan(three.dx));
  });

  testWidgets('PinPad ignores taps when disabled', (tester) async {
    final digits = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PinPad(enabled: false, onDigit: digits.add, onBackspace: () {}, onClear: () {}),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('pin_key_5')));
    expect(digits, isEmpty);
  });
}
