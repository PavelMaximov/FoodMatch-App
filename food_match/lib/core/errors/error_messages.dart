import '../../data/services/api_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class ErrorMessages {
  static const String timeout =
      'Connection is taking too long. Please try again.';
  static const String serverUnavailable =
      'Server is not available right now. Please try again later.';
  static const String sessionExpired =
      'Your session expired. Please log in again.';
  static const String uploadFailed =
      'Couldn’t upload image. Please try another photo.';
  static const String swipeFailed =
      'Couldn’t save your swipe. Please try again.';
  static const String alreadySwiped =
      'This dish was already swiped in this session.';
  static const String noActiveCouple = 'You’re not connected to a partner yet.';
  static const String filtersNotReady =
      'Waiting for your partner to finish choices.';
  static const String noFilteredDishes =
      'No dishes found for these filters. Try changing your choices.';
  static const String unexpected = 'Something went wrong. Please try again.';
  static const String invalidCredentials = 'Invalid email or password';
  static const String emailAlreadyRegistered =
      'This email is already registered.';
  static const String invalidVerificationLink =
      'Verification link is invalid or expired.';
  static const String tooManyAttempts =
      'Too many attempts. Please wait a bit and try again.';
  static const String profileNotReady =
      'Your profile is not ready yet. Please try again.';

  static String fromException(Object error, {String? fallback}) {
    if (error is ApiException) {
      return fromApiException(error, fallback: fallback);
    }
    return fallback ?? unexpected;
  }

  static const customDishLimit =
      'You reached your dish limit. Remove one of your dishes to add a new one.';
  static const offline = 'Check your internet connection and try again.';
  static const loginFailed = 'Could not log in. Please try again.';
  static const signupFailed = 'Account creation failed. Please try again.';
  static const recipesFailed = 'Could not load recipes. Please try again.';
  static const favoritesFailed = 'Could not load favorites. Please try again.';
  static const saveFavoriteFailed =
      'Could not update favorites. Please try again.';

  static String fromAuth(
    supabase.AuthException error, {
    required String fallback,
  }) {
    if (error is supabase.AuthRetryableFetchException) return offline;
    if (error.statusCode == '429') return tooManyAttempts;
    switch (error.code) {
      case 'invalid_credentials':
        return invalidCredentials;
      case 'email_not_confirmed':
        return 'Confirm your email before logging in.';
      case 'user_already_exists':
      case 'email_exists':
        return emailAlreadyRegistered;
      case 'email_address_invalid':
        return 'Enter a valid email address.';
      case 'weak_password':
        return 'Choose a stronger password.';
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return tooManyAttempts;
    }
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return invalidCredentials;
    }
    if (message.contains('already registered') ||
        message.contains('already exists')) {
      return emailAlreadyRegistered;
    }
    return fallback;
  }

  static String fromApiException(ApiException error, {String? fallback}) {
    switch (error.code) {
      case 'INVALID_RESPONSE':
        return serverUnavailable;
      case 'SUPABASE_PROFILE_MISSING':
        return profileNotReady;
      case 'REQUEST_SCOPE_CHANGED':
        return 'Account changed. Please try again.';
      case 'CLOUDINARY_UPLOAD_FAILED':
        return uploadFailed;
      case 'PREMIUM_CUSTOM_DISH_LIMIT':
        return customDishLimit;
      case 'INVALID_IMAGE_TYPE':
        return 'Choose a JPG, PNG or WebP photo.';
      case 'IMAGE_TOO_LARGE':
        return 'Choose a smaller photo and try again.';
      case 'VALIDATION_ERROR':
        return 'Check your entries and try again.';
      case 'RATE_LIMITED':
        return tooManyAttempts;
      case 'FILTERS_NOT_READY':
        return filtersNotReady;
      case 'DUPLICATE_SWIPE':
        return alreadySwiped;
    }
    final status = error.statusCode;
    if (status == 429) return tooManyAttempts;
    if (status == 401) return sessionExpired;
    if (status == 413) {
      return 'This is too large to save. Reduce the size and try again.';
    }
    if (status != null && status >= 500) return serverUnavailable;
    // Legacy endpoints may omit a code. Never display their response text.
    final lower = error.message.trim().toLowerCase();
    if (status == null) {
      if (lower == timeout.toLowerCase() ||
          lower.contains('timeout') ||
          lower.contains('timed out')) {
        return timeout;
      }
      if (lower.contains('internet') ||
          lower.contains('socket') ||
          lower.contains('connect to the server')) {
        return offline;
      }
    }
    if (lower.contains('invalid credentials')) return invalidCredentials;
    if (lower.contains('email already in use') ||
        lower.contains('already registered')) {
      return emailAlreadyRegistered;
    }
    if (lower.contains('invalid or expired verification') ||
        lower.contains('verification token')) {
      return invalidVerificationLink;
    }
    if (lower.contains('duplicate swipe')) return alreadySwiped;
    if (lower.contains('filters_not_ready') ||
        lower.contains('partner choices')) {
      return filtersNotReady;
    }
    if (lower.contains('no active session') ||
        lower.contains('no active couple')) {
      return noActiveCouple;
    }
    if (lower.contains('filter') && lower.contains('no dishes')) {
      return noFilteredDishes;
    }
    return fallback ?? unexpected;
  }
}
