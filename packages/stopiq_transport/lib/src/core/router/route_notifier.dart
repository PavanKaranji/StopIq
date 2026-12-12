import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/auth/presentation/auth_providers.dart';

/// A [Listenable] implementation that notifies listeners when auth or profile state changes.
///
/// Used by [GoRouter]'s refreshListenable to trigger redirects on authentication shifts.
class RouterNotifier extends ChangeNotifier {
  final Ref _ref;

  RouterNotifier(this._ref) {
    // Listen to auth changes
    _ref.listen(authStateChangesProvider, (_, next) {
      notifyListeners();
      if (next.hasError) {
        unawaited(
          _ref
              .read(endedFirebaseSessionHandlerProvider)
              .handle(next.error!),
        );
      }
    });
    // Listen to user profile changes (role updates, claim assignments)
    _ref.listen(userProfileProvider, (_, next) {
      notifyListeners();
      if (next.hasError) {
        unawaited(
          _ref
              .read(endedFirebaseSessionHandlerProvider)
              .handle(next.error!),
        );
      }
    });
  }
}

/// Provider exposing the [RouterNotifier].
final routerNotifierProvider = Provider<RouterNotifier>((ref) {
  return RouterNotifier(ref);
});
