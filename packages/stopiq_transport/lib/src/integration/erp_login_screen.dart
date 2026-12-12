import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'erp_session.dart';
import 'local_demo.dart';
import '../features/auth/presentation/auth_providers.dart';

class ScopeChooser extends ConsumerWidget {
  const ScopeChooser({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(erpSessionProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Choose your school',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text('Select the transport access you want to use.'),
                const SizedBox(height: 16),
                for (final scope in state.scopes)
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      title: Text('${scope.schoolName} · ${scope.branchName}'),
                      subtitle: Text(
                        '${scope.displayName}\n${scope.roles.map((r) => r.replaceAll('_', ' ')).join(', ')}',
                      ),
                      trailing: scope.key == state.rememberedKey
                          ? const Icon(
                              Icons.check_circle,
                              semanticLabel: 'Last selected',
                            )
                          : const Icon(Icons.chevron_right),
                      onTap: state.busy
                          ? null
                          : () => ref
                                .read(erpSessionProvider.notifier)
                                .selectScope(scope.key),
                    ),
                  ),
                if (state.busy) const LinearProgressIndicator(),
                if (state.message != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      state.message!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TransportProfileCard extends ConsumerWidget {
  const TransportProfileCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!erpAccessEnabled) return const SizedBox.shrink();
    final selected = ref.watch(erpSessionProvider).selected;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.school_outlined),
        title: Text(selected?.displayName ?? 'Transport profile'),
        subtitle: Text(
          selected == null
              ? 'Switch school or branch'
              : '${selected.schoolName}\n${selected.branchName} · ${selected.roles.map((r) => r.replaceAll('_', ' ')).join(', ')}',
        ),
        trailing: const Icon(
          Icons.swap_horiz,
          semanticLabel: 'Switch school or branch',
        ),
        onTap: () {
          if (ModalRoute.of(context) is PopupRoute) Navigator.of(context).pop();
          ref.read(erpSessionProvider.notifier).switchScopes();
        },
      ),
    );
  }
}

class ErpLoginScreen extends ConsumerStatefulWidget {
  const ErpLoginScreen({super.key});
  @override
  ConsumerState<ErpLoginScreen> createState() => _ErpLoginState();
}

class _ErpLoginState extends ConsumerState<ErpLoginScreen>
    with SingleTickerProviderStateMixin {
  final email = TextEditingController(),
      password = TextEditingController(),
      phone = TextEditingController(),
      code = TextEditingController();
  late final TabController tabs;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    tabs = TabController(length: 2, vsync: this);
    tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    tabs.dispose();
    for (final c in [email, password, phone, code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function(ErpSession) action) async {
    FocusScope.of(context).unfocus();
    ref.read(sessionEndedMessageProvider.notifier).state = null;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action(ref.read(erpSessionProvider.notifier));
    } catch (e) {
      if (mounted) setState(() => error = signInError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(erpSessionProvider);
    final sessionEndedMessage = ref.watch(sessionEndedMessageProvider);
    if (state.choosing) return const ScopeChooser();
    final waiting = busy || state.busy;
    Widget field(
      String label,
      TextEditingController c, {
      bool secret = false,
      TextInputType? keyboard,
    }) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: TextField(
        controller: c,
        obscureText: secret,
        enabled: !waiting,
        keyboardType: keyboard,
        autocorrect: false,
        enableSuggestions: !secret,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        textInputAction: secret ? TextInputAction.done : TextInputAction.next,
        onSubmitted: secret && !waiting
            ? (_) => run((s) => s.login(email.text.trim(), password.text))
            : null,
      ),
    );
    void prefill(String value) {
      ref.read(erpSessionProvider.notifier).clearMessage();
      setState(() {
        error = null;
        code.clear();
        if (value.startsWith('+')) {
          tabs.index = 1;
          phone.text = value;
        } else {
          tabs.index = 0;
          email.text = value;
          password.text = 'Demo-local-only-123!';
        }
      });
    }

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset(
                        'packages/stopiq_transport/assets/images/AppBarLight.png',
                        width: 180,
                        height: 64,
                        fit: BoxFit.contain,
                        semanticLabel: 'StopIQ',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Welcome to StopIQ',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text('Sign in to your school transport account.'),
                    const SizedBox(height: 20),
                    TabBar(
                      controller: tabs,
                      onTap: (_) {
                        ref.read(erpSessionProvider.notifier).clearMessage();
                        setState(() => error = null);
                      },
                      tabs: const [
                        Tab(text: 'Email'),
                        Tab(text: 'Phone'),
                      ],
                    ),
                    if (tabs.index == 0) ...[
                      field(
                        'Email',
                        email,
                        keyboard: TextInputType.emailAddress,
                      ),
                      field('Password', password, secret: true),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: waiting
                            ? null
                            : () => run(
                                (s) =>
                                    s.login(email.text.trim(), password.text),
                              ),
                        child: const Text('Sign in'),
                      ),
                    ] else ...[
                      field(
                        'Phone number',
                        phone,
                        keyboard: TextInputType.phone,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: waiting
                            ? null
                            : () => run((s) => s.sendCode(phone.text.trim())),
                        child: const Text('Send verification code'),
                      ),
                      field(
                        'Verification code',
                        code,
                        keyboard: TextInputType.number,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: waiting
                            ? null
                            : () => run((s) => s.verifyCode(code.text.trim())),
                        child: const Text('Verify and sign in'),
                      ),
                    ],
                    if (waiting) const LinearProgressIndicator(),
                    if (error ?? state.message ?? sessionEndedMessage
                        case final String message)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    if (localDemoEnabled)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: ExpansionTile(
                          title: const Text('Demo accounts'),
                          subtitle: const Text('Synthetic local accounts only'),
                          children: [
                            for (final item in const [
                              ('Parent 1 · North', 'parent1@demo.stopiq.test'),
                              (
                                'Transport admin · North',
                                'transport1@demo.stopiq.test',
                              ),
                              ('Driver 1 · North', '+15555550101'),
                              ('Driver 2 · North and South', '+15555550102'),
                              ('Parent 7 · South', 'parent7@demo.stopiq.test'),
                              (
                                'Transport admin · South',
                                'transport2@demo.stopiq.test',
                              ),
                              ('Driver 3 · South', '+15555550103'),
                            ])
                              ListTile(
                                title: Text(item.$1),
                                onTap: waiting ? null : () => prefill(item.$2),
                              ),
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('Phone verification code: 123456'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
