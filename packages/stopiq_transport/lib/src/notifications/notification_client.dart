import 'pending_unregister.dart';
import '../core/firebase/firebase_apps.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/firebase/firebase_providers.dart';

int notificationId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

Future<void> notificationChannels(
  FlutterLocalNotificationsPlugin plugin,
) async {
  for (final category in ['transport', 'safety', 'announcements']) {
    await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            'stopiq_$category',
            'StopIQ $category',
            importance: Importance.high,
          ),
        );
  }
}

Future<void> displayTransportMessage(
  RemoteMessage message,
  FlutterLocalNotificationsPlugin plugin,
) async {
  final type = message.data['type'],
      category = message.data['category'] ?? 'transport';
  final key = message.data['eventKey'] ?? message.messageId ?? '',
      group = message.data['tripId'] ?? category;
  final title = message.data['title'] ?? message.notification?.title,
      body = message.data['body'] ?? message.notification?.body;
  await plugin.show(
    notificationId(key),
    title,
    body,
    NotificationDetails(
      android: AndroidNotificationDetails(
        'stopiq_$category',
        'StopIQ $category',
        importance: Importance.high,
        priority: Priority.high,
        groupKey: group,
        tag: key,
        color: const Color(0xff10b981),
        styleInformation: BigTextStyleInformation(body ?? ''),
      ),
      iOS: DarwinNotificationDetails(
        threadIdentifier: group,
        interruptionLevel: category == 'safety' || type == 'bus_approaching'
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
    ),
    payload: jsonEncode(message.data),
  );
  if (defaultTargetPlatform == TargetPlatform.android) {
    await plugin.show(
      notificationId('group_$group'),
      'StopIQ',
      'Bus updates',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'stopiq_$category',
          'StopIQ $category',
          groupKey: group,
          setAsGroupSummary: true,
          onlyAlertOnce: true,
          groupAlertBehavior: GroupAlertBehavior.children,
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }
}

@pragma('vm:entry-point')
Future<void> stopiqMessageBackground(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) await FirebaseApps.getOrCreate();
  // APNs displays its alert payload. Android uses high-priority data messages
  // so the same category/group presentation works in every app lifecycle state.
  if (defaultTargetPlatform == TargetPlatform.android &&
      message.data['eventKey'] != null) {
    if (await SharedPreferencesAsync().getString('stopiqNotificationUid') !=
        message.data['recipientUid']) {
      return;
    }
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_stopiq'),
      ),
    );
    await notificationChannels(plugin);
    await displayTransportMessage(message, plugin);
  }
}

final notificationErrorProvider = StateProvider<String?>((ref) => null);
final notificationTapProvider = StateProvider<Map<String, dynamic>?>(
  (ref) => null,
);
final notificationClientProvider = Provider<NotificationClient>((ref) {
  final client = NotificationClient(ref);
  ref.onDispose(client.dispose);
  return client;
});

class NotificationClient {
  NotificationClient(this.ref);
  final Ref ref;
  final local = FlutterLocalNotificationsPlugin();
  StreamSubscription<String>? rotation;
  StreamSubscription<RemoteMessage>? foreground, opened;
  Timer? retry;
  Timer? cleanupRetry;
  Future<void>? cleaning;
  bool initialized = false;
  bool loggingOut = false;
  Future<void>? refreshing;
  Future<void>? initializing;
  PendingUnregister get pending => PendingUnregister(
    () => SharedPreferencesAsync().getString('stopiq.pendingUnregister'),
    (v) => SharedPreferencesAsync().setString('stopiq.pendingUnregister', v),
  );
  Future<void> retryPending() {
    if (!supported) return Future.value();
    cleanupRetry ??= Timer.periodic(
      const Duration(seconds: 60),
      (_) => retryPending(),
    );
    return cleaning ??= _retryPending().whenComplete(() => cleaning = null);
  }

