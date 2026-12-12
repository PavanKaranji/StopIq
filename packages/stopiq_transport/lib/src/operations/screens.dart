import '../integration/erp_login_screen.dart';
import 'package:go_router/go_router.dart';
import '../core/widgets/notification_bell.dart';
import '../features/auth/presentation/auth_providers.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../core/firebase/firebase_providers.dart';
import '../core/theme/theme_providers.dart';
import '../maps/transport_map.dart';
import '../features/admin/domain/route_model.dart';
import 'strings.dart';
import '../features/admin/presentation/screens/route_review_screen.dart';
import '../features/driver/domain/route_submission_model.dart';

typedef OperationsCall =
    Future<Map<String, dynamic>> Function(
      String name,
      Map<String, dynamic> data,
    );
final operationsApiProvider = Provider<OperationsCall>(
  (ref) =>
      (name, data) async => Map<String, dynamic>.from(
        (await ref.read(functionsProvider).httpsCallable(name).call(data)).data
            as Map,
      ),
);
Future<Map<String, dynamic>> operation(
  WidgetRef ref,
  String name, [
  Map<String, dynamic> data = const {},
]) => ref.read(operationsApiProvider)(name, data);
Uri downloadUri(String url) {
  final uri = Uri.parse(url);
  return useEmulators && uri.host == '127.0.0.1'
      ? uri.replace(host: emulatorHost)
      : uri;
}

Future<bool> confirmOperation(
  BuildContext context,
  String title,
  String detail,
  String language,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('cancel', language)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('confirm', language)),
          ),
        ],
      ),
    ) ??
    false;

class OperationsHome extends ConsumerWidget {
  const OperationsHome({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(operationsLanguageProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('operations', lang)),
        actions: [
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.person_outline),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => const SafeArea(child: TransportProfileCard()),
            ),
          ),
          const NotificationBell(),
          IconButton(
            tooltip: tr("notifications", lang),
            onPressed: () => context.push("/admin/broadcast"),
            icon: const Icon(Icons.campaign),
          ),
          IconButton(
            tooltip: tr("signOut", lang),
            onPressed: () => signOutTransport(context, ref),
            icon: const Icon(Icons.logout),
          ),
          PopupMenuButton<String>(
            tooltip: tr('language', lang),
            icon: const Icon(Icons.language),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'en', child: Text('English')),
              PopupMenuItem(value: 'kn', child: Text('ಕನ್ನಡ')),
            ],
            onSelected: (v) {
              ref.read(operationsLanguageProvider.notifier).state = v;
              ref
                  .read(sharedPreferencesProvider)
                  .setString('transportLanguage', v);
            },
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, size) => GridView.count(
          crossAxisCount: size.maxWidth > 900
              ? 4
              : size.maxWidth > 600
              ? 3
              : 2,
          childAspectRatio: 1.6 / MediaQuery.textScalerOf(context).scale(1),
          padding: const EdgeInsets.all(16),
          children:
              [
                    'systemHealth',
                    'buses',
                    'drivers',
                    'routes',
                    'students',
                    'fleet',
                    'trips',
                    'notificationEvents',
                    'reports',
                    'settings',
                    'privacy',
                    'routeSubmissions',
                    'overrides',
                  ]
                  .map(
                    (kind) => Card(
                      child: InkWell(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => kind == 'systemHealth'
                                ? const SystemHealthScreen()
                                : OperationsScreen(kind: kind),
                          ),
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              tr(kind, lang),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
        ),
      ),
    );
  }
}

class OperationsScreen extends ConsumerStatefulWidget {
  const OperationsScreen({super.key, required this.kind});
  final String kind;
  @override
  ConsumerState<OperationsScreen> createState() => _OperationsState();
}

