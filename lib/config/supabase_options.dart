/// Public app configuration supplied with Flutter --dart-define values.
class SupabaseOptionsVelia {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  static bool get configured => url.startsWith('https://') && publishableKey.isNotEmpty;
}
