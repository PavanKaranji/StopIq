import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Desktop navigation for the browser build. Native apps retain their own
/// bottom navigation and app bars.
class WebAppShell extends StatelessWidget {
  const WebAppShell({
    required this.role,
    required this.router,
    required this.child,
    this.schoolName,
    this.branchName,
    super.key,
  });

  final String role;
  final GoRouter router;
  final Widget child;
  final String? schoolName;
  final String? branchName;

  static const _navy = Color(0xFF1E3A8A);
  static const _blue = Color(0xFF3B5BDB);
  static const _muted = Color(0xFF6B7280);
  static const _border = Color(0xFFE5E7EB);

  List<_WebNavItem> get _items => switch (role) {
    'transport_admin' => const [
      _WebNavItem('Overview', Icons.dashboard_outlined, '/admin'),
      _WebNavItem('Live fleet', Icons.map_outlined, '/admin/fleet'),
      _WebNavItem('Vehicles', Icons.directions_bus_outlined, '/admin/setup'),
      _WebNavItem('Alerts', Icons.notifications_none, '/notifications'),
      _WebNavItem('Broadcasts', Icons.campaign_outlined, '/admin/broadcast'),
    ],
    'driver' => const [
      _WebNavItem('Today’s route', Icons.route_outlined, '/driver'),
      _WebNavItem('Alerts', Icons.notifications_none, '/notifications'),
    ],
    _ => const [
      _WebNavItem('My children', Icons.home_outlined, '/parent'),
      _WebNavItem('Alerts', Icons.notifications_none, '/notifications'),
      _WebNavItem('Preferences', Icons.tune, '/notifications/settings'),
    ],
  };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: router.routeInformationProvider,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 960;
        final location = router.routeInformationProvider.value.uri.path;
        if (compact) {
          return Column(
            children: [
              _compactNavigation(context, location),
              Expanded(child: child),
            ],
          );
        }
        return Row(
          children: [
            SizedBox(width: 272, child: _sideNavigation(context, location)),
            Expanded(
              child: ColoredBox(
                color: const Color(0xFFF5F7FB),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1280),
                    child: SizedBox(width: double.infinity, child: child),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _sideNavigation(BuildContext context, String location) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: _border)),
    ),
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 20, 20),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _navy,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.directions_bus, color: Colors.white),
                ),
                const SizedBox(width: 12),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'StopIQ',
                      style: TextStyle(
                        color: _navy,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'TRANSPORT',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 10,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _border),
          if (schoolName != null || branchName != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    schoolName ?? 'Transport workspace',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF1F2937),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (branchName != null)
                    Text(
                      branchName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text(
              role == 'transport_admin' ? 'WORKSPACE' : 'TRANSPORT',
              style: const TextStyle(
                color: _muted,
                fontSize: 11,
                letterSpacing: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final item in _items)
            _navigationItem(item, location, dense: true),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: const Text(
              'School transport, clearly in view.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _compactNavigation(BuildContext context, String location) => Container(
    height: 60,
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: _border)),
    ),
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      children: [
        for (final item in _items)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _navigationItem(item, location, dense: false),
          ),
      ],
    ),
  );

  Widget _navigationItem(
    _WebNavItem item,
    String location, {
    required bool dense,
  }) {
    final selected =
        location == item.path ||
        (item.path != '/admin' && location.startsWith('${item.path}/'));
    final foreground = selected ? _blue : const Color(0xFF4B5563);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: InkWell(
        onTap: () => router.go(item.path),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: BoxConstraints(minHeight: 44, minWidth: dense ? 0 : 112),
          margin: dense
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 2)
              : null,
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 12 : 14,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEEF2FF) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: dense ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Icon(item.icon, size: 20, color: foreground),
              const SizedBox(width: 12),
              Text(
                item.label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WebNavItem {
  const _WebNavItem(this.label, this.icon, this.path);
  final String label;
  final IconData icon;
  final String path;
}
