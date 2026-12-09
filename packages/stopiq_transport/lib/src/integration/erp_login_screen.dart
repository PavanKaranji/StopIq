import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'erp_session.dart';
import 'local_demo.dart';

class ErpLoginScreen extends ConsumerStatefulWidget {
  const ErpLoginScreen({super.key});
  @override
  ConsumerState<ErpLoginScreen> createState() => _ErpLoginState();
}

class _ErpLoginState extends ConsumerState<ErpLoginScreen> {
  final tenant = TextEditingController(),
      branch = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController(),
      phone = TextEditingController(),
      code = TextEditingController();
  String mode = 'parent';
  @override
  void initState() {
    super.initState();
    if (localDemoEnabled) {
      tenant.text = demoTenantId;
      branch.text = demoNorthBranchId;
    }
  }

  bool busy = false;
  String? error;
  @override
  void dispose() {
    for (final c in [tenant, branch, email, password, phone, code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function(ErpSession) action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final session = ref.read(erpSessionProvider.notifier);
      session.configure(tenant.text.trim(), branch.text.trim(), mode);
      await action(session);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(erpSessionProvider);
    Widget field(
      String label,
      TextEditingController c, {
      bool secret = false,
      TextInputType? keyboard,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: c,
        obscureText: secret,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Transport sign-in')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              DropdownButtonFormField<String>(
                initialValue: mode,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                    value: 'parent',
                    child: Text('Parent — ERP login'),
                  ),
                  DropdownMenuItem(
                    value: 'transport_admin',
                    child: Text('Transport admin — ERP login'),
                  ),
                  DropdownMenuItem(
                    value: 'driver',
                    child: Text('Driver — phone verification'),
                  ),
                ],
                onChanged: busy ? null : (v) => setState(() => mode = v!),
              ),
              const SizedBox(height: 24),
              if (localDemoEnabled) ...[
                const Text('LOCAL DEMO — synthetic accounts only'),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Demo branch'),
                  initialValue: demoNorthBranchId,
                  items: const [
                    DropdownMenuItem(
                      value: demoNorthBranchId,
                      child: Text(
                        'North — drivers 1/2, parents 1–6, transport1',
                      ),
                    ),
                    DropdownMenuItem(
                      value: demoSouthBranchId,
                      child: Text('South — driver 3, parents 7–9, transport2'),
                    ),
                  ],
                  isExpanded: true,
                  onChanged: busy
                      ? null
                      : (value) => setState(() => branch.text = value!),
                ),
                const SizedBox(height: 16),
              ],
              field('Tenant ID', tenant),
              field('Branch ID', branch),
              if (mode == 'driver') ...[
                field(
                  'Phone including country code',
                  phone,
                  keyboard: TextInputType.phone,
                ),
                ElevatedButton(
                  onPressed: busy
                      ? null
                      : () => run((s) => s.sendCode(phone.text.trim())),
                  child: const Text('Send SMS code'),
                ),
                field('SMS code', code, keyboard: TextInputType.number),
                ElevatedButton(
                  onPressed: busy
                      ? null
                      : () => run((s) => s.verifyCode(code.text.trim())),
                  child: const Text('Verify and sign in'),
                ),
              ] else ...[
                field('ERP email', email, keyboard: TextInputType.emailAddress),
                field('ERP password', password, secret: true),
                ElevatedButton(
                  onPressed: busy
                      ? null
                      : () => run(
                          (s) => s.login(email.text.trim(), password.text),
                        ),
                  child: const Text('Sign in'),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (error ?? state.message case final String message)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(message, semanticsLabel: message),
                ),
              const Text(
                'Access is granted by your branch administrator. A phone number alone does not grant transport access.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
