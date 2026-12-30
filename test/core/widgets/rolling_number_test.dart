import 'package:ceila/core/widgets/rolling_number.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(String text, {bool still = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Center(child: RollingNumber(text)),
    ),
  );

  testWidgets('rolls to the new value and settles on it', (tester) async {
    await tester.pumpWidget(app('Rp 1.000'));
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(app('Rp 9.000'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(find.text('9'), findsOneWidget);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('changes at once when animations are off', (tester) async {
    await tester.pumpWidget(app('Rp 1.000', still: true));
    await tester.pumpWidget(app('Rp 9.000', still: true));
    await tester.pump();

    expect(find.text('9'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('is read as one number by screen readers', (tester) async {
    await tester.pumpWidget(app('Rp 1.000'));
    expect(find.bySemanticsLabel('Rp 1.000'), findsOneWidget);
  });
}
