import 'integration/erp_login_screen.dart';
import 'core/firebase/firebase_providers.dart';
import 'integration/erp_session.dart';
import 'notifications/notification_lifecycle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/design/app_theme.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/router/router.dart';
import 'package:stopiq_transport/src/core/theme/theme_providers.dart';

/// Root application widget.
///
/// Configures the app to use [GoRouter] for role-based navigation, guards,
/// and reactive Light/Dark system and manual themes.
class StopIQApp extends ConsumerWidget {
  const StopIQApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = erpAccessEnabled ? ref.watch(erpSessionProvider) : null;
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'StopIQ',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, child) {
        // Automatically sync system or manual preference brightness
        AppColors.isDark = Theme.of(context).brightness == Brightness.dark;
        return Column(
          children: [
            if (session?.message != null &&
                ref.watch(userProfileProvider).valueOrNull != null &&
                session?.choosing != true)
              Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(session!.message!),
                  ),
                ),
              ),
            Expanded(
              child: session?.choosing == true
                  ? const ScopeChooser()
                  : NotificationLifecycle(child: child!),
            ),
          ],
        );
      },
      routerConfig: router,
    );
  }
}
