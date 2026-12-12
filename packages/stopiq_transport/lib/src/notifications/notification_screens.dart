import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/firebase/firebase_providers.dart';
import '../features/parent/presentation/parent_providers.dart';
import 'notification_client.dart';

const notificationTypes = [
  'trip_started',
  'bus_approaching',
  'bus_arrived',
  'student_boarded',
  'student_dropped',
  'trip_delayed',
  'route_changed',
  'trip_ended',
  'driver_stale',
  'sos_alert',
  'admin_broadcast',
];
String? notificationUserPath(Ref ref) {
  final p = ref.watch(userProfileProvider).asData?.value;
  return p == null
      ? null
      : 'tenants/${p.tenantId}/branches/${p.branchId}/users/${p.uid}';
}

final notificationInboxProvider =
    StreamProvider.autoDispose<
      List<QueryDocumentSnapshot<Map<String, dynamic>>>
    >((ref) {
      final path = notificationUserPath(ref);
      if (path == null) return Stream.value([]);
      return ref
          .watch(firestoreProvider)
          .collection('$path/inbox')
          .orderBy('createdAt', descending: true)
          .limit(200)
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((s) => s.docs);
    });
final notificationPreferencesProvider =
    StreamProvider.autoDispose<Map<String, dynamic>>((ref) {
      final path = notificationUserPath(ref);
      if (path == null) return Stream.value({});
      return ref
          .watch(firestoreProvider)
          .doc('$path/preferences/notifications')
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((s) => s.data() ?? {});
    });
final deliveryLogProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      final p = ref.watch(userProfileProvider).asData?.value;
      if (p == null || p.role != 'transport_admin') return Stream.value([]);
      return ref
          .watch(firestoreProvider)
          .collection(
            'tenants/${p.tenantId}/branches/${p.branchId}/notificationEvents',
          )
          .where(
            'createdAt',
            isGreaterThan: DateTime.now()
                .subtract(const Duration(hours: 24))
                .millisecondsSinceEpoch,
          )
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((s) => s.docs.map((d) => d.data()).toList());
    });

void openNotification(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> data,
) {
  final p = ref.read(userProfileProvider).valueOrNull;
  if (p == null || data['tenantId'] != p.tenantId) return;
  if (p.role == 'transport_admin') {
    context.go(
      '/admin/notifications/${Uri.encodeComponent(data['eventKey'] as String)}',
    );
  } else if (p.role == 'parent' && data['branchId'] == p.branchId) {
    ref.read(selectedChildIdProvider.notifier).state =
        data['studentId'] as String? ??
        (data['studentIds'] as List?)?.firstOrNull as String?;
    context.go(
      ['admin_broadcast', 'route_changed'].contains(data['type'])
          ? '/parent'
          : '/parent/trips/${Uri.encodeComponent(data['tripId'] as String? ?? '')}?child=${Uri.encodeComponent(data['studentId'] as String? ?? '')}',
    );
  } else if (p.role == 'driver') {
    context.go('/driver');
  }
}

class NotificationInboxScreen extends ConsumerWidget {
  const NotificationInboxScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(userProfileProvider).asData?.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => context.push('/notifications/settings'),
          ),
          if (p?.role == 'transport_admin')
            IconButton(
              icon: const Icon(Icons.campaign),
              onPressed: () => context.push('/admin/broadcast'),
            ),
        ],
      ),
      body: ref
          .watch(notificationInboxProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (rows) => rows.isEmpty
                ? const Center(child: Text('No notifications yet.'))
                : ListView(
                    children: rows.map((r) {
                      final d = r.data();
                      return ListTile(
                        leading: Icon(
                          d['read'] == true
                              ? Icons.drafts
                              : Icons.mark_email_unread,
                        ),
                        title: Text(d['title'] ?? 'StopIQ'),
                        subtitle: Text(d['body'] ?? ''),
                        onTap: () async {
                          await r.reference.update({'read': true});
                          if (context.mounted) {
                            openNotification(context, ref, d);
                          }
                        },
                      );
                    }).toList(),
                  ),
          ),
    );
  }
}

