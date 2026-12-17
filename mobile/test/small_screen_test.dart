// Walks onboarding and every tab at 360dp wide with 1.3x text, in light
// and dark mode. Any RenderFlex overflow fails the test.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loseit/main.dart';
import 'package:loseit/services/auth_service.dart';
import 'package:loseit/services/recipe_service.dart';
import 'package:loseit/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wizard_helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  http.Client client() => MockClient(
    (req) async => req.url.path.contains('/auth/')
        ? http.Response(
            jsonEncode({
              'status': 'success',
              'user_id': 'u',
              'name': 'Kasun',
              'email': 'k@t.lk',
              'is_onboarded': false,
            }),
            200,
            headers: {'content-type': 'application/json'},
          )
        : http.Response('x', 503),
  );

  for (final dark in [false, true]) {
    testWidgets('360dp @1.3x text, dark=$dark', (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      if (dark) {
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      }
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      late AppState state;
      await tester.runAsync(() async {
        final c = client();
        state = AppState(
          recipeService: RecipeService(client: c),
          authService: AuthService(client: c),
        );
        await state.bootstrap();
      });
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: state, child: const LoseItApp()),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Continue as Guest'));
      final next = find.byKey(const ValueKey('wizard_next_button'));
      for (final id in ['pregnant', 'eating', 'medical']) {
        await tester.ensureVisible(find.byKey(ValueKey('screen_${id}_no')));
        await answer(tester, ValueKey('screen_${id}_no'));
      }
      await tap(find.byKey(const ValueKey('screen_disclaimer')));
      await tap(next);
      await answer(tester, const ValueKey('sex_Male'));
      for (final v in ['29', '178', '92']) {
        await typeIntoPicker(tester, v);
        await tap(next);
      }
      await tap(next); // activity
      await typeIntoPicker(tester, '80');
      await tap(next);
      await tap(next); // goal date
      await tester.ensureVisible(find.byKey(const ValueKey('diet_Vegetarian')));
      await answer(tester, const ValueKey('diet_Vegetarian'));
      await tester.ensureVisible(find.byKey(const ValueKey('spice_Hot')));
      await answer(tester, const ValueKey('spice_Hot'));
      await tap(next);
      await tester.runAsync(() => state.refreshRecommendations());
      await tester.pumpAndSettle();
      // Scroll the dashboard through.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      for (final k in ['nav_recipes', 'nav_assistant', 'nav_profile']) {
        await tap(find.byKey(ValueKey(k)));
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
        await tester.pumpAndSettle();
      }
    });
  }
}
