import '../../../../core/firebase/firebase_providers.dart';
import '../../../../integration/erp_login_screen.dart';
import '../../../../operations/screens.dart';
import '../../../../operations/strings.dart';
import 'package:go_router/go_router.dart';
import '../../../../notifications/notification_screens.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../../maps/transport_map.dart';
import '../../../../tracking/location_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/widgets/app_button.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/core/widgets/notification_bell.dart';
import 'package:stopiq_transport/src/core/widgets/status_pill.dart';
import 'package:stopiq_transport/src/core/widgets/stop_stepper.dart';
import 'package:stopiq_transport/src/core/theme/theme_providers.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:stopiq_transport/src/features/driver/presentation/driver_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/attendance_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/screens/stop_roster_sheet.dart';
import 'package:stopiq_transport/src/features/driver/presentation/screens/driver_students_screen.dart';
import 'package:stopiq_transport/src/features/auth/presentation/auth_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/screens/route_recording_screen.dart';

/// Interactive Driver home screen.
///
/// Integrates [TripNotifier] to start/end transport trips, simulate route progression,
/// and surface traffic delays.
class DriverHomeScreen extends ConsumerStatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  ConsumerState<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends ConsumerState<DriverHomeScreen> {
  int _currentIndex = 0;

  // Explicit AM/PM commands preserve server lifecycle guards.
  void _showStartTripDialog(TripNotifier tripNotifier) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Start Route Trip'),
          content: const Text('Select the type of trip you are starting:'),
          actions: [
            TextButton(
              onPressed: () => _startTrip(tripNotifier, 'pickup'),
              child: const Text('Pickup (Morning)'),
            ),
            TextButton(
              onPressed: () => _startTrip(tripNotifier, 'drop'),
              child: const Text('Drop (Afternoon)'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _startTrip(TripNotifier notifier, String type) async {
    Navigator.of(context).pop();
    try {
      if (!await requestTripLocation(context)) return;
      await notifier.startTrip(type: type);
      if (!mounted) return;
      ref.read(activeTripIdProvider.notifier).state = ref
          .read(tripNotifierProvider)
          .tripId;
      ref.read(activeTripTypeProvider.notifier).state = type;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start/resume trip: $e')),
        );
      }
    }
  }

  Future<void> _endTrip(TripNotifier notifier) async {
    try {
      final completedId = ref.read(tripNotifierProvider).tripId;
      await notifier.endTrip();
      if (!mounted) return;
      ref.read(activeTripIdProvider.notifier).state = null;
      if (completedId != null) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => TripOperationsDetail(tripId: completedId),
          ),
        );
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Trip completed.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not end trip. Retry: $e')),
        );
      }
    }
  }

  void _openStopRoster(RouteStop stop, String tripId, String tripType) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) =>
          StopRosterSheet(stop: stop, tripId: tripId, tripType: tripType),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Identity can disappear while go_router is replacing this screen on logout
    // or scope change. Do not construct a driver repository without authority.
    if (ref.watch(userProfileProvider).valueOrNull?.role != 'driver') {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final tripState = ref.watch(tripNotifierProvider);
    final tripNotifier = ref.read(tripNotifierProvider.notifier);

    // Sync active trip state
    final activeTripFromDb = ref.watch(activeTripStreamProvider).valueOrNull;
    if (activeTripFromDb != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(activeTripIdProvider) != activeTripFromDb.tripId) {
          ref.read(activeTripIdProvider.notifier).state =
              activeTripFromDb.tripId;
          ref.read(activeTripTypeProvider.notifier).state =
              activeTripFromDb.type;
        }
        tripNotifier.restore(
          activeTripFromDb.tripId,
          activeTripFromDb.type,
          status: activeTripFromDb.status,
        );
      });
    }

    if (activeTripFromDb == null &&
        !tripState.isTripActive &&
        !tripState.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(activeTripIdProvider.notifier).state = null;
      });
    }

    final busAsync = ref.watch(driverAssignedBusProvider);
    final routeAsync = ref.watch(driverRouteProvider);
    final studentsAsync = ref.watch(driverStudentsProvider);

    final bus = busAsync.valueOrNull;
    final route = routeAsync.valueOrNull;
    final students = studentsAsync.valueOrNull ?? [];

    final plateNumber = bus?.plateNumber ?? 'No bus assigned';
    final routeName = route?.name ?? 'No route assigned';
    final stops = route?.stops ?? [];

    // Calculate student counts per stop
    final studentCounts = <String, int>{};
    for (final s in students) {
      studentCounts[s.defaultStopId] =
          (studentCounts[s.defaultStopId] ?? 0) + 1;
    }

    final progress = ref.watch(driverStopProgressProvider).value ?? {};
    final remaining = stops
        .where((s) => !progress.containsKey(s.stopId))
        .toList();
    // Map stops to StopStepperItem
    final stepperItems = stops.map((stop) {
      final assignedCount = studentCounts[stop.stopId] ?? 0;

      StopStatus status = StopStatus.upcoming;
      if (progress.containsKey(stop.stopId)) {
        status = StopStatus.completed;
      } else if (tripState.isTripActive &&
          remaining.isNotEmpty &&
          remaining.first.stopId == stop.stopId) {
        status = StopStatus.current;
      }

      return StopStepperItem(
        time: stop.scheduledTime,
        name: stop.name,
        studentCount: assignedCount,
        status: status,
        sequenceNumber: stop.sequence,
      );
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.menu), onPressed: () {}),
        title: Image.asset(
          Theme.of(context).brightness == Brightness.dark
              ? 'packages/stopiq_transport/assets/images/AppBarImg.png'
              : 'packages/stopiq_transport/assets/images/AppBarLight.png',
          height: 32,
          fit: BoxFit.contain,
        ),
        actions: [
          if (tripState.tripId != null)
            IconButton(
              tooltip: 'Emergency SOS',
              icon: const Icon(Icons.sos),
              onPressed: () =>
                  showTransportSos(context, ref, tripState.tripId!),
            ),
          IconButton(
            tooltip: tr('roster', ref.watch(operationsLanguageProvider)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => tripState.tripId == null
                    ? const DriverOperationsRoster()
                    : TripOperationsDetail(tripId: tripState.tripId!),
              ),
            ),
            icon: const Icon(Icons.people),
          ),
          const NotificationBell(),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: tripState.isTripActive
                ? null
                : () => signOutTransport(context, ref),
          ),
        ],
      ),
      body: Column(
        children: [
          if (busAsync.hasError ||
              routeAsync.hasError ||
              studentsAsync.hasError)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                tr(
                  'transportReadUnavailable',
                  ref.watch(operationsLanguageProvider),
                ),
              ),
            ),
          Expanded(
            child: _buildBody(
              tripState: tripState,
              tripNotifier: tripNotifier,
              plateNumber: plateNumber,
              routeName: routeName,
              stops: stops,
              stepperItems: stepperItems,
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          if (index == 3) {
            context.push('/notifications');
          } else {
            setState(() => _currentIndex = index);
          }
        },
        backgroundColor: AppColors.bgSecondary,
        selectedItemColor: AppColors.emerald,
        unselectedItemColor: AppColors.textDisabled,
        type: BottomNavigationBarType.fixed,
        showSelectedLabels: true,
        showUnselectedLabels: true,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.people), label: 'Students'),
          BottomNavigationBarItem(icon: Icon(Icons.route), label: 'Route'),
          BottomNavigationBarItem(
            icon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }

  Widget _nextStop(List<RouteStop> stops, TripState trip) {
    final progress = ref.watch(driverStopProgressProvider).value ?? {};
    final remaining = stops
        .where((s) => !progress.containsKey(s.stopId))
        .toList();
    if (remaining.isEmpty) {
      return const ListTile(
        title: Text('All stops processed — end trip when safe'),
      );
    }
    final stop = remaining.first;
    Future<void> advance(String status) async {
      try {
        await ref.read(driverRepositoryProvider).command('advanceStop', {
          'tripId': trip.tripId,
          'stopId': stop.stopId,
          'status': status,
        });
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$e')));
        }
      }
    }

    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text('Next: ${stop.sequence}. ${stop.name}'),
            subtitle: Text('Scheduled ${stop.scheduledTime}'),
            onTap: () => _openStopRoster(
              stop,
              trip.tripId!,
              ref.read(activeTripTypeProvider),
            ),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => _openStopRoster(
                  stop,
                  trip.tripId!,
                  ref.read(activeTripTypeProvider),
                ),
                child: const Text('Board / drop students'),
              ),
              TextButton(
                onPressed: () => advance('completed'),
                child: const Text('Stop complete'),
              ),
              TextButton(
                onPressed: () => advance('skipped'),
                child: const Text('Skip stop'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required TripState tripState,
    required TripNotifier tripNotifier,
    required String plateNumber,
    required String routeName,
    required List<RouteStop> stops,
    required List<StopStepperItem> stepperItems,
  }) {
    if (_currentIndex == 1) {
      return const DriverStudentsScreen();
    }

    if (_currentIndex == 4) {
      return _buildProfileSettingsView();
    }

    if (_currentIndex == 2) {
      return _buildRouteConfigTab(routeName);
    }

    if (_currentIndex == 3) {
      return Center(
        child: Text(
          'Feature coming soon',
          style: AppTextStyles.body.copyWith(color: AppColors.textMuted),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 280,
              child: TransportMap(
                heading: tripState.heading,
                path: (ref.watch(driverRouteProvider).value?.polyline ?? [])
                    .map((p) => LatLng(p['lat']!, p['lng']!))
                    .toList(),
                stops: stops,
                bus: tripState.lastWrittenLat == null
                    ? null
                    : LatLng(
                        tripState.lastWrittenLat!,
                        tripState.lastWrittenLng!,
                      ),
              ),
            ),
            if (tripState.isTripActive) _nextStop(stops, tripState),
            // ── Bus Info Card ──────────────────────────────────────────
            AppCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Bus No.', style: AppTextStyles.caption),
                        const SizedBox(height: AppSpacing.s4),
                        Text(plateNumber, style: AppTextStyles.h2),
                        const SizedBox(height: AppSpacing.s8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Text(
                              'School transport',
                              style: AppTextStyles.body.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            StatusPill(
                              label: routeName,
                              color: AppColors.emerald,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s12),
                  Image.asset(
                    'packages/stopiq_transport/assets/images/school_bus.png',
                    width: 64,
                    height: 64,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s16),

            // ── Trip Controller Card ──────────────────────────────────
            AppCard(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Trip Status & Settings',
                    style: AppTextStyles.cardTitle,
                  ),
                  const SizedBox(height: AppSpacing.s12),

                  // Show current status pill
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Operational State', style: AppTextStyles.caption),
                      StatusPill(
                        label: tripState.status
                            .replaceAll('_', ' ')
                            .toUpperCase(),
                        color: _getStatusColor(tripState.status),
                      ),
                    ],
                  ),

                  // Delay indicators if traffic detected
                  if (tripState.estimatedDelayMinutes > 0) ...[
                    const SizedBox(height: AppSpacing.s8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Stationary Delay', style: AppTextStyles.caption),
                        Text(
                          '+${tripState.estimatedDelayMinutes} min',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.critical,
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: AppSpacing.s12),
                  const Divider(),
                  const SizedBox(height: AppSpacing.s12),

                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TrackingGuidanceScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.battery_saver),
                    label: const Text('Location & battery guidance'),
                  ),
                  if (tripState.error != null)
                    Text(
                      tripState.error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  if (tripState.status == 'paused')
                    AppButton(
                      label: 'RESUME TRACKING',
                      onPressed: tripState.busy
                          ? null
                          : () => _showStartTripDialog(tripNotifier),
                    ),
                  // Primary Start/End Button
                  if (tripState.isTripActive)
                    AppButton(
                      label: 'END ACTIVE TRIP',
                      variant: AppButtonVariant.danger,
                      isFullWidth: true,
                      icon: Icons.stop,
                      onPressed: tripState.busy
                          ? null
                          : () => _endTrip(tripNotifier),
                    )
                  else
                    AppButton(
                      label: 'START ROUTE TRIP',
                      variant: AppButtonVariant.primary,
                      isFullWidth: true,
                      icon: Icons.play_arrow,
                      onPressed: tripState.busy
                          ? null
                          : () => _showStartTripDialog(tripNotifier),
                    ),
                ],
              ),
            ),

            // ── Schedule Header ───────────────────────────────────────
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.s24,
                bottom: AppSpacing.s12,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Today\'s Schedule', style: AppTextStyles.cardTitle),
                  const SizedBox(width: AppSpacing.s8),
                  Text('(${stops.length} stops)', style: AppTextStyles.caption),
                ],
              ),
            ),

            // ── Stop Stepper ──────────────────────────────────────────
            if (stops.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'No active route stops loaded.',
                    style: AppTextStyles.caption,
                  ),
                ),
              )
            else
              StopStepper(
                stops: stepperItems,
                onStopTap: (index) {
                  final activeTripId = ref.read(activeTripIdProvider);
                  if (activeTripId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Please start the route trip to mark attendance.',
                        ),
                      ),
                    );
                    return;
                  }
                  final tripType = ref.read(activeTripTypeProvider);
                  _openStopRoster(stops[index], activeTripId, tripType);
                },
              ),

            const SizedBox(height: AppSpacing.s20),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileSettingsView() {
    final currentThemeMode = ref.watch(themeModeProvider);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: [
          Text('Driver Profile & Settings', style: AppTextStyles.h2),
          const TransportProfileCard(),
          const SizedBox(height: AppSpacing.s20),

          // Theme Settings Card
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.palette,
                      color: AppColors.emerald,
                      size: 22,
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    Text('Appearance Theme', style: AppTextStyles.cardTitle),
                  ],
                ),
                const SizedBox(height: AppSpacing.s12),
                Text(
                  'Select how StopIQ displays background and card elements:',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                Row(
                  children: [
                    _themeButton(
                      'System',
                      ThemeMode.system,
                      currentThemeMode == ThemeMode.system,
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    _themeButton(
                      'Light',
                      ThemeMode.light,
                      currentThemeMode == ThemeMode.light,
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    _themeButton(
                      'Dark',
                      ThemeMode.dark,
                      currentThemeMode == ThemeMode.dark,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s16),
        ],
      ),
    );
  }

  Widget _themeButton(String label, ThemeMode mode, bool isActive) {
    return Expanded(
      child: GestureDetector(
        onTap: () => ref.read(themeModeProvider.notifier).setThemeMode(mode),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isActive ? AppColors.emerald : AppColors.bgSecondary,
            borderRadius: BorderRadius.circular(AppRadius.small),
            border: Border.all(
              color: isActive ? AppColors.emerald : AppColors.divider,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: isActive ? Colors.white : AppColors.textPrimary,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'en_route':
        return AppColors.emerald;
      case 'traffic':
        return AppColors.arrivalAlert;
      case 'stopped':
        return AppColors.critical;
      case 'offline':
      default:
        return AppColors.textDisabled;
    }
  }

  Widget _buildRouteConfigTab(String assignedRouteName) {
    final submissionsAsync = ref.watch(driverSubmissionsStreamProvider);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Route Recording Dashboard', style: AppTextStyles.h2),
            const SizedBox(height: AppSpacing.s16),

            AppCard(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Assigned Active Route', style: AppTextStyles.caption),
                    const SizedBox(height: 4),
                    Text(assignedRouteName, style: AppTextStyles.bodyMedium),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'Configure New Route',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const RouteRecordingScreen(),
                          ),
                        );
                      },
                      variant: AppButtonVariant.primary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s24),

            Text('Past Route Submissions', style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.s8),

            submissionsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, st) =>
                  Text('Error: $err', style: AppTextStyles.body),
              data: (list) {
                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32.0),
                      child: Text(
                        'No config route submissions recorded yet.',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textDisabled,
                        ),
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: list.length,
                  itemBuilder: (context, index) {
                    final sub = list[index];
                    Color pillColor = AppColors.textDisabled;
                    if (sub.status == 'approved') {
                      pillColor = AppColors.emerald;
                    } else if (sub.status == 'rejected') {
                      pillColor = AppColors.critical;
                    } else if (sub.status == 'needs_changes') {
                      pillColor = AppColors.arrivalAlert;
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12.0),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ListTile(
                              title: Text(
                                sub.routeName,
                                style: AppTextStyles.bodyMedium,
                              ),
                              subtitle: Text(
                                'Submitted: ${sub.submittedAt.day}/${sub.submittedAt.month}/${sub.submittedAt.year} - ${sub.stops.length} stops',
                                style: AppTextStyles.caption,
                              ),
                              trailing: StatusPill(
                                label: sub.status.toUpperCase().replaceAll(
                                  '_',
                                  ' ',
                                ),
                                color: pillColor,
                              ),
                            ),
                            if (sub.status == 'needs_changes') ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16.0,
                                  vertical: 8.0,
                                ),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppColors.bgSecondary,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: AppColors.arrivalAlert.withValues(
                                        alpha: 0.3,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Admin Notes:',
                                        style: AppTextStyles.caption.copyWith(
                                          color: AppColors.arrivalAlert,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        sub.reviewNotes ?? 'No notes provided.',
                                        style: AppTextStyles.body.copyWith(
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.emerald,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 6,
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.refresh,
                                            size: 16,
                                            color: Colors.white,
                                          ),
                                          label: Text(
                                            'Re-record / Amend',
                                            style: AppTextStyles.button
                                                .copyWith(
                                                  fontSize: 12,
                                                  color: Colors.white,
                                                ),
                                          ),
                                          onPressed: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    RouteRecordingScreen(
                                                      parentRouteId:
                                                          sub.parentRouteId,
                                                      initialRouteName:
                                                          sub.routeName,
                                                    ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