class _OperationsState extends ConsumerState<OperationsScreen> {
  List<Map<String, dynamic>> rows = [];
  String? cursor, next, error;
  final previous = <String?>[];
  final search = TextEditingController(),
      from = TextEditingController(),
      to = TextEditingController(),
      routeFilter = TextEditingController(),
      driverFilter = TextEditingController();
  bool loading = true, unassigned = false;
  String? classId;
  List<Map<String, dynamic>> classes = [];
  final selected = <String>{};
  Timer? timer;
  String get lang => ref.read(operationsLanguageProvider);
  String t(String key) => tr(key, lang);
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
    if (widget.kind == 'fleet') {
      timer = Timer.periodic(const Duration(seconds: 10), (_) => load());
    }
    if (widget.kind == 'students') {
      Future.microtask(() async {
        try {
          final data = await operation(ref, 'listTransportErp', {
            'kind': 'classes',
          });
          if (mounted) {
            setState(
              () => classes = (data['items'] as List)
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(),
            );
          }
        } catch (e) {
          if (mounted) setState(() => error = '$e');
        }
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [search, from, to, routeFilter, driverFilter]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    if (['reports', 'settings', 'privacy'].contains(widget.kind)) {
      if (mounted) setState(() => loading = false);
      return;
    }
    if (mounted) setState(() => loading = true);
    try {
      final result = await operation(ref, 'listTransportOperations', {
        'collection': widget.kind == 'fleet' ? 'trips' : widget.kind,
        if (widget.kind == 'fleet') 'active': true,
        if (cursor != null) 'cursor': cursor,
        if (search.text.isNotEmpty) 'search': search.text,
        if (unassigned) 'unassigned': true,
        if (classId != null) 'classId': classId,
        if (routeFilter.text.isNotEmpty) 'routeId': routeFilter.text,
        if (driverFilter.text.isNotEmpty) 'driverId': driverFilter.text,
        if (from.text.isNotEmpty) 'from': from.text,
        if (to.text.isNotEmpty) 'to': to.text,
      });
      if (mounted) {
        setState(() {
          rows = (result['items'] as List)
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          next = result['nextCursor'] as String?;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([Map<String, dynamic>? row, bool clone = false]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            OperationsEditor(kind: widget.kind, record: row, clone: clone),
      ),
    );
    await load();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(operationsLanguageProvider);
    final special = ['reports', 'settings', 'privacy'].contains(widget.kind);
    return Scaffold(
      appBar: AppBar(
        title: Text(t(widget.kind)),
        actions: [
          if (!special)
            IconButton(
              tooltip: t('refresh'),
              onPressed: load,
              icon: const Icon(Icons.refresh),
            ),
          if (['buses', 'drivers', 'routes'].contains(widget.kind))
            IconButton(
              tooltip: t('add'),
              onPressed: () => edit(),
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: special
          ? OperationsEditor(kind: widget.kind, embedded: true)
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (![
                        'fleet',
                        'trips',
                        'notificationEvents',
                      ].contains(widget.kind))
                        SizedBox(
                          width: 230,
                          child: TextField(
                            controller: search,
                            decoration: InputDecoration(labelText: t('search')),
                            onSubmitted: (_) {
                              cursor = null;
                              previous.clear();
                              load();
                            },
                          ),
                        ),
                      if (widget.kind == 'students') ...[
                        DropdownButton<String>(
                          hint: Text(t('classId')),
                          value: classId,
                          items: classes
                              .map(
                                (c) => DropdownMenuItem<String>(
                                  value: c['classId'],
                                  child: Text(c['name']),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            setState(() => classId = v);
                            cursor = null;
                            previous.clear();
                            load();
                          },
                        ),
                        FilterChip(
                          label: Text(t('unassigned')),
                          selected: unassigned,
                          onSelected: (v) {
                            setState(() => unassigned = v);
                            cursor = null;
                            previous.clear();
                            load();
                          },
                        ),
                        FilledButton(
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AssignmentScreen(
                                      studentIds: selected.toList(),
                                    ),
                                  ),
                                ).then((_) => load()),
                          child: Text('${t('assign')} (${selected.length})'),
                        ),
                      ],
                      if (widget.kind == 'trips') ...[
                        for (final field in [
                          ('from', from),
                          ('to', to),
                          ('routeId', routeFilter),
                          ('driverId', driverFilter),
                        ])
                          SizedBox(
                            width: 180,
                            child: TextField(
                              controller: field.$2,
                              decoration: InputDecoration(
                                labelText: t(field.$1),
                              ),
                            ),
                          ),
                        FilledButton(
                          onPressed: () {
                            cursor = null;
                            previous.clear();
                            load();
                          },
                          child: Text(t('refresh')),
                        ),
                      ],
                    ],
                  ),
                ),
                if (loading) const LinearProgressIndicator(),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText('${t('error')}\n$error'),
                  ),
                if (widget.kind == 'fleet')
                  SizedBox(
                    height: 300,
                    child: TransportMap(
                      extraMarkers: rows
                          .where((r) => r['position'] != null)
                          .map((r) {
                            final p = r['position'] as Map;
                            final stale =
                                DateTime.now().millisecondsSinceEpoch -
                                    ((p['capturedAt'] ?? p['ts'] ?? 0) as num) >
                                60000;
                            final hue = r['hasSos'] == true
                                ? BitmapDescriptor.hueRed
                                : stale || r['late'] == true
                                ? BitmapDescriptor.hueOrange
                                : BitmapDescriptor.hueGreen;
                            return Marker(
                              markerId: MarkerId(r['id']),
                              position: LatLng(
                                (p['lat'] as num).toDouble(),
                                (p['lng'] as num).toDouble(),
                              ),
                              icon: BitmapDescriptor.defaultMarkerWithHue(hue),
                              infoWindow: InfoWindow(
                                title: r['busId'],
                                snippet: t(
                                  r['hasSos'] == true
                                      ? 'sos'
                                      : stale
                                      ? 'stale'
                                      : r['late'] == true
                                      ? 'late'
                                      : 'onTime',
                                ),
                              ),
                              onTap: () => detail(r),
                            );
                          })
                          .toSet(),
                    ),
                  ),
                Expanded(
                  child: rows.isEmpty && !loading
                      ? Center(child: Text(t('empty')))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, i) {
                            final r = rows[i],
                                title =
                                    r['plateNumber'] ??
                                    r['firstName'] ??
                                    r['displayName'] ??
                                    r['name'] ??
                                    r['busId'] ??
                                    r['id'];
                            return ListTile(
                              minVerticalPadding: 12,
                              leading: widget.kind == 'students'
                                  ? Checkbox(
                                      value: selected.contains(r['id']),
                                      onChanged: (v) => setState(() {
                                        v == true
                                            ? selected.add(r['id'])
                                            : selected.remove(r['id']);
                                      }),
                                    )
                                  : null,
                              title: Text('$title'),
                              subtitle: Text(
                                '${r['routeId'] ?? ''}  ${widget.kind == 'fleet' ? t(r['hasSos'] == true
                                          ? 'sos'
                                          : r['stale'] == true
                                          ? 'stale'
                                          : r['late'] == true
                                          ? 'late'
                                          : 'onTime') : ''} ${t('${r['status'] ?? r['active'] ?? r['incident']?['status'] ?? ''}')}',
                              ),
                              onTap: () =>
                                  [
                                    'trips',
                                    'fleet',
                                    'notificationEvents',
                                    'routeSubmissions',
                                    'overrides',
                                  ].contains(widget.kind)
                                  ? detail(r)
                                  : widget.kind == 'students'
                                  ? Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => AssignmentScreen(
                                          studentIds: [r['id']],
                                        ),
                                      ),
                                    ).then((_) => load())
                                  : edit(r),
                              trailing: widget.kind == 'routes'
                                  ? IconButton(
                                      tooltip: t('clone'),
                                      onPressed: () => edit(r, true),
                                      icon: const Icon(Icons.copy),
                                    )
                                  : null,
                            );
                          },
                        ),
                ),
                SafeArea(
                  top: false,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: previous.isEmpty
                            ? null
                            : () {
                                cursor = previous.removeLast();
                                load();
                              },
                        child: Text(t('previous')),
                      ),
                      TextButton(
                        onPressed: next == null
                            ? null
                            : () {
                                previous.add(cursor);
                                cursor = next;
                                load();
                              },
                        child: Text(t('next')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> detail(Map<String, dynamic> r) async {
    if (widget.kind == 'overrides') {
      final status = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('overrides')),
          content: Text(
            '${r['studentName']} · ${r['date']}\n${r['overrideStopId']} · ${r['reason']}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, 'rejected'),
              child: Text(t('rejected')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'approved'),
              child: Text(t('approved')),
            ),
          ],
        ),
      );
      if (status != null) {
        try {
          await operation(ref, 'resolveStopOverride', {
            'overrideId': r['id'],
            'status': status,
          });
          await load();
        } catch (e) {
          if (mounted) setState(() => error = '$e');
        }
      }
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => widget.kind == 'routeSubmissions'
            ? RouteReviewScreen(submission: RouteSubmission.fromJson(r))
            : widget.kind == 'notificationEvents'
            ? IncidentScreen(event: r)
            : TripOperationsDetail(tripId: r['id']),
      ),
    );
    await load();
  }
}

