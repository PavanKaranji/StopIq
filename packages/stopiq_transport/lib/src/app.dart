import 'integration/erp_login_screen.dart';
import 'core/firebase/firebase_providers.dart';
import 'integration/erp_session.dart';
import 'notifications/notification_lifecycle.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/design/app_theme.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/router/router.dart';
import 'package:stopiq_transport/src/core/theme/theme_providers.dart';
import 'package:stopiq_transport/src/core/web/web_app_shell.dart';

/// Root application widget.
///
/// Configures the app to use [GoRouter] for role-based navigation, guards,
/// and reactive Light/Dark system and manual themes.
class StopIQApp extends ConsumerWidget {
  const StopIQApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = erpAccessEnabled ? ref.watch(erpSessionProvider) : null;
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'StopIQ',
      debugShowCheckedModeBanner: false,
      themeMode: kIsWeb ? ThemeMode.light : themeMode,
      theme: kIsWeb ? AppTheme.web : AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, child) {
        // Automatically sync system or manual preference brightness
        AppColors.isDark = Theme.of(context).brightness == Brightness.dark;
        final content = Column(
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
        final transportRoles = session?.selected?.roles ?? const <String>[];
        final webRole = transportRoles.cast<String?>().firstWhere(
          (role) =>
              role == 'transport_admin' || role == 'driver' || role == 'parent',
          orElse: () => profile?.role,
        );
        if (kIsWeb && webRole != null && session?.choosing != true) {
          return WebAppShell(
            role: webRole,
            router: router,
            schoolName: session?.selected?.schoolName,
            branchName: session?.selected?.branchName,
            child: content,
          );
        }
        return content;
      },
      routerConfig: router,
    );
  }
}
