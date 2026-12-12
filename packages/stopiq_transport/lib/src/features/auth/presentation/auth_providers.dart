import '../../../integration/erp_session.dart';
import '../../../integration/session_end.dart';
import 'package:flutter/material.dart';
import '../../../notifications/notification_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/auth/data/auth_repository.dart';

final sessionEndedMessageProvider = StateProvider<String?>((ref) => null);

final endedFirebaseSessionHandlerProvider = Provider<EndedFirebaseSessionHandler>(
  (ref) {
    return EndedFirebaseSessionHandler(
      signOut: () async {
        try {
          await ref.read(authRepositoryProvider).signOut();
        } catch (_) {
          // AuthRepository clears Firebase locally even when cleanup is queued.
        }
      },
      showMessage: (message) {
        ref.read(sessionEndedMessageProvider.notifier).state = message;
      },
    );
  },
);

class EndedFirebaseSessionHandler {
  EndedFirebaseSessionHandler({
    required this.signOut,
    required this.showMessage,
  });

  final Future<void> Function() signOut;
  final void Function(String message) showMessage;
  Future<void>? _ending;

  Future<void> handle(Object error) {
    if (!isEndedFirebaseSession(error)) return Future.value();
    return _ending ??= _end(error).whenComplete(() => _ending = null);
  }

  Future<void> _end(Object error) async {
    showMessage(endedSessionMessage(error));
    await signOut();
  }
}

/// Provides the [AuthRepository] instance.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final auth = ref.watch(firebaseAuthProvider);
  return AuthRepository(
    auth,
    beforeLogout: () async {
      Object? failure;
      try {
        await ref.read(scopedListenersProvider).pause();
      } catch (e) {
        failure = e;
      }
      // All cleanup paths run; a remote/plugin error cannot retain local auth.
      try {
        await ref.read(notificationClientProvider).beforeLogout();
      } catch (e) {
        failure = e;
      }
      try {
        if (erpAccessEnabled) {
          await ref.read(erpSessionProvider.notifier).logout();
        }
      } catch (e) {
        failure ??= e;
      }
      if (failure != null) throw failure;
    },
  );
});

/// Holds the active Firebase Auth verification ID for SMS login.
final verificationIdProvider = StateProvider<String?>((ref) => null);

/// StateNotifier that manages login operation status.
class LoginController extends StateNotifier<AsyncValue<void>> {
  final AuthRepository _repository;
  final Ref _ref;

  LoginController(this._repository, this._ref) : super(const AsyncData(null));

  Future<void> login(String email, String password) async {
    _ref.read(sessionEndedMessageProvider.notifier).state = null;
    state = const AsyncLoading();
    try {
      await _repository.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      _ref.read(scopedListenersProvider).resume();
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  /// Sends a verification SMS to the specified phone number.
  Future<void> sendVerificationCode(String phoneNumber) async {
    _ref.read(sessionEndedMessageProvider.notifier).state = null;
    state = const AsyncLoading();
    try {
      await _repository.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        onCodeSent: (verificationId, forceResendingToken) {
          _ref.read(verificationIdProvider.notifier).state = verificationId;
          state = const AsyncData(null);
        },
        onVerificationFailed: (error) {
          state = AsyncError(error, StackTrace.current);
        },
        onVerificationCompleted: (credential) async {
          // On Android auto-verification: use the credential directly,
          // do NOT rely on verificationIdProvider which may still be null.
          try {
            await _repository.signInWithCredential(credential);
            _ref.read(scopedListenersProvider).resume();
            state = const AsyncData(null);
          } catch (e, st) {
            state = AsyncError(e, st);
          }
        },
        onAutoRetrievalTimeout: (verificationId) {
          state = AsyncError(
            'SMS auto-retrieval timed out. Please enter the OTP code manually.',
            StackTrace.current,
          );
        },
      );
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  /// Signs in using the SMS code and verification ID.
  Future<void> verifyOtp(String smsCode) async {
    _ref.read(sessionEndedMessageProvider.notifier).state = null;
    state = const AsyncLoading();
    final verificationId = _ref.read(verificationIdProvider);
    if (verificationId == null || verificationId.isEmpty) {
      state = AsyncError('No active verification session.', StackTrace.current);
      return;
    }

    try {
      await _repository.signInWithPhoneCredential(
        verificationId: verificationId,
        smsCode: smsCode,
      );
      _ref.read(verificationIdProvider.notifier).state = null;
      _ref.read(scopedListenersProvider).resume();
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  /// Resets the phone verification state (e.g. when switching tabs).
  void resetPhoneState() {
    _ref.read(verificationIdProvider.notifier).state = null;
    state = const AsyncData(null);
  }
}

/// Provides [LoginController] instances.
final loginControllerProvider =
    StateNotifierProvider<LoginController, AsyncValue<void>>((ref) {
      final repository = ref.watch(authRepositoryProvider);
      return LoginController(repository, ref);
    });

Future<void> signOutTransport(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(authRepositoryProvider).signOut();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Signed out on this device. Some cleanup is pending: $e',
          ),
        ),
      );
    }
  }
}
