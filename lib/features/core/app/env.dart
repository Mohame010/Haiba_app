/// Supplied at build/run time with --dart-define-from-file.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

void validateEnvironment() {
  if (supabaseUrl.isEmpty || anonKey.isEmpty) {
    throw StateError(
      'Missing SUPABASE_URL or SUPABASE_ANON_KEY. '
      'Pass --dart-define-from-file=env.json.',
    );
  }
  final uri = Uri.tryParse(supabaseUrl);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw StateError('SUPABASE_URL must be a valid HTTPS URL.');
  }
}
