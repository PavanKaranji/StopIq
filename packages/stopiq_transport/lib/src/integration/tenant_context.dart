import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Token-derived scope. guardianOf is a hint; current server snapshots enforce access.
@immutable
class TenantContext {
  final String uid, tenantId, branchId, role;
  final List<String> guardianOf;
  const TenantContext._(
    this.uid,
    this.tenantId,
    this.branchId,
    this.role,
    this.guardianOf,
  );
  factory TenantContext.fromClaims(String uid, Map<String, dynamic> claims) {
    if (claims.containsKey('transport')) {
      final transport = claims['transport'];
      if (transport is! Map) throw StateError('Invalid transport claims');
      claims = Map<String, dynamic>.from(transport);
    }
    final validId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
    final tenant = claims['tenantId'],
        branch = claims['branchId'],
        role = claims['role'];
    final children = claims['guardianOf'] ?? <String>[];
    if (uid.isEmpty ||
        tenant is! String ||
        branch is! String ||
        !validId.hasMatch(tenant) ||
        !validId.hasMatch(branch) ||
        !['transport_admin', 'driver', 'parent'].contains(role) ||
        children is! List ||
        children.any((id) => id is! String || !validId.hasMatch(id))) {
      throw StateError(
        'Your account has no valid transport scope. Contact your administrator.',
      );
    }
    return TenantContext._(
      uid,
      tenant,
      branch,
      role as String,
      List<String>.unmodifiable(children.cast<String>().toSet()),
    );
  }
  String get scopePath => 'tenants/$tenantId/branches/$branchId';
}

/// Hosts can supply their existing token stream without a second Firebase sign-in.
abstract interface class TenantAuthAdapter {
  Stream<TenantContext?> watchContext();
}

class FirebaseTenantAuthAdapter implements TenantAuthAdapter {
  final FirebaseAuth auth;
  final Stream<User?>? userEvents;
  FirebaseTenantAuthAdapter(this.auth, {this.userEvents});
  @override
  Stream<TenantContext?> watchContext() =>
      (userEvents ?? auth.idTokenChanges()).asyncMap((user) async {
        if (user == null) return null;
        return TenantContext.fromClaims(
          user.uid,
          (await user.getIdTokenResult()).claims ?? {},
        );
      });
}
