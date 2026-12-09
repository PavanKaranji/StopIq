import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/firebase/firebase_providers.dart';
import '../core/router/router.dart';
import '../features/parent/presentation/parent_providers.dart';
import 'notification_client.dart';

final notificationNavigateProvider = Provider<void Function(String)>(
  (ref) => ref.read(routerProvider).go,
);

class NotificationLifecycle extends ConsumerStatefulWidget {
  const NotificationLifecycle({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<NotificationLifecycle> createState() =>
      _NotificationLifecycleState();
}

class _NotificationLifecycleState extends ConsumerState<NotificationLifecycle>
    with WidgetsBindingObserver {
  String? uid;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(notificationClientProvider).retryPending();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(notificationClientProvider).retryPending();
      ref.read(notificationClientProvider).refresh();
      ref.read(notificationClientProvider).clearBadge();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final tap = ref.watch(notificationTapProvider);
    if (profile?.uid != uid) {
      uid = profile?.uid;
      if (uid != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.read(notificationClientProvider).login(context);
        });
      }
    }
    if (profile != null && tap != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        ref.read(notificationTapProvider.notifier).state = null;
        if (tap['tenantId'] != profile.tenantId ||
            (tap['recipientUid'] != null &&
                tap['recipientUid'] != profile.uid)) {
          return;
        }
        try {
          await ref
              .read(firestoreProvider)
              .doc(
                '${profile.scopePath}/users/${profile.uid}/inbox/${tap['eventKey']}',
              )
              .update({'read': true});
        } catch (e) {
          ref.read(notificationErrorProvider.notifier).state =
              'Could not mark notification read: $e';
        }
        if (!mounted) return;
        final navigate = ref.read(notificationNavigateProvider);
        if (profile.role == 'transport_admin') {
          navigate(
            '/admin/notifications/${Uri.encodeComponent(tap['eventKey'] as String)}',
          );
        } else if (profile.role == 'parent' &&
            tap['branchId'] == profile.branchId) {
          ref.read(selectedChildIdProvider.notifier).state =
              tap['studentId'] as String?;
          navigate(
            ['admin_broadcast', 'route_changed'].contains(tap['type'])
                ? '/parent'
                : '/parent/trips/${Uri.encodeComponent(tap['tripId'] as String? ?? '')}?child=${Uri.encodeComponent(tap['studentId'] as String? ?? '')}',
          );
        }
      });
    }
    return widget.child;
  }
}
