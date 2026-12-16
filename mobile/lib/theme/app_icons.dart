import 'package:flutter/widgets.dart';

/// The one icon set used across the app: Phosphor "Regular" - thin,
/// rounded line icons at a 1.5 stroke. Screens never use Material
/// `Icons.*` directly, so filled and outlined styles are never mixed.
class AppIcons {
  AppIcons._();

  // Phosphor Icons (MIT, see assets/fonts/Phosphor-LICENSE.txt), bundled as
  // fonts directly: the phosphor_flutter package does not compile on
  // current Flutter because IconData is now a final class.
  static const String _regular = 'PhosphorRegular';
  static const String _fill = 'PhosphorFill';

  // Navigation
  static const IconData home = IconData(0xe2c2, fontFamily: _regular);
  static const IconData recipes = IconData(0xeaa4, fontFamily: _regular);
  static const IconData assistant = IconData(0xe16c, fontFamily: _regular);
  static const IconData profile = IconData(0xe4c2, fontFamily: _regular);
  static const IconData back = IconData(0xe058, fontFamily: _regular);
  static const IconData forward = IconData(0xe06c, fontFamily: _regular);
  static const IconData chevron = IconData(0xe13a, fontFamily: _regular);
  static const IconData chevronDown = IconData(0xe136, fontFamily: _regular);
  static const IconData close = IconData(0xe4f6, fontFamily: _regular);
  static const IconData external = IconData(0xe5de, fontFamily: _regular);

  // Actions
  static const IconData add = IconData(0xe3d4, fontFamily: _regular);
  static const IconData remove = IconData(0xe32a, fontFamily: _regular);
  static const IconData check = IconData(0xe182, fontFamily: _regular);
  static const IconData checkCircle = IconData(0xe184, fontFamily: _regular);
  static const IconData search = IconData(0xe30c, fontFamily: _regular);
  static const IconData filter = IconData(0xe432, fontFamily: _regular);
  static const IconData edit = IconData(0xe3b4, fontFamily: _regular);
  static const IconData send = IconData(0xe396, fontFamily: _regular);
  static const IconData copy = IconData(0xe1ca, fontFamily: _regular);
  static const IconData refresh = IconData(0xe094, fontFamily: _regular);
  static const IconData download = IconData(0xe20c, fontFamily: _regular);
  static const IconData delete = IconData(0xe4a6, fontFamily: _regular);
  static const IconData logout = IconData(0xe42a, fontFamily: _regular);
  static const IconData settings = IconData(0xe270, fontFamily: _regular);
  static const IconData bell = IconData(0xe0ce, fontFamily: _regular);
  static const IconData calendar = IconData(0xe10a, fontFamily: _regular);
  static const IconData calendarCheck = IconData(0xe712, fontFamily: _regular);
  static const IconData heart = IconData(0xe2a8, fontFamily: _regular);
  static const IconData heartFilled = IconData(0xe2a8, fontFamily: _fill);

  // Content
  static const IconData flame = IconData(0xe624, fontFamily: _regular);
  static const IconData protein = IconData(0xe812, fontFamily: _regular);
  static const IconData fat = IconData(0xe210, fontFamily: _regular);
  static const IconData carbs = IconData(0xec68, fontFamily: _regular);
  static const IconData sparkle = IconData(0xe6a2, fontFamily: _regular);
  static const IconData clock = IconData(0xe19a, fontFamily: _regular);
  static const IconData timer = IconData(0xe492, fontFamily: _regular);
  static const IconData scale = IconData(0xe750, fontFamily: _regular);
  static const IconData target = IconData(0xe47c, fontFamily: _regular);
  static const IconData flag = IconData(0xe244, fontFamily: _regular);
  static const IconData chart = IconData(0xe156, fontFamily: _regular);
  static const IconData chartBar = IconData(0xe150, fontFamily: _regular);
  static const IconData trendDown = IconData(0xe4ac, fontFamily: _regular);
  static const IconData trendUp = IconData(0xe4ae, fontFamily: _regular);
  static const IconData gauge = IconData(0xe628, fontFamily: _regular);
  static const IconData robot = IconData(0xe762, fontFamily: _regular);
  static const IconData brain = IconData(0xe74e, fontFamily: _regular);
  static const IconData lightbulb = IconData(0xe2dc, fontFamily: _regular);
  static const IconData chef = IconData(0xed8e, fontFamily: _regular);
  static const IconData pot = IconData(0xe764, fontFamily: _regular);
  static const IconData leaf = IconData(0xe2da, fontFamily: _regular);
  static const IconData bolt = IconData(0xe2de, fontFamily: _regular);
  static const IconData run = IconData(0xe730, fontFamily: _regular);
  static const IconData ruler = IconData(0xe6b8, fontFamily: _regular);
  static const IconData users = IconData(0xe4d6, fontFamily: _regular);
  static const IconData book = IconData(0xe8f2, fontFamily: _regular);
  static const IconData list = IconData(0xeadc, fontFamily: _regular);
  static const IconData grid = IconData(0xe464, fontFamily: _regular);
  static const IconData database = IconData(0xe1de, fontFamily: _regular);
  static const IconData globe = IconData(0xe288, fontFamily: _regular);
  static const IconData sun = IconData(0xe472, fontFamily: _regular);
  static const IconData moon = IconData(0xe330, fontFamily: _regular);

