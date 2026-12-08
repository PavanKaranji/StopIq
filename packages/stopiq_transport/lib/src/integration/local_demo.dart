/// Explicit, default-off local demo mode. Never weakens production endpoints.
const localDemoRequested = bool.fromEnvironment('STOPIQ_LOCAL_DEMO');
const localDemoEnabled =
    localDemoRequested &&
    bool.fromEnvironment('USE_FIREBASE_EMULATORS') &&
    String.fromEnvironment('APP_ENV', defaultValue: 'dev') == 'dev';

bool localDemoHost(String host, String configuredHost) {
  if (host != configuredHost) return false;
  if (['localhost', '127.0.0.1', '::1'].contains(host)) return true;
  final parts = host.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
    return false;
  }
  return parts[0] == 10 ||
      (parts[0] == 172 && parts[1]! >= 16 && parts[1]! <= 31) ||
      (parts[0] == 192 && parts[1] == 168);
}
