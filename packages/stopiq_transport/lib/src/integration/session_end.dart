import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';

/// True only for failures that mean the persisted Firebase session is unusable.
/// This is applied to session/token streams, never to credential-entry errors.
bool isEndedFirebaseSession(Object error) {
  String? code;
  String? message;
  if (error is FirebaseAuthException) {
    code = error.code;
    message = error.message;
  } else if (error is PlatformException) {
    code = error.code;
    message = error.message;
  } else {
    return false;
  }

  // Both supported exception types expose a non-null code. Keep nullability
  // only on the optional message; there is no null-code fallback to apply.
  final normalized = code
      .toLowerCase()
      .split('/')
      .last
      .replaceAll('_', '-');
  const endedCodes = {
    'invalid-refresh-token',
    'user-not-found',
    'user-disabled',
    'id-token-revoked',
    'user-token-expired',
    'token-expired',
    'session-expired',
    'invalid-user-token',
  };
  if (endedCodes.contains(normalized)) return true;

  final upperMessage = (message ?? '').toUpperCase();
  return normalized == 'unknown' &&
      RegExp(
        r'\b(INVALID_REFRESH_TOKEN|USER_NOT_FOUND|USER_DISABLED|ID_TOKEN_REVOKED|USER_TOKEN_EXPIRED|TOKEN_EXPIRED|INVALID_USER_TOKEN)\b',
      ).hasMatch(upperMessage);
}

String endedSessionMessage(Object error) {
  final code = error is FirebaseAuthException
      ? error.code.toLowerCase().split('/').last.replaceAll('_', '-')
      : error is PlatformException
      ? error.code.toLowerCase().split('/').last.replaceAll('_', '-')
      : '';
  if (code == 'user-not-found' ||
      code == 'user-disabled' ||
      code == 'id-token-revoked') {
    return 'Your access is no longer active. Contact your school administrator.';
  }
  return 'Your session expired. Sign in again.';
}

/// Handles Auth SDKs that silently discard a persisted user after the emulator
/// or server invalidates its refresh token instead of emitting a stream error.
Future<User?> reconcilePersistedAuthEvent({
  required User? user,
  required Future<String?> Function() readCachedUid,
  required Future<void> Function(String uid) persistUid,
  required Future<void> Function() clearCachedUid,
}) async {
  if (user != null) {
    await persistUid(user.uid);
    return user;
  }
  final cachedUid = await readCachedUid();
  if (cachedUid != null && cachedUid.isNotEmpty) {
    await clearCachedUid();
    throw FirebaseAuthException(code: 'session-expired');
  }
  return null;
}

/// Refreshes once at process startup to ask the server whether the cached
/// session is still valid. Offline/transient errors preserve the cached session.
Future<User?> verifyInitialFirebaseUser(User? user) async {
  if (user == null) return null;
  try {
    await user.getIdToken(true);
  } catch (error) {
    if (isEndedFirebaseSession(error)) rethrow;
  }
  return user;
}
