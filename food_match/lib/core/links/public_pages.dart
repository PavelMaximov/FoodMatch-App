import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/notification_theme.dart';
import '../utils/food_match_notifications.dart';

enum PublicPage {
  privacy,
  terms,
  support,
  imprint;

  static const enabled = bool.fromEnvironment('PUBLIC_PAGES_ENABLED');

  Uri get uri => Uri.https('food-match.net', '/$name/');

  Future<void> open(BuildContext context) async {
    if (enabled) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Never expose platform or browser diagnostics.
      }
    }
    if (!context.mounted) return;
    FoodMatchNotifications.show(
      context,
      type: FoodMatchNotificationType.error,
      title: enabled
          ? 'Could not open this page. Check your connection and try again.'
          : 'This page is not published in the test version.',
    );
  }
}
