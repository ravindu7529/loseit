import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taps a single-choice answer in the setup wizard and waits for the
/// wizard to move on by itself.
Future<void> answer(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// Sets the ruler picker on the current wizard screen by tapping its
/// number and typing [value].
Future<void> typeIntoPicker(WidgetTester tester, String value) async {
  await tester.ensureVisible(find.byKey(const ValueKey('picker_value')));
  await tester.tap(find.byKey(const ValueKey('picker_value')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('picker_input')), value);
  await tester.tap(find.byKey(const ValueKey('picker_ok')));
  await tester.pumpAndSettle();
}
