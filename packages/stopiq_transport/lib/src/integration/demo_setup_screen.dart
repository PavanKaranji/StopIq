import 'package:flutter/material.dart';

/// Missing demo build flags must not lead to unscoped Firebase phone sign-in.
class DemoSetupScreen extends StatelessWidget {
  const DemoSetupScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Demo configuration required')),
    body: const SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This emulator build has ERP transport sign-in disabled. Phone verification alone cannot grant transport access.',
            ),
            SizedBox(height: 16),
            Text(
              'Stop this run, then launch from mobile/ using the demo configuration:',
            ),
            SizedBox(height: 12),
            SelectableText(
              'STOPIQ_LOCAL_DEMO=true flutter run --no-pub --dart-define-from-file=config/demo.android.json',
            ),
            SizedBox(height: 16),
            Text(
              'The demo sign-in screen is titled Transport sign-in and includes role, tenant and branch. For a physical phone, use the LAN command in docs/DEMO.md. Rebuild after changing flags; hot reload does not change them.',
            ),
          ],
        ),
      ),
    ),
  );
}
