export 'scoped_listeners.dart';
import '../../integration/tenant_context.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../integration/session_end.dart';

const useEmulators = bool.fromEnvironment(
  'USE_FIREBASE_EMULATORS',
  defaultValue: String.fromEnvironment('APP_ENV', defaultValue: 'dev') == 'dev',
);
const emulatorHost = String.fromEnvironment(
  'EMULATOR_HOST',
  defaultValue: '127.0.0.1',
);
final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instance,
);
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'transport',
  ),
);
final functionsProvider = Provider<FirebaseFunctions>(
  (ref) => FirebaseFunctions.instance,
);
final realtimeProvider = Provider<FirebaseDatabase>(
  (ref) => FirebaseDatabase.instanceFor(
    app: Firebase.app(),
    databaseURL: useEmulators
        ? 'https://demo-stopiq-default-rtdb.firebaseio.com'
        : const String.fromEnvironment('FIREBASE_DATABASE_URL'),
  ),
);
final authSessionEventsProvider = Provider<Stream<User?> Function()>((ref) {
  final auth = ref.watch(firebaseAuthProvider);
  return () {
    var first = true;
    return auth.idTokenChanges().asyncMap((user) async {
      final prefs = SharedPreferencesAsync();
      final restored = await reconcilePersistedAuthEvent(
        user: user,
        readCachedUid: () => prefs.getString('stopiq.cachedAuthUid'),
        persistUid: (uid) => prefs.setString('stopiq.cachedAuthUid', uid),
        clearCachedUid: () => prefs.remove('stopiq.cachedAuthUid'),
      );
      if (!first) return restored;
      first = false;
      return verifyInitialFirebaseUser(restored);
    });
  };
});
final authStateChangesProvider = StreamProvider<User?>(
  (ref) => ref.watch(authSessionEventsProvider)(),
);

UserProfile profileFromClaims(
  String uid,
  Map<String, dynamic> claims, {
  String? email,
  String? phone,
  String? name,
}) {
  final scope = TenantContext.fromClaims(uid, claims);
  return UserProfile(
    uid: uid,
    email: email,
    phoneNumber: phone,
    name: name ?? 'Transport user',
    role: scope.role,
    schoolId: scope.branchId,
    tenantId: scope.tenantId,
    branchId: scope.branchId,
    createdAt: DateTime(1970),
    updatedAt: DateTime(1970),
  );
}

final tenantAuthAdapterProvider = Provider<TenantAuthAdapter>(
  (ref) => FirebaseTenantAuthAdapter(
    ref.watch(firebaseAuthProvider),
    userEvents: ref.watch(authSessionEventsProvider)(),
  ),
);
final tenantContextProvider = StreamProvider<TenantContext?>(
  (ref) => ref.watch(tenantAuthAdapterProvider).watchContext(),
);
final driverOnlyProvider = Provider<bool>((ref) => false);
final userProfileProvider = StreamProvider<UserProfile?>((ref) async* {
  final scope = await ref.watch(tenantContextProvider.future);
  if (scope == null) {
    yield null;
    return;
  }
  if (ref.watch(driverOnlyProvider) && scope.role != 'driver') {
    throw StateError(
      'This entrypoint is for drivers. Open the main app for your role.',
    );
  }
  final user = ref.read(firebaseAuthProvider).currentUser;
  yield profileFromClaims(
    scope.uid,
    {
      'tenantId': scope.tenantId,
      'branchId': scope.branchId,
      'role': scope.role,
      'guardianOf': scope.guardianOf,
    },
    email: user?.email,
    phone: user?.phoneNumber,
    name: user?.displayName,
  );
});
