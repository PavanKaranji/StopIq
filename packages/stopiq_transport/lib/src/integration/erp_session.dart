import 'local_demo.dart';
import 'tenant_context.dart';
import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../core/firebase/firebase_providers.dart';

const erpAccessEnabled =
    localDemoEnabled || bool.fromEnvironment('STOPIQ_ACCESS_ENABLED');
const _erpOrigin = String.fromEnvironment('STOPIQ_ERP_ORIGIN');
const _exchangeOrigin = String.fromEnvironment('STOPIQ_EXCHANGE_ORIGIN');

class SessionFailure implements Exception {
  final int status;
  final String code;
  const SessionFailure(this.status, this.code);
  bool get revoked => status == 401 || status == 403;
  @override
  String toString() => code;
}

/// No service credentials, passwords or ERP refresh tokens are persisted by this client.
class SessionHttp {
  final http.Client client;
  SessionHttp({http.Client? client}) : client = client ?? http.Client();
  Future<Map<String, dynamic>> post(
    String origin,
    String path,
    Map<String, dynamic> data, {
    String? bearer,
    String? clientType,
  }) async {
    final base = Uri.parse(origin);
    if (base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.scheme != 'https' &&
            !(base.scheme == 'http' &&
                (['127.0.0.1', 'localhost', '::1'].contains(base.host) ||
                    (localDemoEnabled &&
                        localDemoHost(base.host, emulatorHost)))))) {
      throw const SessionFailure(
        422,
        'Configure HTTPS or a loopback emulator endpoint.',
      );
    }
    final request = http.Request('POST', Uri.parse('$origin$path'))
      ..followRedirects = false
      ..headers.addAll({
        'content-type': 'application/json',
        if (bearer != null) 'authorization': 'Bearer $bearer',
        'x-vidya-client': ?clientType,
      })
      ..body = jsonEncode(data);
    // Parent identity exchange reconciles the scoped snapshot/history before
    // issuing claims. A cold local fixture can exceed the ordinary API timeout.
    final timeout = path == '/stopiqExchangeErpIdentity'
        ? const Duration(seconds: 60)
        : const Duration(seconds: 8);
    final response = await client.send(request).timeout(timeout);
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 8),
    )) {
      bytes.addAll(chunk);
      if (bytes.length > 2000000) {
        throw const SessionFailure(502, 'Response exceeds limit.');
      }
    }
    if (response.statusCode != 200) {
      throw SessionFailure(
        response.statusCode,
        [401, 403].contains(response.statusCode)
            ? 'Transport access expired or was revoked. Sign in again or contact your branch admin.'
            : 'Service unavailable. Local trip points remain on this device.',
      );
    }
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
  }
}

Future<FirebaseAuth> driverPhoneAuth(FirebaseApp main) async {
  final name = '${main.name}-transport-phone';
  FirebaseApp secondary;
  try {
    secondary = Firebase.app(name);
  } catch (_) {
    secondary = await Firebase.initializeApp(name: name, options: main.options);
  }
  final auth = FirebaseAuth.instanceFor(app: secondary);
  if (useEmulators) {
    await auth.useAuthEmulator(emulatorHost, 9099, automaticHostMapping: false);
    await auth.setSettings(appVerificationDisabledForTesting: true);
  }
  return auth;
}

Future<Map<String, dynamic>> exchangeDriverSession(
  FirebaseAuth main,
  String tenantId,
  String branchId, {
  SessionHttp? api,
  FirebaseAuth? phoneProof,
}) async {
  final proof = phoneProof ?? await driverPhoneAuth(main.app);
  final user = proof.currentUser;
  if (user == null) {
    throw const SessionFailure(
      401,
      'Driver phone sign-in is required. GPS remains buffered.',
    );
  }
  final token = await user.getIdToken(true);
  final result = await (api ?? SessionHttp()).post(
    _exchangeOrigin,
    '/stopiqExchangeDriverPhone',
    {'tenantId': tenantId, 'branchId': branchId},
    bearer: token,
  );
  if (main.currentUser != null && main.currentUser!.uid != result['uid']) {
    throw const SessionFailure(
      403,
      'A different driver cannot resume this trip.',
    );
  }
  await main.signInWithCustomToken(result['customToken'] as String);
  return result;
}

