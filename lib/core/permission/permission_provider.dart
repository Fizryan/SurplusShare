import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_policy.dart';

final currentPermissionProvider = Provider<Set<Permission>>((ref) {
  final claims = ref.watch(currentClaimsProvider);
  if (claims == null) {
    return const <Permission>{};
  }

  return PermissionPolicy.resolve(
    role: claims.role,
    kycStatus: claims.kycStatus,
    granted: claims.grantedPermissions,
    revoked: claims.revokedPermissions,
  );
});
