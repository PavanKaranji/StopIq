import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repository handling authentication requests using Firebase Auth.
class AuthRepository {
  final FirebaseAuth _auth;

  final Future<void> Function()? beforeLogout;
  AuthRepository(this._auth, {this.beforeLogout});

  /// Current authenticated user (if any).
  User? get currentUser => _auth.currentUser;

  /// Sign in with email and password.
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    return await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Sign out current user.
  Future<void> signOut() async {
    try {
      try {
        await SharedPreferencesAsync().remove('stopiq.cachedAuthUid');
      } catch (_) {
        // Local auth removal and the queued server cleanup still take priority.
      }
    } finally {
      try {
        await beforeLogout?.call();
      } finally {
        await _auth.signOut();
      }
    }
  }

  /// Verify phone number and send OTP code.
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required void Function(String verificationId, int? forceResendingToken)
    onCodeSent,
    required void Function(FirebaseAuthException error) onVerificationFailed,
    required void Function(PhoneAuthCredential credential)
    onVerificationCompleted,
    void Function(String verificationId)? onAutoRetrievalTimeout,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    await _auth.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      timeout: timeout,
      verificationCompleted: onVerificationCompleted,
      verificationFailed: onVerificationFailed,
      codeSent: onCodeSent,
      codeAutoRetrievalTimeout: onAutoRetrievalTimeout ?? (_) {},
    );
  }

  /// Sign in directly with an [AuthCredential] (used for auto-verified phone on Android).
  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    return await _auth.signInWithCredential(credential);
  }

  /// Sign in with the provided verification ID and OTP code.
  Future<UserCredential> signInWithPhoneCredential({
    required String verificationId,
    required String smsCode,
  }) async {
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    return await _auth.signInWithCredential(credential);
  }
}