/// A legacy phone proof is not a transport login. Discard only that unscoped
/// session when switching to the ERP flow; never erase an authorized driver's
/// session or locally buffered trip data.
Future<bool> clearLegacyPhoneProof(FirebaseAuth auth) async {
  final user = auth.currentUser;
  if (user == null ||
      !user.providerData.any((provider) => provider.providerId == 'phone')) {
    return false;
  }
  Map<String, dynamic> claims;
  try {
    claims = (await user.getIdTokenResult()).claims ?? {};
  } on FirebaseAuthException {
    // Offline boot must not destroy a driver's cached session or stop buffering.
    return false;
  }
  final firebase = claims['firebase'];
  if (firebase is! Map || firebase['sign_in_provider'] != 'phone') return false;
  try {
    TenantContext.fromClaims(user.uid, claims);
    return false;
  } on StateError {
    await auth.signOut();
    return true;
  }
}

/// An expired grant never stops capture. It only closes the upload gate.
class UploadLease {
  final Future<int> Function() renew;
  final int Function() now;
  int expiresAt = 0;
  Future<void>? _pending;
  bool revoked = false;
  UploadLease(this.renew, {int Function()? clock})
    : now = clock ?? (() => DateTime.now().millisecondsSinceEpoch);
  Future<void> authorize({required bool online}) async {
    if (!online) {
      throw const SessionFailure(503, 'Offline: buffering GPS locally.');
    }
    if (revoked) {
      throw const SessionFailure(403, 'Grant revoked: uploads blocked.');
    }
    if (expiresAt > now() + 60000) return;
    await (_pending ??= _refresh().whenComplete(() => _pending = null));
    if (expiresAt <= now()) {
      throw const SessionFailure(401, 'Transport grant expired.');
    }
  }

  Future<void> _refresh() async {
    try {
      expiresAt = await renew();
    } on SessionFailure catch (e) {
      expiresAt = 0;
      if (e.revoked) revoked = true;
      rethrow;
    }
  }
}

class ErpSessionState {
  final String? message;
  final bool busy;
  const ErpSessionState({this.message, this.busy = false});
}

final erpSessionProvider = StateNotifierProvider<ErpSession, ErpSessionState>((
  ref,
) {
  return ErpSession(ref.read(firebaseAuthProvider));
});

class ErpSession extends StateNotifier<ErpSessionState> {
  final FirebaseAuth auth;
  final SessionHttp api;
  Timer? timer;
  String? _refreshToken, _accessToken;
  String tenantId = '', branchId = '', mode = 'parent';
  String? verificationId;
  bool _renewing = false;
  ErpSession(this.auth, {SessionHttp? api})
    : api = api ?? SessionHttp(),
      super(const ErpSessionState()) {
    timer = Timer.periodic(const Duration(seconds: 60), (_) => renew());
  }
  void configure(String tenant, String branch, String role) {
    final valid = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
    if (!valid.hasMatch(tenant) || !valid.hasMatch(branch)) {
      throw const SessionFailure(422, 'Enter your tenant and branch IDs.');
    }
    tenantId = tenant;
    branchId = branch;
    mode = role;
  }

  Future<void> login(String email, String password) async {
    state = const ErpSessionState(busy: true);
    try {
      final result = await api.post(_erpOrigin, '/auth/login', {
        'email': email,
        'password': password,
      }, clientType: mode == 'parent' ? 'mobile' : 'web');
      _accessToken = result['accessToken'] as String;
      _refreshToken = result['refreshToken'] as String;
      await _exchange();
      state = const ErpSessionState();
    } catch (e) {
      state = ErpSessionState(message: e.toString());
      rethrow;
    }
  }