  // Status
  static const IconData info = IconData(0xe2ce, fontFamily: _regular);
  static const IconData warning = IconData(0xe4e0, fontFamily: _regular);
  static const IconData error = IconData(0xe4e2, fontFamily: _regular);
  static const IconData blocked = IconData(0xe3de, fontFamily: _regular);
  static const IconData verified = IconData(0xe606, fontFamily: _regular);
  static const IconData pending = IconData(0xe2b8, fontFamily: _regular);
  static const IconData shield = IconData(0xe40c, fontFamily: _regular);
  static const IconData health = IconData(0xe56e, fontFamily: _regular);
  static const IconData offline = IconData(0xe1b6, fontFamily: _regular);
  static const IconData noResults = IconData(0xe30e, fontFamily: _regular);

  // Auth
  static const IconData mail = IconData(0xe214, fontFamily: _regular);
  static const IconData lock = IconData(0xe2fa, fontFamily: _regular);
  static const IconData key = IconData(0xe2d6, fontFamily: _regular);
  static const IconData eye = IconData(0xe220, fontFamily: _regular);
  static const IconData eyeOff = IconData(0xe224, fontFamily: _regular);

  // Meals
  static const IconData breakfast = IconData(0xe1c2, fontFamily: _regular);
  static const IconData lunch = IconData(0xeaa4, fontFamily: _regular);
  static const IconData dinner = IconData(0xe8e4, fontFamily: _regular);
  static const IconData snack = IconData(0xe6ca, fontFamily: _regular);

  /// Icon for a meal slot name ('breakfast' | 'lunch' | 'dinner' | 'snack').
  static IconData meal(String slot) => switch (slot.toLowerCase()) {
    'breakfast' => breakfast,
    'lunch' => lunch,
    'dinner' => dinner,
    _ => snack,
  };

  /// Icon for a recipe food group (used by the image fallback and
  /// category tiles).
  static IconData foodGroup(String group) => switch (group) {
    'Rice & Curry' ||
    'One-Pot / Rice Dish' => IconData(0xeaa4, fontFamily: _regular),
    'Vegetables' => IconData(0xed38, fontFamily: _regular),
    'Leafy Greens' => IconData(0xe2da, fontFamily: _regular),
    'Sambol' || 'Condiment / Sambol' => IconData(0xe94a, fontFamily: _regular),
    'Bread & Hoppers' => IconData(0xe81c, fontFamily: _regular),
    'Short Eats' => IconData(0xe790, fontFamily: _regular),
    'Dessert' => IconData(0xe804, fontFamily: _regular),
    'Beverage' => IconData(0xe1c2, fontFamily: _regular),
    'Seafood' => IconData(0xe728, fontFamily: _regular),
    'Soup' => IconData(0xe8e4, fontFamily: _regular),
    'Breakfast Porridge' => IconData(0xe8e4, fontFamily: _regular),
    _ => IconData(0xe262, fontFamily: _regular),
  };
}
