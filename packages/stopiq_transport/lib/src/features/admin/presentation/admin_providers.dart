import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/core/models/user_profile.dart';
import 'package:stopiq_transport/src/features/admin/data/admin_repository.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/driver/domain/route_submission_model.dart';

/// Exposes the [AdminRepository] configured with the current admin's schoolId.
final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  final userProfile = ref.watch(userProfileProvider).asData?.value;

  final schoolId =
      userProfile?.scopePath ??
      (throw StateError(
        'Sign in with transport claims',
      )); // Fallback for tests or initial setup
  return AdminRepository(
    firestore,
    schoolId,
    userProfile!.uid,
    ref.watch(functionsProvider),
  );
});

/// Watches the list of routes for the school.
final adminRoutesStreamProvider = StreamProvider.autoDispose<List<RouteModel>>((
  ref,
) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'transport_admin') {
    return Stream.value([]);
  }
  final repository = ref.watch(adminRepositoryProvider);
  return repository.watchRoutes().scoped(ref.watch(scopedListenersProvider));
});

/// Watches the list of buses for the school.
final adminBusesStreamProvider = StreamProvider.autoDispose<List<BusModel>>((
  ref,
) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'transport_admin') {
    return Stream.value([]);
  }
  final repository = ref.watch(adminRepositoryProvider);
  return repository.watchBuses().scoped(ref.watch(scopedListenersProvider));
});

/// Watches the list of students for the school.
final adminStudentsStreamProvider =
    StreamProvider.autoDispose<List<StudentModel>>((ref) {
      if (ref.watch(userProfileProvider).asData?.value?.role !=
          'transport_admin') {
        return Stream.value([]);
      }
      final repository = ref.watch(adminRepositoryProvider);
      return repository.watchStudents().scoped(
        ref.watch(scopedListenersProvider),
      );
    });

/// Watches the list of drivers in the school.
final adminDriversStreamProvider =
    StreamProvider.autoDispose<List<UserProfile>>((ref) {
      if (ref.watch(userProfileProvider).asData?.value?.role !=
          'transport_admin') {
        return Stream.value([]);
      }
      final repository = ref.watch(adminRepositoryProvider);
      return repository.watchDrivers().scoped(
        ref.watch(scopedListenersProvider),
      );
    });

/// Watches the list of parents in the school.
final adminParentsStreamProvider =
    StreamProvider.autoDispose<List<UserProfile>>((ref) {
      if (ref.watch(userProfileProvider).asData?.value?.role !=
          'transport_admin') {
        return Stream.value([]);
      }
      final repository = ref.watch(adminRepositoryProvider);
      return repository.watchParents().scoped(
        ref.watch(scopedListenersProvider),
      );
    });

/// Watches pending route submissions.
final adminPendingSubmissionsStreamProvider =
    StreamProvider.autoDispose<List<RouteSubmission>>((ref) {
      if (ref.watch(userProfileProvider).asData?.value?.role !=
          'transport_admin') {
        return Stream.value([]);
      }
      final repository = ref.watch(adminRepositoryProvider);
      return repository.watchPendingSubmissions().scoped(
        ref.watch(scopedListenersProvider),
      );
    });
