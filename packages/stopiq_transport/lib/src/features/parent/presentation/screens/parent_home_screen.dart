import '../../../../operations/screens.dart';
import '../../../../operations/strings.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../../maps/transport_map.dart';
import '../../../../live/live_trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/core/widgets/notification_bell.dart';
import 'package:stopiq_transport/src/core/widgets/status_pill.dart';
import 'package:stopiq_transport/src/core/theme/theme_providers.dart';
import 'package:stopiq_transport/src/features/parent/presentation/parent_providers.dart';
import 'package:stopiq_transport/src/features/parent/presentation/screens/stop_override_dialog.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/features/auth/presentation/auth_providers.dart';

/// Parent tracking home screen.
///
/// Integrates [parentEtasStreamProvider] and [activeBusLocationStreamProvider]
/// to render interactive progress metrics, active map canvas updates, delay checks,
/// and request stop overrides.
class ParentHomeScreen extends ConsumerStatefulWidget {
  const ParentHomeScreen({super.key});

  @override
  ConsumerState<ParentHomeScreen> createState() => _ParentHomeScreenState();
}

class _ParentHomeScreenState extends ConsumerState<ParentHomeScreen> {
  int _currentIndex = 0;
  Timer? freshnessTimer;
  @override
  void initState() {
    super.initState();
    freshnessTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    freshnessTimer?.cancel();
    super.dispose();
  }

