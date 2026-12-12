import 'package:shared_preferences/shared_preferences.dart';
import '../core/firebase/firebase_apps.dart';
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
      String reason = '';
      try {
        reason =
            (jsonDecode(utf8.decode(bytes))['error']['code'] as String?) ?? '';
      } catch (_) {}
      throw SessionFailure(
        response.statusCode,
        sessionErrorMessage(reason, response.statusCode, path),
      );
    }
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
  }
}

String sessionErrorMessage(String code, int status, String path) {
  if (code == 'invalid_credentials' ||
      (path.endsWith('/login') && status == 401)) {
    return 'The email or password is incorrect.';
  }
  if ([
    'no_transport_access',
    'driver_not_registered',
    'scope_not_available',
  ].contains(code)) {
    return 'No transport access is available. Contact your school administrator.';
  }
  if ([
    'invalid_session',
    'invalid_phone_session',
    'phone_session_revoked',
    'identity_revoked',
    'identity_changed_or_revoked',
    'emergency_revoked',
    'access_revoked',
    'driver_access_denied',
    'user_disabled',
    'session_revoked',
    'assertion_expired',
    'expired',
  ].contains(code)) {
    return 'Your access has expired or was revoked. Sign in again or contact your school.';
  }
  if (status == 429) return 'Too many attempts. Please wait and try again.';
  if (status >= 500) {
    return 'Cannot connect. Check your connection and try again.';
  }
  return 'This account is unavailable. Contact your school administrator.';
}

String signInError(Object e) {
  if (e is SessionFailure) return e.toString();
  if (e is FirebaseAuthException && e.code == 'network-request-failed') {
    return 'Cannot connect. Check your connection and try again.';
  }
  if (e is FirebaseAuthException && e.code == 'user-disabled') {
    return 'Your access has expired or was revoked. Sign in again or contact your school.';
  }
  if (e is TimeoutException || e is http.ClientException) {
    return 'Cannot connect. Check your connection and try again.';
  }
  if (e is FirebaseAuthException &&
      [
        'invalid-verification-code',
        'invalid-verification-id',
      ].contains(e.code)) {
    return 'The verification code is incorrect or expired.';
  }
  return 'Sign-in could not be completed. Please try again.';
}

class TransportScope {
  final String key, displayName, schoolName, branchName;
  final List<String> roles;
  const TransportScope({
    required this.key,
    required this.displayName,
    required this.schoolName,
    required this.branchName,
    required this.roles,
  });
  factory TransportScope.fromJson(Map<String, dynamic> v) => TransportScope(
    key: v['scopeKey'] as String,
    displayName: v['displayName'] as String,
    schoolName: v['schoolName'] as String,
    branchName: v['branchName'] as String,
    roles: List<String>.from(v['roles'] as List),
  );
}

Future<FirebaseAuth> driverPhoneAuth(FirebaseApp main) async {
  final name = '${main.name}-transport-phone';
  final secondary = await FirebaseApps.getOrCreate(
    name: name,
    options: main.options,
  );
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
  Future<String?> Function()? selectedScope,
  bool Function()? cancelled,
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
  final result = await (api ?? SessionHttp())
      .post(_exchangeOrigin, '/stopiqExchangeDriverPhone', {
        'scopeKey':
            await (selectedScope?.call() ??
                SharedPreferencesAsync().getString(
                  'stopiq.driverScope.$tenantId.$branchId',
                )),
      }, bearer: token);
  if (cancelled?.call() == true) {
    throw StateError('Session was signed out locally.');
  }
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
  final String? message, rememberedKey;
  final bool busy, choosing;
  final List<TransportScope> scopes;
  final TransportScope? selected;
  const ErpSessionState({
    this.message,
    this.busy = false,
    this.choosing = false,
    this.scopes = const [],
    this.selected,
    this.rememberedKey,
  });
}

final erpSessionProvider = StateNotifierProvider<ErpSession, ErpSessionState>((
  ref,
) {
  return ErpSession(
    ref.read(firebaseAuthProvider),
    pauseReads: () => ref.read(scopedListenersProvider).pause(),
    resumeReads: () async {
      // Recreate identity before reopening reads; never reuse a previous scope.
      // The exchange already verified the custom-token claims. Don't wait for
      // a StreamProvider's first snapshot here: it can be in its loading state
      // during the same auth event that is needed to produce that snapshot.
      ref.invalidate(tenantContextProvider);
      ref.invalidate(userProfileProvider);
      ref.read(scopedListenersProvider).resume();
    },
  );
});

