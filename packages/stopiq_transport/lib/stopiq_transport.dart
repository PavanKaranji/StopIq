library;

export 'src/app.dart';
export 'src/integration/tenant_context.dart';
export 'src/integration/erp_session.dart'
    show erpAccessEnabled, clearLegacyPhoneProof;
export 'src/integration/transport_module.dart';
export 'src/live/live_trip_repository.dart';
export 'src/core/firebase/firebase_providers.dart';
export 'src/core/firebase/firebase_bootstrap.dart';
export 'src/core/theme/theme_providers.dart' show sharedPreferencesProvider;

export 'src/maps/transport_map.dart';
export 'src/maps/route_editor.dart';
export 'src/tracking/location_access.dart';

export 'src/notifications/notification_client.dart';
export 'src/notifications/notification_screens.dart';
export 'src/notifications/notification_lifecycle.dart';