  Future<void> _retryPending() async {
    try {
      final prefs = SharedPreferencesAsync();
      if (await prefs.getBool('stopiq.pendingTokenDelete') == true) {
        await messaging.deleteToken().timeout(const Duration(seconds: 8));
        await prefs.remove('stopiq.pendingTokenDelete');
      }
      final profile = ref.read(userProfileProvider).valueOrNull;
      if (profile == null) return;
      await pending.flush(
        uid: profile.uid,
        tenantId: profile.tenantId,
        branchId: profile.branchId,
        remove: (id) async {
          await ref
              .read(functionsProvider)
              .httpsCallable('unregisterNotificationDevice')
              .call({'deviceId': id})
              .timeout(const Duration(seconds: 8));
        },
      );
    } catch (_) {
      /* Durable retry stays pending; never bypass authorization. */
    }
  }

  Future<void> clearBadge() async {
    if (supported && defaultTargetPlatform == TargetPlatform.iOS) {
      await const MethodChannel(
        'stopiq/notifications',
      ).invokeMethod<void>('clearBadge');
    }
  }

  bool get supported =>
      !useEmulators &&
      !kIsWeb &&
      [
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform);
  FirebaseMessaging get messaging => FirebaseMessaging.instance;
  Future<String> deviceId() async {
    final prefs = SharedPreferencesAsync();
    var id = await prefs.getString('stopiqNotificationDeviceId');
    if (id == null) {
      id = List.generate(
        24,
        (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await prefs.setString('stopiqNotificationDeviceId', id);
    }
    return id;
  }

  Future<void> initialize() =>
      initializing ??= initializeNow().whenComplete(() => initializing = null);
  Future<void> initializeNow() async {
    if (!supported || initialized) return;
    await local.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_stopiq'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload != null) {
          ref.read(notificationTapProvider.notifier).state =
              Map<String, dynamic>.from(jsonDecode(response.payload!));
        }
      },
    );
    await notificationChannels(local);
    FirebaseMessaging.onBackgroundMessage(stopiqMessageBackground);
    await messaging.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );
    rotation = messaging.onTokenRefresh.listen((_) => refresh());
    foreground = FirebaseMessaging.onMessage.listen((message) async {
      final profile = ref.read(userProfileProvider).valueOrNull;
      if (profile == null ||
          message.data['tenantId'] != profile.tenantId ||
          message.data['recipientUid'] != profile.uid) {
        return;
      }
      await displayTransportMessage(message, local);
    });
    opened = FirebaseMessaging.onMessageOpenedApp.listen(
      (m) => ref.read(notificationTapProvider.notifier).state = m.data,
    );
    final launch = await local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true &&
        launch?.notificationResponse?.payload != null) {
      ref
          .read(notificationTapProvider.notifier)
          .state = Map<String, dynamic>.from(
        jsonDecode(launch!.notificationResponse!.payload!),
      );
    }
    final initial = await messaging.getInitialMessage();
    if (initial != null) {
      ref.read(notificationTapProvider.notifier).state = initial.data;
    }
    initialized = true;
    retry = Timer.periodic(const Duration(minutes: 5), (_) => refresh());
  }

  Future<void> refresh() {
    if (loggingOut) return Future.value();
    return refreshing ??= refreshNow().whenComplete(() => refreshing = null);
  }

  Future<void> refreshNow() async {
    if (!supported || ref.read(userProfileProvider).valueOrNull == null) return;
    final registeringUid = ref.read(userProfileProvider).valueOrNull?.uid;
    try {
      await retryPending();
      if (await SharedPreferencesAsync().getBool('stopiq.pendingTokenDelete') ==
          true) {
        return;
      }
      await initialize();
      final settings = await messaging.getNotificationSettings();
      if (![
        AuthorizationStatus.authorized,
        AuthorizationStatus.provisional,
      ].contains(settings.authorizationStatus)) {
        return;
      }
      // APNs must register before getToken on iOS; the periodic refresh retries safely.
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          await messaging.getAPNSToken() == null) {
        return;
      }
      final token = await messaging.getToken();
      if (token == null) return;
      final info = await PackageInfo.fromPlatform();
      if (ref.read(firebaseAuthProvider).currentUser?.uid != registeringUid ||
          ref.read(userProfileProvider).valueOrNull?.uid != registeringUid) {
        return;
      }
      final registeredDeviceId = await deviceId();
      await ref
          .read(functionsProvider)
          .httpsCallable('registerNotificationDevice')
          .call({
            'deviceId': registeredDeviceId,
            'token': token,
            'platform': defaultTargetPlatform == TargetPlatform.iOS
                ? 'ios'
                : 'android',
            'appVersion': '${info.version}+${info.buildNumber}',
            'locale': PlatformDispatcher.instance.locale.toLanguageTag(),
          });
      final uid = ref.read(userProfileProvider).valueOrNull?.uid;
      if (uid != null &&
          uid == registeringUid &&
          ref.read(firebaseAuthProvider).currentUser?.uid == uid) {
        final profile = ref.read(userProfileProvider).valueOrNull;
        if (profile != null) {
          final prefs = SharedPreferencesAsync();
          await prefs.setString('stopiqNotificationUid', uid);
          // Identifiers only, so a terminal token error can queue unregister
          // even when the profile stream itself has already failed.
          await prefs.setString(
            'stopiq.notificationScope',
            jsonEncode({
              'uid': uid,
              'tenantId': profile.tenantId,
              'branchId': profile.branchId,
              'deviceId': registeredDeviceId,
            }),
          );
        }
      }
      ref.read(notificationErrorProvider.notifier).state = null;
    } catch (e) {
      ref.read(notificationErrorProvider.notifier).state =
          'Notifications could not register: $e';
    }
  }

  Future<void> requestPermission(BuildContext context) async {
    if (!supported) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bus updates, even when StopIQ is closed'),
        content: const Text(
          'Allow notifications for approaching buses, boarding, delays and safety alerts. You can mute children, choose event types and set quiet hours in settings. Safety alerts bypass those preferences. Your phone’s notification settings still apply.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    await SharedPreferencesAsync().setBool(
      'stopiqNotificationRationaleShown',
      true,
    );
    if (accepted != true) return;
    try {
      await initialize();
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      await refresh();
    } catch (e) {
      ref.read(notificationErrorProvider.notifier).state = '$e';
    }
  }

  Future<void> login(BuildContext context) async {
    if (!supported) return;
    loggingOut = false;
    await refreshing;
    await refresh();
    await clearBadge();
    if (await SharedPreferencesAsync().getBool(
              'stopiqNotificationRationaleShown',
            ) !=
            true &&
        context.mounted) {
      await requestPermission(context);
    }
  }

  /// Queue before network work. Local sign-out must not depend on this succeeding.
  Future<void> beforeLogout() async {
    loggingOut = true;
    final prefs = SharedPreferencesAsync();
    await prefs.remove(
      'stopiqNotificationUid',
    ); // Blocks stale background display.
    if (!supported) {
      await prefs.remove('stopiq.notificationScope');
      return;
    }
    try {
      await refreshing?.timeout(const Duration(seconds: 8));
    } catch (_) {
      /* Logout wins over a stalled registration. */
    }
    final profile = ref.read(userProfileProvider).valueOrNull;
    final storedScope = await _storedRegistrationScope(prefs);
    final registration = profile == null
        ? storedScope
        : {
            'uid': profile.uid,
            'tenantId': profile.tenantId,
            'branchId': profile.branchId,
            'deviceId': storedScope?['deviceId'] ?? await deviceId(),
          };
    if (registration != null) {
      await pending.add(registration);
    }
    await prefs.setBool('stopiq.pendingTokenDelete', true);
    // Future accounts use a new registration id, so a delayed unregister can
    // never delete a later login's registration.
    await prefs.remove('stopiqNotificationDeviceId');
    await prefs.remove('stopiq.notificationScope');
    await retryPending();
    await local.cancelAll();
  }

  Future<Map<String, dynamic>?> _storedRegistrationScope(
    SharedPreferencesAsync prefs,
  ) async {
    try {
      final raw = await prefs.getString('stopiq.notificationScope');
      if (raw == null) return null;
      final value = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if ([
        'uid',
        'tenantId',
        'branchId',
        'deviceId',
      ].any((key) => value[key] is! String || (value[key] as String).isEmpty)) {
        return null;
      }
      return value;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    rotation?.cancel();
    foreground?.cancel();
    opened?.cancel();
    retry?.cancel();
    cleanupRetry?.cancel();
  }
}