  Future<void> _exchange() async {
    if (mode == 'driver') {
      await exchangeDriverSession(auth, tenantId, branchId, api: api);
      return;
    }
    final a = await api.post(
      _erpOrigin,
      '/api/integrations/stopiq/v1/identity/assertions',
      {'tenantId': tenantId, 'branchId': branchId},
      bearer: _accessToken,
    );
    final result = await api.post(
      _exchangeOrigin,
      '/stopiqExchangeErpIdentity',
      {'tenantId': tenantId, 'branchId': branchId, 'assertion': a['assertion']},
    );
    await auth.signInWithCustomToken(result['customToken'] as String);
  }

  Future<void> sendCode(String phone) async {
    final proof = await driverPhoneAuth(auth.app);
    await proof.verifyPhoneNumber(
      phoneNumber: phone,
      verificationCompleted: (credential) async {
        try {
          await proof.signInWithCredential(credential);
          await _exchange();
          state = const ErpSessionState();
        } catch (e) {
          state = ErpSessionState(message: e.toString());
        }
      },
      verificationFailed: (e) {
        state = ErpSessionState(message: e.code);
      },
      codeSent: (id, _) {
        verificationId = id;
        state = const ErpSessionState(
          message: 'Enter the SMS verification code.',
        );
      },
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<void> verifyCode(String code) async {
    if (verificationId == null) {
      throw const SessionFailure(422, 'Request a verification code first.');
    }
    final proof = await driverPhoneAuth(auth.app);
    await proof.signInWithCredential(
      PhoneAuthProvider.credential(
        verificationId: verificationId!,
        smsCode: code,
      ),
    );
    await _exchange();
    state = const ErpSessionState();
  }

  Future<void> renew() async {
    if (_renewing || auth.currentUser == null) return;
    _renewing = true;
    try {
      final token = await auth.currentUser!.getIdTokenResult();
      final claims = token.claims?['transport'] as Map?;
      if (claims == null) return;
      tenantId = claims['tenantId'] as String;
      branchId = claims['branchId'] as String;
      mode = claims['role'] as String;
      if ((claims['expiresAt'] as num? ?? 0) >
          DateTime.now().millisecondsSinceEpoch + 60000) {
        return;
      }
      if (mode != 'driver') {
        if (_refreshToken == null) {
          throw const SessionFailure(
            401,
            'Sign in to ERP again to renew this session.',
          );
        }
        final result = await api.post(_erpOrigin, '/auth/refresh', {
          'refreshToken': _refreshToken,
        }, clientType: mode == 'parent' ? 'mobile' : 'web');
        _refreshToken = result['refreshToken'] as String;
        _accessToken = result['accessToken'] as String;
      }
      await _exchange();
      state = const ErpSessionState();
    } on SessionFailure catch (e) {
      state = ErpSessionState(message: e.toString());
      if (e.revoked && mode != 'driver') await auth.signOut();
    } catch (_) {
      state = const ErpSessionState(
        message:
            'Offline or renewal unavailable. GPS stays buffered; uploads require a valid grant.',
      );
    } finally {
      _renewing = false;
    }
  }

  Future<void> logout() async {
    if (auth.currentUser != null) {
      await api.post(
        _exchangeOrigin,
        '/stopiqRevokeTransportSession',
        {},
        bearer: await auth.currentUser!.getIdToken(true),
      );
    }
    if (_refreshToken != null) {
      await api.post(_erpOrigin, '/auth/logout', {
        'refreshToken': _refreshToken,
      });
    }
    await (await driverPhoneAuth(auth.app)).signOut();
    await auth.signOut();
    _refreshToken = null;
    _accessToken = null;
    state = const ErpSessionState();
  }

  @override
  void dispose() {
    timer?.cancel();
    api.client.close();
    super.dispose();
  }
}
