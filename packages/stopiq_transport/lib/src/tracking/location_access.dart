import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

/// Consent occurs in the foreground before any background service is started.
Future<bool> requestTripLocation(BuildContext context) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Location during this trip'),
      content: const Text(
        'StopIQ shares your bus location with assigned families and school transport staff while a trip is active, including when the screen is off or the app is in the background. Location points are buffered on this device when offline. Tracking stops when the trip ends.',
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
  if (agreed != true) return false;
  if (!await Geolocator.isLocationServiceEnabled()) {
    await Geolocator.openLocationSettings();
    return false;
  }
  final foreground = await Permission.locationWhenInUse.request();
  if (!foreground.isGranted) {
    if (foreground.isPermanentlyDenied) await openAppSettings();
    return false;
  }
  if (!context.mounted) return false;
  if (!await Permission.locationAlways.isGranted) {
    if (!context.mounted) return false;
    final background = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Allow background tracking'),
        content: const Text(
          'Choose “Allow all the time” on Android or “Always” on iOS so an active bus trip can update with the screen off. You can decline and continue with attendance; reliable background tracking will be unavailable.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Foreground only'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open permission settings'),
          ),
        ],
      ),
    );
    if (background == true) await Permission.locationAlways.request();
  }
  await Permission.notification
      .request(); // Android foreground-service visibility; no FCM.
  return true;
}

class TrackingGuidanceScreen extends StatelessWidget {
  const TrackingGuidanceScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reliable trip tracking')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Before driving',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const Text(
          'Enable precise location and Always / Allow all the time. Keep the persistent “Active bus trip” notification visible. If your phone restricts battery usage, choose Unrestricted battery use for StopIQ in app settings. Do not force-stop the app. After an OS restart or force-stop, reopen StopIQ and resume the assigned trip.',
        ),
        FilledButton(
          onPressed: () => openAppSettings(),
          child: const Text('Open app settings'),
        ),
        OutlinedButton(
          onPressed: () => Geolocator.openLocationSettings(),
          child: const Text('Open location settings'),
        ),
        const Text(
          'If background permission is declined, tracking works only while the app is available. Attendance remains usable. A warning is shown; no simulated locations replace missing GPS.',
        ),
      ],
    ),
  );
}