  void _openOverrideDialog() {
    showDialog(
      context: context,
      builder: (context) => const StopOverrideDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = ref.watch(parentSelectedChildProvider);
    final busAsync = ref.watch(
      activeBusLocationStreamProvider(child?.busId ?? ''),
    );
    final etasAsync = ref.watch(parentEtasStreamProvider(child?.busId ?? ''));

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
          if (child != null)
            IconButton(
              tooltip: tr('history', ref.watch(operationsLanguageProvider)),
              icon: const Icon(Icons.history),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      ParentOperationsScreen(studentId: child.studentId),
                ),
              ),
            ),
          const NotificationBell(),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: () => signOutTransport(context, ref),
          ),
        ],
      ),
      body: _buildBody(busAsync, etasAsync),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          if (index == 2) {
            context.push('/notifications');
          } else if (index == 3) {
            context.push('/notifications/settings');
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
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profile'),
          BottomNavigationBarItem(
            icon: Icon(Icons.notifications),
            label: 'Notifications',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    AsyncValue<BusModel?> busState,
    AsyncValue<List<StopEta>> etasAsync,
  ) {
    final bus = busState.value;
    final child = ref.watch(parentSelectedChildProvider);
    final children = ref.watch(parentChildrenProvider);
    if (children.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (children.hasError) {
      return Center(child: Text('Could not load children: ${children.error}'));
    }
    if (child == null) {
      return const Center(child: Text('No children assigned to transport.'));
    }
    if (busState.hasError) {
      return Center(
        child: Text('Could not load the assigned trip: ${busState.error}'),
      );
    }
    if (busState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (child.busId.isEmpty || bus == null) {
      return const Center(child: Text('No bus assigned to this child.'));
    }
    if (_currentIndex == 3) {
      return _buildSettingsView();
    }

    if (_currentIndex == 1 || _currentIndex == 2) {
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
            // ── Profile Card ─────────────────────────────────────────────
            AppCard(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.emerald,
                    child: Text(
                      child.name.isEmpty ? '?' : child.name[0],
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(child.name, style: AppTextStyles.cardTitle),
                        const SizedBox(height: AppSpacing.s4),
                        Text(
                          'Stop: ${child.defaultStopId}',
                          style: AppTextStyles.caption,
                        ),
                      ],
                    ),
                  ),
                  DropdownButton<String>(
                    value: child.studentId,
                    items: (children.value ?? [])
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.studentId,
                            child: Text(s.name),
                          ),
                        )
                        .toList(),
                    onChanged: (id) =>
                        ref.read(selectedChildIdProvider.notifier).state = id,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s16),

            // ── Dynamic Dark Map Preview Canvas ───────────────────────────
            Text('Live Location Canvas', style: AppTextStyles.cardTitle),
            const SizedBox(height: AppSpacing.s12),
            _buildLocationCanvas(bus),
            const SizedBox(height: AppSpacing.s16),

            // ── Live Bus Tracking Card ──────────────────────────────────
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Live Bus Tracking', style: AppTextStyles.cardTitle),
                      StatusPill(
                        label: bus.status.replaceAll('_', ' ').toUpperCase(),
                        color: _getStatusColor(bus.status),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s16),

                  // Bus & Driver Details
                  Row(
                    children: [
                      Image.asset(
                        'packages/stopiq_transport/assets/images/school_bus.png',
                        width: 56,
                        height: 56,
                      ),
                      const SizedBox(width: AppSpacing.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  bus.plateNumber,
                                  style: AppTextStyles.bodyMedium,
                                ),
                                const SizedBox(width: AppSpacing.s8),
                                Text(
                                  bus.routeId ?? 'No route assigned',
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.emerald,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.s4),
                            Text(
                              'Driver ID: ${bus.driverId ?? 'Unassigned'}',
                              style: AppTextStyles.caption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s16),
                  const Divider(),
                  const SizedBox(height: AppSpacing.s16),

                  // Horiz Stop ETAs list
                  etasAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (err, st) =>
                        Center(child: Text('Error loading ETAs: $err')),
                    data: (etas) {
                      if (etas.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'No stop logs published yet.',
                              style: AppTextStyles.caption,
                            ),
                          ),
                        );
                      }

                      return SizedBox(
                        height: 60,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: etas.length,
                          itemBuilder: (context, idx) {
                            final eta = etas[idx];
                            final isLast = idx == etas.length - 1;

                            return Row(
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      eta.etaTime,
                                      style: AppTextStyles.caption.copyWith(
                                        color: eta.etaMinutes <= 5
                                            ? AppColors.arrivalAlert
                                            : AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.s4),
                                    Row(
                                      children: [
                                        Icon(
                                          eta.distanceRemainingMeters <= 500
                                              ? Icons.check_circle
                                              : Icons.radio_button_unchecked,
                                          size: 14,
                                          color:
                                              eta.distanceRemainingMeters <= 500
                                              ? AppColors.emerald
                                              : AppColors.textDisabled,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          eta.stopName,
                                          style: AppTextStyles.caption.copyWith(
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (!isLast)
                                  Container(
                                    width: 40,
                                    height: 1,
                                    color: AppColors.divider,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s16),

            ListTile(
              leading: const Icon(Icons.notifications_active),
              title: const Text('Notification preferences'),
              onTap: () => context.push('/notifications/settings'),
            ),
            // ── Quick Actions ───────────────────────────────────────────
            Text('Quick Actions', style: AppTextStyles.cardTitle),
            const SizedBox(height: AppSpacing.s12),
            Row(
              children: [
                Expanded(
                  child: AppCard(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    onTap: _openOverrideDialog,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.edit_location,
                          size: 24,
                          color: AppColors.emerald,
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        Text(
                          'Request\nStop Change',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: AppCard(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.calendar_today,
                          size: 24,
                          color: AppColors.emerald,
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        Text(
                          'Schedule',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: AppCard(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(
                          'packages/stopiq_transport/assets/images/school_bus.png',
                          width: 36,
                          height: 36,
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        Text(
                          'Bus Info',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: AppCard(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.phone,
                          size: 24,
                          color: AppColors.emerald,
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        Text(
                          'Contact\nDriver',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s16),

            // ── Other Services ──────────────────────────────────────────
            Text('Other Services', style: AppTextStyles.cardTitle),
            const SizedBox(height: AppSpacing.s12),
            GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: AppSpacing.s12,
              crossAxisSpacing: AppSpacing.s12,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _otherServiceItem(Icons.check_circle, 'Attendance'),
                _otherServiceItem(Icons.menu_book, 'Homework'),
                _otherServiceItem(Icons.payments, 'Fees'),
                _otherServiceItem(Icons.campaign, 'Notices'),
                _otherServiceItem(Icons.more_horiz, 'More'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsView() {
    final currentThemeMode = ref.watch(themeModeProvider);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: [
          Text('Settings', style: AppTextStyles.h2),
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

          // Profile Info Stub Card
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('User Account', style: AppTextStyles.cardTitle),
                const SizedBox(height: AppSpacing.s12),
                const Text(
                  'Email: parent@school.com',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: AppSpacing.s4),
                const Text(
                  'Role: School Transport Parent',
                  style: TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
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

  Widget _buildLocationCanvas(BusModel? bus) {
    final routeState = ref.watch(parentRouteProvider), route = routeState.value;
    final positionState = bus?.activeTripId == null
        ? null
        : ref.watch(liveTripPositionProvider(bus!.activeTripId!));
    final p = positionState?.value,
        attendance = ref.watch(parentChildAttendanceProvider).value;
    final stale =
        p != null && DateTime.now().millisecondsSinceEpoch - p.ts > 60000;
    final etas =
        ref.watch(parentEtasStreamProvider(bus?.busId ?? '')).value ?? [];
    final stopId =
        attendance?['stopId'] ??
        ref.watch(parentSelectedChildProvider)?.defaultStopId;
    final matching = etas.where((e) => e.stopId == stopId).toList();
    final status = attendance?['status'] == 'deboarded'
        ? 'Dropped'
        : bus?.activeTripId == null
        ? 'Not started'
        : !stale &&
              matching.isNotEmpty &&
              matching.first.distanceRemainingMeters <= 100
        ? 'Arrived'
        : 'On the way';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Chip(label: Text(status)),
        if (routeState.hasError) Text('Route unavailable: ${routeState.error}'),
        if (positionState?.hasError == true)
          const Text('Live location unavailable. Reconnecting…'),
        Text(
          p == null
              ? 'Waiting for GPS'
              : 'Last updated ${DateTime.fromMillisecondsSinceEpoch(p.ts).toLocal()}${stale ? ' · STALE — no update for over 60 seconds' : ''}',
          style: TextStyle(color: stale ? Colors.orange : null),
        ),
        if (matching.isNotEmpty && !stale)
          Text(
            'ETA ${matching.first.etaMinutes} min · ${matching.first.distanceRemainingMeters} m (estimate)',
          ),
        SizedBox(
          height: 280,
          child: TransportMap(
            key: ValueKey(bus?.activeTripId ?? bus?.busId),
            path: (route?.polyline ?? [])
                .map((v) => LatLng(v['lat']!, v['lng']!))
                .toList(),
            stops: route?.stops ?? [],
            bus: p == null ? null : LatLng(p.lat, p.lng),
            heading: p?.heading ?? 0,
          ),
        ),
      ],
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

  Widget _otherServiceItem(IconData icon, String label) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.s12),
      onTap: () {},
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 24, color: AppColors.textDisabled),
          const SizedBox(height: AppSpacing.s8),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textDisabled,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