class NotificationDetailScreen extends ConsumerWidget {
  const NotificationDetailScreen({super.key, required this.eventKey});
  final String eventKey;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(userProfileProvider).asData?.value;
    if (p == null) return const SizedBox.shrink();
    final doc = ref
        .watch(firestoreProvider)
        .doc(
          'tenants/${p.tenantId}/branches/${p.branchId}/users/${p.uid}/inbox/$eventKey',
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Transport alert')),
      body: StreamBuilder(
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text('${snapshot.error}');
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snapshot.data?.data();
          if (d == null) return const Center(child: Text('Alert unavailable.'));
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d['title'] ?? '',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                Text(d['body'] ?? ''),
                Text(
                  'Bus: ${d['busId']}\nTrip: ${d['tripId']}\nBranch: ${d['branchId']}',
                ),
                const Text(
                  'For SOS, contact the driver and follow your school emergency procedure.',
                ),
                TextButton(
                  onPressed: () => doc.update({'read': true}),
                  child: const Text('Mark read'),
                ),
              ],
            ),
          );
        },
        stream: doc.snapshots().scoped(ref.watch(scopedListenersProvider)),
      ),
    );
  }
}

class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});
  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsState();
}

class _NotificationSettingsState
    extends ConsumerState<NotificationSettingsScreen> {
  Map<String, dynamic>? draft;
  String? error;
  bool saving = false;
  @override
  Widget build(BuildContext context) {
    final source = ref.watch(notificationPreferencesProvider);
    final children =
        ref.watch(userProfileProvider).asData?.value?.role == 'parent'
        ? ref.watch(parentChildrenProvider).valueOrNull ?? []
        : [];
    if (source.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (source.hasError) {
      return Scaffold(body: Center(child: Text('${source.error}')));
    }
    draft ??= {
      'language': 'en',
      'events': {for (final t in notificationTypes) t: true},
      'mutedChildren': <String>[],
      'quiet': {
        'enabled': false,
        'start': '22:00',
        'end': '06:00',
        'timeZone': 'Asia/Kolkata',
      },
      ...source.valueOrNull ?? {},
    };
    final d = draft!,
        events = Map<String, dynamic>.from(d['events'] as Map),
        muted = List<String>.from(d['mutedChildren'] as List),
        quiet = Map<String, dynamic>.from(d['quiet'] as Map);
    void change(String key, dynamic value) => setState(() => d[key] = value);
    return Scaffold(
      appBar: AppBar(title: const Text('Notification settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton(
            onPressed: () =>
                ref.read(notificationClientProvider).requestPermission(context),
            child: const Text('Allow device notifications'),
          ),
          if (ref.watch(notificationErrorProvider) != null)
            Text(ref.watch(notificationErrorProvider)!),
          DropdownButton<String>(
            value: d['language'],
            items: const [
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'kn', child: Text('ಕನ್ನಡ')),
            ],
            onChanged: (v) => change('language', v),
          ),
          for (final t in notificationTypes.where(
            (t) => !['sos_alert', 'driver_stale'].contains(t),
          ))
            SwitchListTile(
              title: Text(t.replaceAll('_', ' ')),
              value: events[t] != false,
              onChanged: (v) {
                events[t] = v;
                change('events', events);
              },
            ),
          const Text(
            'Safety alerts cannot be muted. System notification settings still apply.',
          ),
          for (final child in children)
            CheckboxListTile(
              title: Text('Mute ${child.name}'),
              value: muted.contains(child.studentId),
              onChanged: (v) {
                v == true
                    ? muted.add(child.studentId)
                    : muted.remove(child.studentId);
                change('mutedChildren', muted);
              },
            ),
          SwitchListTile(
            title: const Text('Quiet hours'),
            value: quiet['enabled'] == true,
            onChanged: (v) {
              quiet['enabled'] = v;
              change('quiet', quiet);
            },
          ),
          for (final key in ['start', 'end'])
            ListTile(
              title: Text('$key: ${quiet[key]}'),
              onTap: () async {
                final parts = (quiet[key] as String).split(':');
                final value = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(
                    hour: int.parse(parts[0]),
                    minute: int.parse(parts[1]),
                  ),
                );
                if (value != null) {
                  quiet[key] =
                      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
                  change('quiet', quiet);
                }
              },
            ),
          TextFormField(
            initialValue: quiet['timeZone'],
            decoration: const InputDecoration(
              labelText: 'Time zone (IANA, e.g. Asia/Kolkata)',
            ),
            onChanged: (v) {
              quiet['timeZone'] = v;
              d['quiet'] = quiet;
            },
          ),
          if (error != null) Text(error!),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    setState(() => saving = true);
                    try {
                      await ref
                          .read(functionsProvider)
                          .httpsCallable('saveNotificationPreferences')
                          .call(d);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Preferences saved.')),
                        );
                      }
                    } catch (e) {
                      if (mounted) setState(() => error = '$e');
                    } finally {
                      if (mounted) setState(() => saving = false);
                    }
                  },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class BroadcastScreen extends ConsumerStatefulWidget {
  const BroadcastScreen({super.key});
  @override
  ConsumerState<BroadcastScreen> createState() => _BroadcastState();
}