class OperationsEditor extends ConsumerStatefulWidget {
  const OperationsEditor({
    super.key,
    required this.kind,
    this.record,
    this.clone = false,
    this.embedded = false,
  });
  final String kind;
  final Map<String, dynamic>? record;
  final bool clone, embedded;
  @override
  ConsumerState<OperationsEditor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<OperationsEditor> {
  final fields = <String, TextEditingController>{};
  Map<String, dynamic> docs = {};
  List<Map<String, dynamic>> stops = [], pmStops = [], polyline = [];
  bool active = true, dry = true, busy = false;
  String mode = 'masked', reportKind = 'attendance', format = 'csv';
  String? error, url, command;
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  List<String> get keys => switch (widget.kind) {
    'buses' => [
      'busId',
      'plateNumber',
      'capacity',
      'make',
      'model',
      'insuranceExpiry',
      'fitnessExpiry',
      'permitExpiry',
    ],
    'drivers' => [
      'uid',
      'staffId',
      'phone',
      'firstName',
      'licenceNumber',
      'licenceExpiry',
    ],
    'routes' => [
      'routeId',
      'name',
      'busId',
      'driverId',
      'amDeparture',
      'pmDeparture',
    ],
    'reports' => ['from', 'to', 'routeId', 'driverId', 'studentId'],
    'privacy' => ['studentId', 'guardianUid'],
    _ => ['officePhone', 'callThroughPhone', 'gpsRetentionDays', 'timeZone'],
  };
  @override
  void initState() {
    super.initState();
    final r = widget.record ?? {};
    for (final key in keys) {
      fields[key] = TextEditingController(
        text:
            '${r[key] ?? (key == 'gpsRetentionDays'
                    ? 90
                    : key == 'timeZone'
                    ? 'Asia/Kolkata'
                    : '')}',
      );
    }
    docs = Map<String, dynamic>.from(r['documents'] ?? {});
    active = r['active'] != false;
    stops = (r['stops'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    pmStops = (r['pmStops'] as List? ?? r['stops'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    polyline = (r['polyline'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    if (widget.clone) {
      fields['routeId']!.clear();
      fields['busId']!.clear();
      fields['driverId']!.clear();
    }
    if (widget.kind == 'settings') {
      Future.microtask(() async {
        final p = ref.read(userProfileProvider).valueOrNull;
        if (p == null) return;
        final d =
            (await ref
                    .read(firestoreProvider)
                    .doc('${p.scopePath}/config/operations')
                    .get())
                .data() ??
            {};
        if (mounted) {
          setState(() {
            for (final key in keys) {
              if (d[key] != null) fields[key]!.text = '${d[key]}';
            }
            dry = d['retentionDryRun'] != false;
            mode = d['driverContactMode'] ?? 'masked';
          });
        }
      });
    }
  }

  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() fn) async {
    setState(() => busy = true);
    try {
      await fn();
      if (mounted) setState(() => error = t('saved'));
    } catch (e) {
      if (mounted) setState(() => error = '${t('error')}\n$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> upload(String kind) async {
    final selection = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (selection == null) return;
    final f = selection.files.single;
    if (f.bytes == null || f.size > 10 * 1024 * 1024) {
      throw StateError(t('documents'));
    }
    final p = ref.read(userProfileProvider).value!;
    final path =
        '${p.scopePath}/vehicleDocuments/${fields['busId']!.text.trim()}/${DateTime.now().microsecondsSinceEpoch}.${f.extension}';
    final storage = FirebaseStorage.instanceFor(
      app: ref.read(firebaseAuthProvider).app,
      bucket: useEmulators ? 'gs://demo-stopiq.appspot.com' : null,
    );
    if (useEmulators) await storage.useStorageEmulator(emulatorHost, 9199);
    await storage
        .ref(path)
        .putData(
          f.bytes!,
          SettableMetadata(
            contentType: f.extension == 'pdf'
                ? 'application/pdf'
                : f.extension == 'png'
                ? 'image/png'
                : 'image/jpeg',
          ),
        );
    if (mounted) setState(() => docs[kind] = path);
  }

  Future<void> staff() async {
    String? cursor;
    final items = <Map<String, dynamic>>[];
    do {
      final result = await operation(ref, 'listTransportErp', {
        'kind': 'staff',
        'cursor': ?cursor,
      });
      items.addAll(
        (result['items'] as List).map((e) => Map<String, dynamic>.from(e)),
      );
      cursor = result['nextCursor'];
      if (!mounted) return;
      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text(t('staff')),
          children: [
            ...items.map(
              (r) => SimpleDialogOption(
                onPressed: () => Navigator.pop(c, r),
                child: Text(r['displayName']),
              ),
            ),
            if (cursor != null)
              TextButton(
                onPressed: () => Navigator.pop(c, {'more': true}),
                child: Text(t('next')),
              ),
          ],
        ),
      );
      if (selected == null) return;
      if (selected['more'] != true) {
        setState(() {
          fields['staffId']!.text = selected['staffId'];
          fields['uid']!.text = selected['uid'];
          fields['firstName']!.text = selected['displayName'];
          fields['phone']!.text = selected['phone'];
        });
        return;
      }
    } while (cursor != null);
  }

  Future<void> mapEdit(bool pm) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StopMapEditor(
          stops: pm ? pmStops : stops,
          path: polyline,
          onSave: (value, path) {
            setState(() {
              if (pm) {
                pmStops = value;
              } else {
                stops = value;
                polyline = path;
                final ids = value.map((e) => e['stopId']).toSet();
                pmStops = pmStops
                    .where((e) => ids.contains(e['stopId']))
                    .toList();
                for (final stop in value) {
                  if (!pmStops.any((e) => e['stopId'] == stop['stopId'])) {
                    pmStops.add({
                      ...stop,
                      'scheduledTime': fields['pmDeparture']!.text.isEmpty
                          ? '16:00'
                          : fields['pmDeparture']!.text,
                    });
                  }
                }
              }
            });
          },
        ),
      ),
    );
  }

  Future<void> save() async {
    final data = {for (final e in fields.entries) e.key: e.value.text.trim()};
    switch (widget.kind) {
      case 'buses':
        await operation(ref, 'saveTransportVehicle', {
          ...data,
          'capacity': int.parse(data['capacity']!),
          'documents': docs,
          for (final k in ['insuranceExpiry', 'fitnessExpiry', 'permitExpiry'])
            k: data[k]!.isEmpty ? null : data[k],
        });
        break;
      case 'drivers':
        await operation(ref, 'saveTransportDriver', {
          for (final e in data.entries)
            if (e.value.isNotEmpty) e.key: e.value,
          'active': active,
        });
        break;
      case 'routes':
        await operation(ref, 'saveTransportRoute', {
          ...data,
          'stops': stops,
          'pmStops': pmStops,
          'polyline': polyline,
          if (widget.clone) 'cloneFrom': widget.record!['routeId'],
        });
        break;
      case 'settings':
        await operation(ref, 'saveTransportOperationsConfig', {
          ...data,
          'gpsRetentionDays': int.parse(data['gpsRetentionDays']!),
          'driverContactMode': mode,
          'retentionDryRun': dry,
        });
        break;
      case 'reports':
        final p = ref.read(userProfileProvider).value!;
        final r = await operation(ref, 'generateTransportReport', {
          for (final e in data.entries)
            if (e.value.isNotEmpty) e.key: e.value,
          'branchId': p.branchId,
          'kind': reportKind,
          'format': format,
          'language': ref.read(operationsLanguageProvider),
        });
        setState(() => url = r['downloadUrl']);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(operationsLanguageProvider);
    final body = ListView(
      padding: const EdgeInsets.all(20),
      children: [
        for (final key in keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextField(
              controller: fields[key],
              decoration: InputDecoration(
                labelText: t(key),
                border: const OutlineInputBorder(),
              ),
              keyboardType: ['capacity', 'gpsRetentionDays'].contains(key)
                  ? TextInputType.number
                  : TextInputType.text,
            ),
          ),
        if (widget.kind == 'buses')
          ...['insurance', 'fitness', 'permit'].map(
            (k) => Row(
              children: [
                Expanded(child: Text(t(k))),
                TextButton(
                  onPressed: busy ? null : () => run(() => upload(k)),
                  child: Text(t('documents')),
                ),
                if (docs[k] != null)
                  IconButton(
                    tooltip: t('openDocument'),
                    icon: const Icon(Icons.open_in_new),
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            final r = await operation(
                              ref,
                              'transportVehicleDocument',
                              {'busId': fields['busId']!.text, 'kind': k},
                            );
                            await launchUrl(
                              downloadUri(r['downloadUrl']),
                              mode: LaunchMode.externalApplication,
                            );
                          }),
                  ),
              ],
            ),
          ),
        if (widget.kind == 'drivers') ...[
          FilledButton(
            onPressed: busy ? null : () => run(staff),
            child: Text(t('staff')),
          ),
          SwitchListTile(
            title: Text(t('active')),
            value: active,
            onChanged: (v) => setState(() => active = v),
          ),
          Text(t('inviteNote')),
          if (widget.record != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (await confirmOperation(
                        context,
                        t('deactivate'),
                        t('revokeConfirm'),
                        ref.read(operationsLanguageProvider),
                      )) {
                        await run(() async {
                          await operation(ref, 'deactivateTransportDriver', {
                            'uid': widget.record!['uid'],
                          });
                          setState(() => active = false);
                        });
                      }
                    },
              child: Text(t('deactivate')),
            ),
        ],
        if (widget.kind == 'routes') ...[
          for (final pm in [false, true])
            Column(
              children: [
                Text(t(pm ? 'pm' : 'am')),
                for (final stop in pm ? pmStops : stops)
                  ListTile(
                    title: Text('${stop['sequence']}. ${stop['name']}'),
                    subtitle: Text(stop['scheduledTime'] ?? ''),
                  ),
                FilledButton(
                  onPressed: () => mapEdit(pm),
                  child: Text(t('mapEdit')),
                ),
              ],
            ),
        ],
        if (widget.kind == 'reports') ...[
          DropdownButton<String>(
            value: reportKind,
            isExpanded: true,
            items:
                [
                      'attendance',
                      'student_history',
                      'punctuality',
                      'distance_duration',
                      'utilisation',
                      'late_departure',
                      'notifications',
                    ]
                    .map((k) => DropdownMenuItem(value: k, child: Text(t(k))))
                    .toList(),
            onChanged: (v) => setState(() => reportKind = v!),
          ),
          DropdownButton<String>(
            value: format,
            items: ['csv', 'pdf']
                .map(
                  (k) =>
                      DropdownMenuItem(value: k, child: Text(k.toUpperCase())),
                )
                .toList(),
            onChanged: (v) => setState(() => format = v!),
          ),
        ],
        if (widget.kind == 'settings') ...[
          DropdownButton<String>(
            value: mode,
            isExpanded: true,
            items: ['masked', 'direct', 'call_through']
                .map((k) => DropdownMenuItem(value: k, child: Text(t(k))))
                .toList(),
            onChanged: (v) => setState(() => mode = v!),
          ),
          SwitchListTile(
            title: Text(t('retentionDryRun')),
            value: dry,
            onChanged: (v) => setState(() => dry = v),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => run(() async {
                    final result = await operation(
                      ref,
                      'runTransportRetention',
                      {'dryRun': true},
                    );
                    if (context.mounted) {
                      await showDialog(
                        context: context,
                        builder: (c) => AlertDialog(
                          content: Text(
                            '${t('eligible')}: ${result['eligible']}\n${t('gpsRetentionDays')}: ${result['retentionDays']}',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c),
                              child: Text(t('close')),
                            ),
                          ],
                        ),
                      );
                    }
                  }),
            child: Text(t('cleanup')),
          ),
        ],
        if (widget.kind == 'privacy')
          ...['export', 'anonymise'].map(
            (action) => FilledButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      command ??=
                          'privacy_${DateTime.now().microsecondsSinceEpoch}';
                      if (action == 'anonymise' &&
                          !await confirmOperation(
                            context,
                            t(action),
                            t('privacyConfirm'),
                            ref.read(operationsLanguageProvider),
                          )) {
                        return;
                      }
                      final result =
                          await operation(ref, 'transportPrivacyRequest', {
                            'studentId': fields['studentId']!.text,
                            'requestId': command,
                            'action': action,
                            'confirm': action == 'anonymise',
                            if (fields['guardianUid']!.text.isNotEmpty)
                              'guardianUid': fields['guardianUid']!.text,
                          });
                      if (result['downloadUrl'] != null) {
                        setState(() => url = result['downloadUrl']);
                      }
                    }),
              child: Text(t(action)),
            ),
          ),
        if (error != null) SelectableText(error!),
        if (busy) const LinearProgressIndicator(),
        if (widget.kind != 'privacy')
          FilledButton(
            onPressed: busy ? null : () => run(save),
            child: Text(t(widget.kind == 'reports' ? 'generate' : 'save')),
          ),
        if (url != null)
          TextButton(
            onPressed: () => launchUrl(
              downloadUri(url!),
              mode: LaunchMode.externalApplication,
            ),
            child: Text(t('download')),
          ),
      ],
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: Text(t(widget.kind))),
            body: body,
          );
  }
}

