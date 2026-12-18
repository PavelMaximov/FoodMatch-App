const passwordRecoveryRedirect = 'foodmatch://reset-password';

bool isPasswordRecoveryRoute(Uri uri) =>
    uri.scheme == 'foodmatch' && uri.host == 'reset-password';

String? passwordRecoveryCode(Uri uri) {
  if (!isPasswordRecoveryRoute(uri) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.path.isNotEmpty ||
      uri.fragment.isNotEmpty ||
      uri.queryParameters.containsKey('error') ||
      uri.queryParameters.containsKey('error_code') ||
      uri.queryParameters.containsKey('error_description')) {
    return null;
  }

  final codes = uri.queryParametersAll['code'];
  if (codes == null || codes.length != 1 || codes.single.trim().isEmpty) {
    return null;
  }
  return codes.single;
}