class _BroadcastState extends ConsumerState<BroadcastScreen> {
  final text = TextEditingController(), route = TextEditingController();
  String scope = 'branch';
  String? error;
  bool busy = false;
  String? command;
  @override
  void dispose() {
    text.dispose();
    route.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(deliveryLogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Broadcast & delivery')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          log.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('$e'),
            data: (rows) {
              num sum(String k) =>
                  rows.fold<num>(0, (n, r) => n + (r[k] as num? ?? 0));
              return Text(
                'Last 24 h: ${sum('deliveredCount')} FCM accepted · ${sum('failedCount')} failed · ${sum('tokensPruned')} tokens pruned\nAcceptance does not confirm device display.',
              );
            },
          ),
          DropdownButton<String>(
            value: scope,
            items: const [
              DropdownMenuItem(value: 'route', child: Text('Route')),
              DropdownMenuItem(value: 'branch', child: Text('My branch')),
              DropdownMenuItem(
                value: 'all',
                child: Text('All branches (tenant admin)'),
              ),
            ],
            onChanged: (v) => setState(() {
              scope = v!;
              command = null;
            }),
          ),
          if (scope == 'route')
            TextField(
              controller: route,
              decoration: const InputDecoration(labelText: 'Route ID'),
              onChanged: (_) => command = null,
            ),
          TextField(
            controller: text,
            maxLength: 500,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Message'),
            onChanged: (_) => command = null,
          ),
          if (error != null) Text(error!),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(
                          'Send to $scope${scope == 'route' ? ' ${route.text}' : ''}?',
                        ),
                        content: Text(text.text),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Confirm send'),
                          ),
                        ],
                      ),
                    );
                    if (confirm != true) return;
                    setState(() => busy = true);
                    command ??=
                        'broadcast_${DateTime.now().microsecondsSinceEpoch}';
                    try {
                      await ref
                          .read(functionsProvider)
                          .httpsCallable('sendAdminBroadcast')
                          .call({
                            'commandId': command,
                            'scope': scope,
                            if (scope == 'route') 'routeId': route.text.trim(),
                            'message': text.text.trim(),
                            'confirm': true,
                          });
                      if (mounted) {
                        setState(
                          () => error =
                              'Broadcast queued. Delivery results appear above.',
                        );
                        text.clear();
                        command = null;
                      }
                    } catch (e) {
                      if (mounted) setState(() => error = '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Preview broadcast'),
          ),
        ],
      ),
    );
  }
}

Future<void> showTransportSos(
  BuildContext context,
  WidgetRef ref,
  String tripId,
) async {
  final message = TextEditingController();
  final command = 'sos_${DateTime.now().microsecondsSinceEpoch}';
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Emergency SOS'),
      content: TextField(
        controller: message,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Describe the emergency'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await ref
                  .read(functionsProvider)
                  .httpsCallable('raiseTransportSos')
                  .call({
                    'tripId': tripId,
                    'commandId': command,
                    'message': message.text.trim(),
                  });
              if (c.mounted) {
                Navigator.pop(c);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'SOS queued for administrators. Call emergency services if needed.',
                    ),
                  ),
                );
              }
            } catch (e) {
              if (c.mounted) {
                ScaffoldMessenger.of(
                  c,
                ).showSnackBar(SnackBar(content: Text('$e')));
              }
            }
          },
          child: const Text('Send SOS'),
        ),
      ],
    ),
  );
  message.dispose();
}