class ErpSession extends StateNotifier<ErpSessionState> {
  final FirebaseAuth auth;
  final SessionHttp api;
  final Future<String?> Function(String) loadPreference;
  final Future<void> Function()? pauseReads, resumeReads;
  Timer? timer;
  String? _refreshToken, _accessToken;
  String tenantId = '', branchId = '', mode = 'email';
  String _identityKey = '', _clientType = 'web';
  String? _scopeKey;
  String? verificationId;
  bool _renewing = false, _loggingOut = false;
  int _generation = 0;
  ErpSession(
    this.auth, {
    this.pauseReads,
    this.resumeReads,
    SessionHttp? api,
    Future<String?> Function(String)? loadPreference,
  }) : api = api ?? SessionHttp(),
       loadPreference =
           loadPreference ?? ((key) => SharedPreferencesAsync().getString(key)),
       super(const ErpSessionState()) {
    timer = Timer.periodic(const Duration(seconds: 60), (_) => renew());
  }
  void clearMessage() {
    state = ErpSessionState(
      scopes: state.scopes,
      selected: state.selected,
      choosing: state.choosing,
      rememberedKey: state.rememberedKey,
    );
  }

  Future<void> login(String email, String password) async {
    _loggingOut = false;
    mode = 'email';
    state = const ErpSessionState(busy: true);
    try {
      final result = await api.post(
        _erpOrigin,
        '/api/integrations/stopiq/v1/identity/login',
        {'email': email, 'password': password},
      );
      _accessToken = result['accessToken'] as String;
      _refreshToken = result['refreshToken'] as String;
      _clientType = result['clientType'] as String;
      await discover();
    } catch (e) {
      state = ErpSessionState(message: signInError(e));
    }
  }

  Future<void> discover({bool forceChooser = false}) async {
    final result = mode == 'driver'
        ? await api.post(
            _exchangeOrigin,
            '/stopiqExchangeDriverPhone',
            {},
            bearer: await (await driverPhoneAuth(
              auth.app,
            )).currentUser?.getIdToken(true),
          )
        : await api.post(
            _erpOrigin,
            '/api/integrations/stopiq/v1/identity/options',
            {},
            bearer: _accessToken,
          );
    _identityKey = result['identityKey'] as String;
    final scopes = (result['scopes'] as List)
        .map(
          (v) => TransportScope.fromJson(Map<String, dynamic>.from(v as Map)),
        )
        .toList();
    if (scopes.isEmpty) {
      throw const SessionFailure(
        403,
        'No transport access is available. Contact your school administrator.',
      );
    }
    final remembered = await loadPreference('stopiq.scopeChoice.$_identityKey');
    state = ErpSessionState(
      scopes: scopes,
      choosing: true,
      rememberedKey: remembered,
    );
    if (scopes.length == 1 && !forceChooser) {
      await selectScope(scopes.single.key);
    }
  }

  Future<void> switchScopes() async {
    try {
      final claims =
          (await auth.currentUser?.getIdTokenResult())?.claims?['transport']
              as Map?;
      if (claims?['role'] == 'driver') mode = 'driver';
      if (mode != 'driver' && _accessToken == null) {
        throw const SessionFailure(401, 'Sign in again to switch schools.');
      }
      await discover(forceChooser: true);
    } catch (e) {
      state = ErpSessionState(message: signInError(e));
    }
  }

  Future<void> selectScope(String key) async {
    final before = state;
    final selected = before.scopes.where((s) => s.key == key).firstOrNull;
    if (selected == null) return;
    final currentKey =
        _scopeKey ??
        await SharedPreferencesAsync().getString('stopiq.activeScope');
    if (await SharedPreferencesAsync().getString(
              'stopiq.activeTrackingSession',
            ) !=
            null &&
        key != currentKey) {
      state = ErpSessionState(
        scopes: before.scopes,
        choosing: true,
        message: 'Finish the active trip before switching schools.',
      );
      return;
    }
    state = ErpSessionState(
      scopes: before.scopes,
      busy: true,
      choosing: true,
      rememberedKey: key,
    );
    final previousKey = _scopeKey;
    _scopeKey = key;
    try {
      await pauseReads?.call();
      await _exchange();
      await _signedIn();
      await resumeReads?.call();
      await SharedPreferencesAsync().setString('stopiq.activeScope', key);
      await SharedPreferencesAsync().setString(
        'stopiq.scopeChoice.$_identityKey',
        key,
      );
      state = ErpSessionState(scopes: before.scopes, selected: selected);
    } catch (e) {
      _scopeKey = previousKey;
      state = ErpSessionState(
        scopes: before.scopes,
        choosing: true,
        rememberedKey: key,
        message: signInError(e),
      );
    }
  }

