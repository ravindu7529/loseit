import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loseit/main.dart';
import 'package:loseit/models/recipe.dart';
import 'package:loseit/services/auth_service.dart';
import 'package:loseit/services/recipe_service.dart';
import 'package:loseit/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wizard_helpers.dart';

/// Drives the real app through the whole journey a user takes:
/// login -> profile setup -> dashboard -> log a meal -> recipes ->
/// assistant -> profile. The backend is stubbed as unreachable, so this
/// also proves the offline fallback keeps every screen working.
///
/// Note: `testWidgets` runs the body inside a fake-async zone, so any
/// real I/O (loading the bundled recipes.json) must go through
/// `tester.runAsync`, otherwise the future never completes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A client that handles auth and stubs recommender as offline.
  http.Client offlineClient() => MockClient((req) async {
        if (req.url.path.endsWith('/auth/login') ||
            req.url.path.endsWith('/auth/register')) {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'message': 'Logged in',
              'user_id': 'user_123',
              'name': 'Kasun',
              'email': 'kasun@test.lk',
              'is_onboarded': false,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('unavailable', 503);
      });

  Future<AppState> newState(WidgetTester tester) async {
    late AppState state;
    await tester.runAsync(() async {
      final client = offlineClient();
      state = AppState(
        recipeService: RecipeService(client: client),
        authService: AuthService(client: client),
      );
      await state.bootstrap();
      // bootstrap() kicks off the first recommendation fetch without
      // awaiting it. Drain it here so the dashboard is not sitting on a
      // CircularProgressIndicator, which never lets pumpAndSettle finish.
      if (state.isOnboarded) await state.refreshRecommendations();
    });
    return state;
  }

  Future<AppState> pumpApp(WidgetTester tester) async {
    final state = await newState(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const LoseItApp()),
    );
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('loads the bundled 300-recipe dataset', (tester) async {
    final state = await newState(tester);
    expect(state.allRecipes.length, 300);
    expect(state.allRecipes.every((r) => r.id.isNotEmpty), isTrue);
    expect(state.allRecipes.every((r) => r.calories > 0), isTrue);
    // All four dietary tags are represented.
    final tags = state.allRecipes.map((r) => r.dietaryTag).toSet();
    expect(tags, containsAll(['Vegan', 'Vegetarian', 'Non-Vegetarian']));
  });

  testWidgets('cold start lands on the login screen', (tester) async {
    await pumpApp(tester);
    expect(find.text('Continue as Guest'), findsOneWidget);
    expect(find.text('Log In'), findsOneWidget);
  });

  testWidgets('login validates before letting the user through',
      (tester) async {
    await pumpApp(tester);

    await tester.ensureVisible(find.text('Log In'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Password must be at least 6 characters'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'kasun@test.lk');
    await tester.enterText(find.byType(TextFormField).last, 'hunter22');
    await tester.ensureVisible(find.text('Log In'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();

    // New users start onboarding with the safety screening step.
    expect(find.text('Are you pregnant or breastfeeding?'), findsOneWidget);
  });

  testWidgets('guest -> setup -> dashboard -> log meal -> tabs',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = await pumpApp(tester);

    // --- Guest sign-in ---------------------------------------------
    await tester.tap(find.text('Continue as Guest'));
    await tester.pumpAndSettle();

    // --- Safety screening, one question per screen -------------------
    expect(find.text('Are you pregnant or breastfeeding?'), findsOneWidget);
    final next = find.byKey(const ValueKey('wizard_next_button'));
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull,
        reason: 'cannot continue before answering');
    // Answering "No" moves on by itself.
    for (final id in ['pregnant', 'eating', 'medical']) {
      await answer(tester, ValueKey('screen_${id}_no'));
    }
    expect(find.text('One last thing'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull,
        reason: 'cannot continue before accepting the disclaimer');
    await tester.tap(find.byKey(const ValueKey('screen_disclaimer')));
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();

    // --- About you ---------------------------------------------------
    expect(find.text("What's your sex?"), findsOneWidget);
    await answer(tester, const ValueKey('sex_Male'));
    expect(find.text('How old are you?'), findsOneWidget);
    await typeIntoPicker(tester, '29');
    await tester.tap(next);
    await tester.pumpAndSettle();
    await typeIntoPicker(tester, '178'); // height
    await tester.tap(next);
    await tester.pumpAndSettle();
    await typeIntoPicker(tester, '92'); // weight
    await tester.tap(next);
    await tester.pumpAndSettle();

    // --- Activity ----------------------------------------------------
    expect(find.text('How active are you?'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();

    // --- Goal weight, then goal date with the plan preview ----------
    expect(find.text("What's your goal weight?"), findsOneWidget);
    await typeIntoPicker(tester, '80');
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan_preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan_preview_target')), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();

    // --- Diet, then spice (each moves on by itself) -----------------
    await answer(tester, const ValueKey('diet_Vegetarian'));
    await answer(tester, const ValueKey('spice_Hot'));

    // --- Allergies -> Calculate My Plan -----------------------------
    await tester.tap(find.text('Calculate My Plan'));
    await tester.pumpAndSettle();

    // --- Profile stored and plan computed --------------------------
    expect(state.isOnboarded, isTrue);
    expect(state.profile.age, 29);
    expect(state.profile.dietaryPref, 'Vegetarian');
    expect(state.profile.weightKg, 92);
    expect(state.profile.dailyCalorieTarget, greaterThanOrEqualTo(1500));
    expect(state.profile.goalDate, isNotNull,
        reason: 'the plan date is saved with the profile');
    expect(state.profile.acceptedDisclaimer, isTrue);

    // --- Dashboard rendered ----------------------------------------
    expect(find.textContaining('Ayubowan'), findsWidgets);
    expect(find.text("What's cooking today?"), findsOneWidget);
    // Today's numbers sit below the recipe section on the home screen.
    await tester.scrollUntilVisible(find.text('Calories remaining'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Calories remaining'), findsOneWidget);
    // The weight card sits further down the redesigned dashboard.
    await tester.scrollUntilVisible(find.text('Weight Progress'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Weight Progress'), findsOneWidget);

    // Backend is stubbed as down, so the fallback must have produced
    // a list and the UI must say it is offline.
    expect(state.recommendations, isNotEmpty);
    expect(state.scoreSource, ScoreSource.localFallback);

    // --- Hard dietary filter holds across the ranked list ----------
    for (final s in state.recommendations) {
      expect(
        state.profile.allowsDiet(s.recipe.dietaryTag),
        isTrue,
        reason: '${s.recipe.name} (${s.recipe.dietaryTag}) leaked past the '
            'vegetarian filter',
      );
    }

    // --- Log the featured meal -------------------------------------
    expect(state.caloriesConsumedToday, 0);
    final logMeal = find.byTooltip('Log this meal');
    final dashList = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(logMeal, 150, scrollable: dashList);
    // Scroll a little further: freshly-revealed content sits at the
    // bottom edge, where the FAB would swallow the tap.
    await tester.drag(dashList, const Offset(0, -220));
    await tester.pumpAndSettle();

    await tester.tap(logMeal);
    await tester.pumpAndSettle();

    expect(state.todaysMeals.length, 1);
    expect(state.caloriesConsumedToday, greaterThan(0));
    expect(
      state.caloriesRemainingToday,
      state.profile.dailyCalorieTarget.round() - state.caloriesConsumedToday,
    );

    // --- Recipes tab -----------------------------------------------
    await tester.tap(find.byKey(const ValueKey('nav_recipes')));
    await tester.pumpAndSettle();
    expect(find.text('Personalised nutrition paths tailored for you'), findsOneWidget);

    // Search spans the whole eligible dataset, not just the ranked
    // shortlist, so a known dish is always findable.
    await tester.enterText(find.byType(TextField).first, 'brinjal');
    await tester.pumpAndSettle();
    expect(find.textContaining('Brinjal'), findsWidgets);

    // --- Assistant tab ---------------------------------------------
    await tester.tap(find.byKey(const ValueKey('nav_assistant')));
    await tester.pumpAndSettle();
    expect(find.text('Spice & Scale Assistant'), findsOneWidget);
    expect(find.textContaining('Kohomada'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField).last,
      'how many calories should i eat',
    );
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();

    expect(state.chat.length, 2);
    expect(
      state.chat.last.text,
      contains('${state.profile.dailyCalorieTarget.round()}'),
    );

    // --- Profile tab -----------------------------------------------
    await tester.tap(find.byKey(const ValueKey('nav_profile')));
    await tester.pumpAndSettle();
    expect(find.text('Your targets'), findsOneWidget);
    expect(find.text('Daily calorie target'), findsOneWidget);
  });

  testWidgets('state persists across a restart', (tester) async {
    final first = await newState(tester);
    await tester.runAsync(() async {
      await first.continueAsGuest();
      await first.saveProfile(
        first.profile.copyWith(age: 41, dietaryPref: 'Vegan', weightKg: 77),
        completeOnboarding: true,
      );
      await first.logWeight(76.4);
    });

    // A fresh AppState reading the same storage.
    final second = await newState(tester);

    expect(second.isSignedIn, isTrue);
    expect(second.isOnboarded, isTrue);
    expect(second.profile.age, 41);
    expect(second.profile.dietaryPref, 'Vegan');
    expect(second.latestWeight, 76.4);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: second, child: const LoseItApp()),
    );
    await tester.pumpAndSettle();

    // Goes straight to the dashboard, skipping login and setup.
    expect(find.textContaining('Ayubowan'), findsWidgets);
  });

  testWidgets('weigh-in updates the timeline plan', (tester) async {
    final state = await newState(tester);
    await tester.runAsync(() async {
      await state.continueAsGuest();
      await state.saveProfile(
        state.profile.copyWith(weightKg: 95),
        completeOnboarding: true,
      );
    });

    final before = state.plan;
    await tester.runAsync(() => state.logWeight(90));
    final after = state.plan;

    // Same goal date, 5 kg less to lose: the plan is recomputed from the
    // new weight and still respects the floor.
    expect(after.weightToLoseKg, closeTo(before.weightToLoseKg - 5, 0.01));
    expect(after.dailyTargetKcal, greaterThanOrEqualTo(after.intakeFloorKcal));
    expect(state.latestWeight, 90);
    expect(state.totalWeightChange, closeTo(-5, 0.001));
  });

  testWidgets('reset clears everything', (tester) async {
    final state = await newState(tester);
    await tester.runAsync(() async {
      await state.continueAsGuest();
      await state.saveProfile(state.profile, completeOnboarding: true);
      await state.toggleFavourite(state.allRecipes.first.id);
      await state.logMeal(state.allRecipes.first);
    });

    expect(state.favourites, isNotEmpty);
    expect(state.meals, isNotEmpty);

    await tester.runAsync(state.resetAllData);

    expect(state.favourites, isEmpty);
    expect(state.meals, isEmpty);
    expect(state.weightEntries, isEmpty);
    expect(state.isOnboarded, isFalse);
    expect(state.isSignedIn, isFalse);
  });
}