class StopMapEditor extends ConsumerStatefulWidget {
  const StopMapEditor({
    super.key,
    required this.stops,
    required this.path,
    required this.onSave,
  });
  final List<Map<String, dynamic>> stops, path;
  final void Function(List<Map<String, dynamic>>, List<Map<String, dynamic>>)
  onSave;
  @override
  ConsumerState<StopMapEditor> createState() => _StopEditorState();
}

class _StopEditorState extends ConsumerState<StopMapEditor> {
  late final stops = widget.stops
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  late final path = widget.path
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  Future<void> add(LatLng point, [int? index]) async {
    final id = TextEditingController(
          text: index == null
              ? 'stop_${DateTime.now().microsecondsSinceEpoch}'
              : stops[index]['stopId'],
        ),
        name = TextEditingController(
          text: index == null ? '' : stops[index]['name'],
        ),
        time = TextEditingController(
          text: index == null ? '08:00' : stops[index]['scheduledTime'],
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('edit')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in [
                ('stopId', id),
                ('name', name),
                ('scheduledTime', time),
              ])
                TextField(
                  controller: e.$2,
                  decoration: InputDecoration(labelText: t(e.$1)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        final value = {
          'stopId': id.text,
          'name': name.text,
          'scheduledTime': time.text,
          'lat': point.latitude,
          'lng': point.longitude,
          'sequence': index == null ? stops.length + 1 : index + 1,
        };
        if (index == null) {
          stops.add(value);
          path.add({'lat': point.latitude, 'lng': point.longitude});
        } else {
          stops[index] = value;
        }
      });
    }
    id.dispose();
    name.dispose();
    time.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(t('mapEdit')),
      actions: [
        TextButton(
          onPressed: () {
            widget.onSave(stops, path);
            Navigator.pop(context);
          },
          child: Text(t('save')),
        ),
      ],
    ),
    body: Column(
      children: [
        Expanded(
          child: TransportMap(
            path: path
                .map(
                  (p) => LatLng(
                    (p['lat'] as num).toDouble(),
                    (p['lng'] as num).toDouble(),
                  ),
                )
                .toList(),
            stops: stops.map(RouteStop.fromJson).toList(),
            onLongPress: add,
            onStopDrag: (id, p) => setState(() {
              final i = stops.indexWhere((s) => s['stopId'] == id);
              stops[i] = {...stops[i], 'lat': p.latitude, 'lng': p.longitude};
            }),
          ),
        ),
        Expanded(
          child: ReorderableListView(
            onReorder: (a, b) => setState(() {
              if (b > a) b--;
              stops.insert(b, stops.removeAt(a));
              for (var i = 0; i < stops.length; i++) {
                stops[i]['sequence'] = i + 1;
              }
            }),
            children: [
              for (var i = 0; i < stops.length; i++)
                ListTile(
                  key: ValueKey(stops[i]['stopId']),
                  title: Text('${i + 1}. ${stops[i]['name']}'),
                  subtitle: Text(stops[i]['scheduledTime']),
                  onTap: () => add(
                    LatLng(
                      (stops[i]['lat'] as num).toDouble(),
                      (stops[i]['lng'] as num).toDouble(),
                    ),
                    i,
                  ),
                  trailing: IconButton(
                    tooltip: t('cancel'),
                    onPressed: () => setState(() => stops.removeAt(i)),
                    icon: const Icon(Icons.delete),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class AssignmentScreen extends ConsumerStatefulWidget {
  const AssignmentScreen({super.key, required this.studentIds});
  final List<String> studentIds;
  @override
  ConsumerState<AssignmentScreen> createState() => _AssignmentState();
}

class _AssignmentState extends ConsumerState<AssignmentScreen> {
  List<Map<String, dynamic>> routes = [];
  String? routeId, pickup, drop, error, cursor;
  bool move = false, busy = false;
  String? command;
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load() async {
    try {
      final r = await operation(ref, 'listTransportOperations', {
        'collection': 'routes',
        if (cursor != null) 'cursor': cursor,
      });
      if (mounted) {
        setState(() {
          routes.addAll(
            (r['items'] as List).map((e) => Map<String, dynamic>.from(e)),
          );
          cursor = r['nextCursor'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final stops =
        routes.where((r) => r['routeId'] == routeId).firstOrNull?['stops']
            as List? ??
        [];
    return Scaffold(
      appBar: AppBar(title: Text(t('students'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('${t('selected')}: ${widget.studentIds.length}'),
          DropdownButton<String>(
            isExpanded: true,
            hint: Text(t('routeId')),
            value: routeId,
            items: routes
                .map(
                  (r) => DropdownMenuItem<String>(
                    value: r['routeId'],
                    child: Text(r['name']),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() {
              routeId = v;
              pickup = null;
              drop = null;
              command = null;
            }),
          ),
          if (cursor != null)
            TextButton(onPressed: load, child: Text(t('next'))),
          for (final isDrop in [false, true])
            DropdownButton<String>(
              isExpanded: true,
              hint: Text(t(isDrop ? 'dropStopId' : 'pickupStopId')),
              value: isDrop ? drop : pickup,
              items: stops
                  .map(
                    (s) => DropdownMenuItem<String>(
                      value: s['stopId'],
                      child: Text(s['name']),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() {
                if (isDrop) {
                  drop = v;
                } else {
                  pickup = v;
                }
                command = null;
              }),
            ),
          SwitchListTile(
            title: Text(t('move')),
            value: move,
            onChanged: (v) => setState(() {
              move = v;
              command = null;
            }),
          ),
          if (error != null) Text(error!),
          FilledButton(
            onPressed: busy || routeId == null || pickup == null || drop == null
                ? null
                : () async {
                    setState(() => busy = true);
                    command ??=
                        'assign_${DateTime.now().microsecondsSinceEpoch}';
                    final data = {
                      'commandId': command,
                      'studentIds': widget.studentIds,
                      'routeId': routeId,
                      'pickupStopId': pickup,
                      'dropStopId': drop,
                      'move': move,
                    };
                    try {
                      final result = await operation(
                        ref,
                        'assignTransportStudents',
                        {...data, 'preview': true},
                      );
                      final conflicts = (result['conflicts'] as List)
                          .map((c) => t('$c'))
                          .join('\n');
                      if (!context.mounted) return;
                      if (conflicts.isNotEmpty) {
                        setState(() => error = '${t('conflicts')}\n$conflicts');
                      } else if (await confirmOperation(
                        context,
                        t('assign'),
                        '${t('selected')}: ${widget.studentIds.length}',
                        ref.read(operationsLanguageProvider),
                      )) {
                        await operation(ref, 'assignTransportStudents', {
                          ...data,
                          'preview': false,
                        });
                        if (context.mounted) Navigator.pop(context);
                      }
                    } catch (e) {
                      if (mounted) setState(() => error = '${t('error')}\n$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text(t('assign')),
          ),
        ],
      ),
    );
  }
}

class TripOperationsDetail extends ConsumerStatefulWidget {
  const TripOperationsDetail({super.key, required this.tripId, this.studentId});
  final String tripId;
  final String? studentId;
  @override
  ConsumerState<TripOperationsDetail> createState() => _TripDetailState();
}

class _TripDetailState extends ConsumerState<TripOperationsDetail> {
  Map<String, dynamic>? data;
  String? error;
  double step = 0;
  Timer? timer;
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      try {
        final d = await operation(ref, 'transportTripDetail', {
          'tripId': widget.tripId,
          if (widget.studentId != null) 'studentId': widget.studentId,
        });
        if (mounted) setState(() => data = d);
      } catch (e) {
        if (mounted) setState(() => error = '$e');
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final path = (d?['path'] as List? ?? [])
        .map(
          (p) => LatLng(
            (p['lat'] as num).toDouble(),
            (p['lng'] as num).toDouble(),
          ),
        )
        .toList();
    final trip = Map<String, dynamic>.from(d?['trip'] ?? {});
    return Scaffold(
      appBar: AppBar(title: Text(t('details'))),
      body: error != null
          ? Center(child: Text('${t('error')}\n$error'))
          : d == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('${widget.tripId} · ${t(trip['status'] ?? '')}'),
                if (path.isNotEmpty) ...[
                  SizedBox(
                    height: 320,
                    child: TransportMap(
                      path: path,
                      bus: path[step.round().clamp(0, path.length - 1)],
                    ),
                  ),
                  Slider(
                    min: 0,
                    max: (path.length - 1).toDouble(),
                    value: step.clamp(0, (path.length - 1).toDouble()),
                    onChanged: (v) => setState(() => step = v),
                  ),
                  FilledButton(
                    onPressed: () {
                      timer?.cancel();
                      setState(() => step = 0);
                      timer = Timer.periodic(
                        const Duration(milliseconds: 250),
                        (_) {
                          if (step >= path.length - 1) {
                            timer?.cancel();
                          } else if (mounted) {
                            setState(() => step++);
                          }
                        },
                      );
                    },
                    child: Text(t('replay')),
                  ),
                ],
                Text(
                  t('summary'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final entry in Map<String, dynamic>.from(
                  trip['summary'] ?? {},
                ).entries)
                  ListTile(
                    title: Text(t(entry.key)),
                    trailing: Text('${entry.value}'),
                  ),
                Text(
                  t('roster'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                ...(d['roster'] as List).map(
                  (r) => ListTile(
                    minVerticalPadding: 12,
                    leading: r['photoUrl'] == null
                        ? const CircleAvatar(child: Icon(Icons.person))
                        : CircleAvatar(
                            backgroundImage: NetworkImage(r['photoUrl']),
                          ),
                    title: Text(r['studentName'] ?? r['studentId']),
                    subtitle: Text('${r['stopId']} · ${t(r['status'] ?? '')}'),
                  ),
                ),
                Text(
                  t('timeline'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                ...(d['timeline'] as List).map(
                  (e) => ListTile(
                    title: Text('${e['studentId']} · ${t(e['to'] ?? '')}'),
                    subtitle: Text('${e['at']}'),
                  ),
                ),
                if ((d['notifications'] as List).isNotEmpty)
                  Text(
                    t('notifications'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ...(d['notifications'] as List).map(
                  (e) => ListTile(
                    title: Text(t(e['type'])),
                    subtitle: Text(
                      '${t('accepted')}: ${e['deliveredCount']} · ${t('failed')}: ${e['failedCount']}',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class IncidentScreen extends ConsumerStatefulWidget {
  const IncidentScreen({super.key, required this.event});
  final Map<String, dynamic> event;
  @override
  ConsumerState<IncidentScreen> createState() => _IncidentState();
}

class _IncidentState extends ConsumerState<IncidentScreen> {
  final note = TextEditingController();
  bool busy = false;
  String? error;
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(userProfileProvider).value!,
        path = '${p.scopePath}/incidents/${widget.event['id']}';
    return Scaffold(
      appBar: AppBar(title: Text(t('sos'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(widget.event['message'] ?? ''),
          Text('${widget.event['busId']} · ${widget.event['tripId']}'),
          TextField(
            controller: note,
            maxLines: 4,
            maxLength: 1000,
            decoration: InputDecoration(labelText: t('note')),
          ),
          for (final status in ['acknowledged', 'resolved'])
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      try {
                        await operation(ref, 'resolveTransportIncident', {
                          'eventKey': widget.event['id'],
                          'commandId':
                              'note_${DateTime.now().microsecondsSinceEpoch}',
                          'status': status,
                          'note': note.text.trim(),
                        });
                        note.clear();
                      } catch (e) {
                        if (mounted) setState(() => error = '$e');
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
              child: Text(t(status)),
            ),
          if (error != null) Text(error!),
          Text(t('audit')),
          StreamBuilder(
            stream: ref
                .read(firestoreProvider)
                .collection('$path/timeline')
                .orderBy('at', descending: true)
                .limit(100)
                .snapshots()
                .scoped(ref.watch(scopedListenersProvider)),
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text('${snapshot.error}');
              return Column(
                children: (snapshot.data?.docs ?? []).map((doc) {
                  final d = doc.data();
                  return ListTile(
                    title: Text('${t(d['status'])} · ${d['note']}'),
                    subtitle: Text(
                      '${d['actorUid']} · ${DateTime.fromMillisecondsSinceEpoch(d['at'])}',
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class ParentOperationsScreen extends ConsumerStatefulWidget {
  const ParentOperationsScreen({super.key, required this.studentId});
  final String studentId;
  @override
  ConsumerState<ParentOperationsScreen> createState() =>
      _ParentOperationsState();
}

class _ParentOperationsState extends ConsumerState<ParentOperationsScreen> {
  Map<String, dynamic>? contact;
  final history = <Map<String, dynamic>>[];
  String? cursor, error;
  bool more = true, busy = false;
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      try {
        final d = await operation(ref, 'transportContact', {
          'studentId': widget.studentId,
        });
        if (mounted) setState(() => contact = d);
        await load();
      } catch (e) {
        if (mounted) setState(() => error = '$e');
      }
    });
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final d = await operation(ref, 'parentTransportHistory', {
        'studentId': widget.studentId,
        if (cursor != null) 'cursor': cursor,
      });
      if (mounted) {
        setState(() {
          history.addAll(
            (d['items'] as List).map((e) => Map<String, dynamic>.from(e)),
          );
          cursor = d['nextCursor'];
          more = cursor != null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(t('history')),
      actions: [
        TextButton(
          onPressed: () => ref.read(operationsLanguageProvider.notifier).state =
              ref.read(operationsLanguageProvider) == 'en' ? 'kn' : 'en',
          child: Text(
            ref.watch(operationsLanguageProvider) == 'en' ? 'ಕನ್ನಡ' : 'English',
          ),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (contact != null) ...[
          Text('${contact!['vehicleNumber']} · ${contact!['driverFirstName']}'),
          for (final pair in [
            ('officePhone', 'contact'),
            ('driverPhone', 'call'),
          ])
            ListTile(
              minVerticalPadding: 12,
              title: Text(t(pair.$2)),
              subtitle: Text(
                (contact![pair.$1] as String).isEmpty
                    ? t('noContact')
                    : contact![pair.$1],
              ),
              trailing: IconButton(
                tooltip: t('call'),
                onPressed: (contact![pair.$1] as String).isEmpty
                    ? null
                    : () => launchUrl(
                        Uri(scheme: 'tel', path: contact![pair.$1]),
                      ),
                icon: const Icon(Icons.phone),
              ),
            ),
        ],
        if (error != null) Text('${t('error')}\n$error'),
        if (busy) const LinearProgressIndicator(),
        ...history.map(
          (r) => ListTile(
            minVerticalPadding: 12,
            title: Text('${r['startedAt']}'),
            subtitle: Text(
              '${t(r['attendance']['status'] ?? '')}\n${r['attendance']['boardedAt'] ?? ''} · ${r['attendance']['deboardedAt'] ?? ''}',
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TripOperationsDetail(
                  tripId: r['id'],
                  studentId: widget.studentId,
                ),
              ),
            ),
          ),
        ),
        if (more)
          TextButton(onPressed: busy ? null : load, child: Text(t('next'))),
      ],
    ),
  );
}

class DriverOperationsRoster extends ConsumerStatefulWidget {
  const DriverOperationsRoster({super.key});
  @override
  ConsumerState<DriverOperationsRoster> createState() => _DriverRosterState();
}

class _DriverRosterState extends ConsumerState<DriverOperationsRoster> {
  Map<String, dynamic>? data;
  String? error;
  String type = 'pickup';
  String t(String k) => tr(k, ref.read(operationsLanguageProvider));
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load() async {
    try {
      final d = await operation(ref, 'driverTransportRoster', {'type': type});
      if (mounted) setState(() => data = d);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(operationsLanguageProvider);
    final rows = data?['students'] as List? ?? [];
    return Scaffold(
      appBar: AppBar(
        title: Text(t('roster')),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.language),
            tooltip: t('language'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'en', child: Text('English')),
              PopupMenuItem(value: 'kn', child: Text('ಕನ್ನಡ')),
            ],
            onSelected: (v) {
              ref.read(operationsLanguageProvider.notifier).state = v;
              ref
                  .read(sharedPreferencesProvider)
                  .setString('transportLanguage', v);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButton<String>(
            value: type,
            items: ['pickup', 'drop']
                .map(
                  (v) => DropdownMenuItem(
                    value: v,
                    child: Text(t(v == 'pickup' ? 'am' : 'pm')),
                  ),
                )
                .toList(),
            onChanged: (v) {
              setState(() {
                type = v!;
                data = null;
              });
              load();
            },
          ),
          if (error != null) Text('${t('error')}\n$error'),
          if (data == null && error == null) const LinearProgressIndicator(),
          if (data != null) ...[
            Text(data!['date']),
            if (rows.isEmpty) Text(t('empty')),
            for (final stop in rows.map((r) => r['stopId']).toSet()) ...[
              Text(
                '$stop: ${rows.where((r) => r['stopId'] == stop).length} ${t('studentCount')}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final r in rows.where((r) => r['stopId'] == stop))
                ListTile(
                  minVerticalPadding: 12,
                  leading: r['photoUrl'] == null
                      ? const CircleAvatar(child: Icon(Icons.person))
                      : CircleAvatar(
                          backgroundImage: NetworkImage(r['photoUrl']),
                        ),
                  title: Text(r['displayName']),
                  subtitle: Text(r['class'] ?? ''),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class SystemHealthScreen extends ConsumerStatefulWidget {
  const SystemHealthScreen({super.key});
  @override
  ConsumerState<SystemHealthScreen> createState() => _SystemHealthState();
}

class _SystemHealthState extends ConsumerState<SystemHealthScreen> {
  late Future<Map<String, dynamic>> result;
  @override
  void initState() {
    super.initState();
    result = operation(ref, 'transportSystemHealth');
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(operationsLanguageProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('systemHealth', lang)),
        actions: [
          IconButton(
            tooltip: tr('refresh', lang),
            onPressed: () => setState(() {
              result = operation(ref, 'transportSystemHealth');
            }),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: result,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(tr('healthError', lang)));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final key in [
                'lastSyncAt',
                'backlog',
                'oldestBacklogSeconds',
                'failedSends24h',
                'staleTrips',
              ])
                ListTile(
                  title: Text(tr(key, lang)),
                  subtitle: Text(
                    data[key] == null
                        ? tr('notAvailable', lang)
                        : key == 'lastSyncAt'
                        ? DateTime.fromMillisecondsSinceEpoch(
                            (data[key] as num).toInt(),
                          ).toLocal().toString()
                        : '${data[key]}',
                  ),
                ),
              if (data['truncated'] == true) Text(tr('healthTruncated', lang)),
            ],
          );
        },
      ),
    );
  }
}