  Future<void> _exchange() async {
    final generation = _generation;
    if (_loggingOut) throw StateError('Session was signed out locally.');
    Map<String, dynamic> result;
    if (mode == 'driver') {
      final proof = await driverPhoneAuth(auth.app);
      result = await api.post(_exchangeOrigin, '/stopiqExchangeDriverPhone', {
        'scopeKey': _scopeKey,
      }, bearer: await proof.currentUser?.getIdToken(true));
    } else {
      final a = await api.post(
        _erpOrigin,
        '/api/integrations/stopiq/v1/identity/assertions',
        {'scopeKey': _scopeKey},
        bearer: _accessToken,
      );
      result = await api.post(_exchangeOrigin, '/stopiqExchangeErpIdentity', {
        'assertion': a['assertion'],
      });
    }
    if (_loggingOut || generation != _generation) {
      throw StateError('Session was signed out locally.');
    }
    await auth.signInWithCustomToken(result['customToken'] as String);
    final signedInUser = auth.currentUser;
    if (signedInUser != null) {
      await SharedPreferencesAsync().setString(
        'stopiq.cachedAuthUid',
        signedInUser.uid,
      );
    }
    final scope = TenantContext.fromClaims(
      signedInUser!.uid,
      (await signedInUser.getIdTokenResult()).claims ?? {},
    );
    tenantId = scope.tenantId;
    branchId = scope.branchId;
    if (mode == 'driver') {
      await SharedPreferencesAsync().setString(
        'stopiq.driverScope.$tenantId.$branchId',
        _scopeKey!,
      );
    }
  }

  Future<void> sendCode(String phone) async {
    _loggingOut = false;
    mode = 'driver';
    state = const ErpSessionState();
    final proof = await driverPhoneAuth(auth.app);
    await proof.verifyPhoneNumber(
      phoneNumber: phone,
      verificationCompleted: (credential) async {
        if (_loggingOut) return;
        try {
          await proof.signInWithCredential(credential);
          await discover();
        } catch (e) {
          state = ErpSessionState(message: signInError(e));
        }
      },
      verificationFailed: (e) {
        state = ErpSessionState(message: signInError(e));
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
    mode = 'driver';
    await discover();
  }

  Future<void> _signedIn() async {
    final uid = auth.currentUser?.uid;
    if (uid != null) {
      await SharedPreferencesAsync().remove('stopiq.signedOut.$uid');
    }
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 60), (_) => renew());
  }

  Future<void> renew() async {
    if (_loggingOut || _renewing || auth.currentUser == null) return;
    _renewing = true;
    try {
      final token = await auth.currentUser!.getIdTokenResult();
      final claims = token.claims?['transport'] as Map?;
      if (claims == null) return;
      tenantId = claims['tenantId'] as String;
      branchId = claims['branchId'] as String;
      mode = claims['role'] == 'driver' ? 'driver' : 'email';
      _scopeKey ??= await SharedPreferencesAsync().getString(
        'stopiq.driverScope.$tenantId.$branchId',
      );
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
        }, clientType: _clientType);
        _refreshToken = result['refreshToken'] as String;
        _accessToken = result['accessToken'] as String;
      }
      await _exchange();
      state = ErpSessionState(scopes: state.scopes, selected: state.selected);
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
    _loggingOut = true;
    Object? failure;
    try {
      await pauseReads?.call();
    } catch (e) {
      failure = e;
    }
    _generation++;
    timer?.cancel();
    final uid = auth.currentUser?.uid;
    if (uid != null) {
      await SharedPreferencesAsync().setBool('stopiq.signedOut.$uid', true);
      try {
        await api.post(
          _exchangeOrigin,
          '/stopiqRevokeTransportSession',
          {},
          bearer: await auth.currentUser!
              .getIdToken(true)
              .timeout(const Duration(seconds: 8)),
        );
      } catch (e) {
        failure = e;
      }
    }
    try {
      if (_refreshToken != null) {
        await api.post(_erpOrigin, '/auth/logout', {
          'refreshToken': _refreshToken,
        });
      }
    } catch (e) {
      failure ??= e;
    }
    try {
      // Reuse the app and release its credentials. Deleting it leaves cached
      // FlutterFire Auth delegates pointing at a deleted native app.
      await (await driverPhoneAuth(auth.app)).signOut();
    } catch (e) {
      failure ??= e;
    } finally {
      await auth.signOut();
      _refreshToken = null;
      _accessToken = null;
      verificationId = null;
      state = ErpSessionState(
        message: failure == null
            ? null
            : 'Signed out on this device. Server session cleanup could not be confirmed.',
      );
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    api.client.close();
    super.dispose();
  }
}
