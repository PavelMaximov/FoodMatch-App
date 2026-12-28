import '../data/models/dish.dart';
import 'package:flutter/material.dart';

import 'ui_catalog.g.dart';

/// UI copy uses stable English source keys. Translate only application-owned
/// labels, never recipe content, names, API identifiers or persisted values.
/// Parameters are inserted after lookup, without translating their contents.
class AppLocalizations {
  const AppLocalizations(this.locale);
  final Locale locale;

  String text(String key, [Map<String, Object> parameters = const {}]) {
    final catalog = locale.languageCode == 'de' ? uiDe : uiEn;
    final template = catalog[key] ?? uiEn[key] ?? key;
    return template.replaceAllMapped(RegExp(r'\{([a-zA-Z]+)\}'), (match) {
      return parameters[match[1]]?.toString() ?? match[0]!;
    });
  }

  String count(String key, num count) =>
      text('$key.${count == 1 ? 'one' : 'other'}', {
        'count': locale.languageCode == 'de'
            ? count.toString().replaceAll('.', ',')
            : count,
      });

  String servings(String raw) {
    final value = raw.trim().replaceFirst(
      RegExp(r'\s+servings?$', caseSensitive: false),
      '',
    );
    if (value.isEmpty) return text('— servings');
    final number = num.tryParse(value);
    if (number != null) return count('servings', number);
    return text('{value} servings', {'value': value});
  }

  String duration(String raw) => text(raw)
      .replaceAllMapped(
        RegExp(r'\b(\d+) hr\b'),
        (m) => text('{count} hr', {'count': m[1]!}),
      )
      .replaceAllMapped(
        RegExp(r'\b(\d+) min\b'),
        (m) => text('{count} min', {'count': m[1]!}),
      );

  String recipeTime(int minutes) {
    final days = minutes ~/ 1440;
    final hours = (minutes % 1440) ~/ 60;
    final rest = minutes % 60;
    return [
      if (days > 0) count('days', days),
      if (hours > 0) text('{count} hr', {'count': hours}),
      if (rest > 0) text('{count} min', {'count': rest}),
    ].join(' ');
  }

  String cardTime(Dish dish) =>
      dish.planAhead ? text('Plan ahead') : duration(dish.totalTimeDisplay);

  String timeBreakdown(Dish dish) =>
      text('Prep and cooking {work} · Waiting {wait}', {
        'work': recipeTime(dish.preparationAndCookingMinutes),
        'wait': recipeTime(dish.waitingMinutes),
      });

  /// Unknown server messages must not leak diagnostics or untranslated copy.
  String error(String message) {
    if (uiEn.containsKey(message)) return text(message);
    if (uiDe.containsValue(message)) return message;
    for (final entry in uiEn.entries) {
      if (entry.value == message) return text(entry.key);
    }
    return text('Something went wrong. Please try again.');
  }
}

extension FoodMatchLocalization on BuildContext {
  AppLocalizations get copy =>
      AppLocalizations(Localizations.maybeLocaleOf(this) ?? const Locale('en'));
  String tr(String key, [Map<String, Object> parameters = const {}]) =>
      copy.text(key, parameters);
}

extension DishContentLocalization on BuildContext {
  Dish displayDish(Dish dish) => dish.displayForLanguage(
    Localizations.maybeLocaleOf(this)?.languageCode ?? 'en',
  );
}
