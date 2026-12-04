# stopiq_transport

Self-contained Flutter transport feature package, extracted from the accepted StopIQ M1 app. Retains Riverpod and go_router, existing UI, packaged image assets, claims-based access, named Firestore `transport`, and RTDB telemetry. Does not initialize Firebase or create another identity system.

The public API is `package:stopiq_transport/stopiq_transport.dart`. Mount `TransportModuleScope` under a host MaterialApp/Navigator with the host FirebaseApp, SharedPreferences, RTDB URL and a `TenantAuthAdapter`. Its isolated provider container prevents transport state from being inherited accidentally from other mounted modules; token changes continue through the supplied adapter. `TransportHome` selects the permitted role home. In-module detail navigation uses the host Navigator without reserving absolute host routes.

`FirebaseTenantAuthAdapter` reads the existing Auth token. A host adapter can instead implement `watchContext()` using its verified token stream and `TenantContext.fromClaims`. Missing/invalid scope fails closed. `guardianOf` is an immutable hint; guardian-filtered snapshots and backend rules remain authoritative.

`LiveTripRepository` provides typed RTDB reads/writes; `liveTripPositionProvider(tripId)` is the Riverpod stream boundary. Only server-created active grants authorize writes. GPS simulation/recording remains TODO(M3+) and never provides fabricated production data as a permission fallback.

Standalone entrypoints remain in `mobile/lib/main.dart` and `mobile/lib/main_driver.dart`. Full host mount example, emulator commands and contracts: [INTEGRATION.md](../../docs/INTEGRATION.md).

Run `flutter pub get`, `flutter analyze`, and `flutter test` in this directory. Run the standalone app's regression tests separately in `mobile/`.
