import 'package:surplus_share/core/permission/permission.dart';

enum GroupCategory {
  auth(name: 'Auth'),
  shell(name: 'Shell');

  new({required this.name});

  final String name;
}

enum RouteEnum {
  login(
    path: '/login',
    name: 'Login',
    group: GroupCategory.auth,
    requiredAuth: false,
  ),
  unauthorized(
    path: '/unauthorized',
    name: 'Akses Dilarang',
    group: GroupCategory.auth,
  ),

  feed(
    path: '/feed',
    name: 'Beranda',
    group: GroupCategory.shell,
    requiredPermission: {Permission.browseDiscountListings},
  ),
  explore(
    path: '/explore',
    name: 'Sekitar',
    group: GroupCategory.shell,
    requiredPermission: {Permission.browseDiscountListings},
  ),
  reservations(
    path: '/reservations',
    name: 'Reservasi',
    group: GroupCategory.shell,
  ),
  xenditCheckout(
    path: '/payments/checkout',
    name: 'Pembayaran',
    group: GroupCategory.shell,
  ),
  debugLogs(
    path: '/admin/debug-logs',
    name: 'Debug Logs',
    group: GroupCategory.shell,
    requiredPermission: {Permission.manageUserRoles},
  ),
  adminKycQueue(
    path: '/admin/kyc-queue',
    name: 'Antrean Verifikasi',
    group: GroupCategory.shell,
    requiredPermission: {Permission.reviewKyc},
  ),
  accountSetup(
    path: '/account/setup',
    name: 'Pengaturan Toko & Verifikasi',
    group: GroupCategory.shell,
  ),
  impact(path: '/impact', name: 'Dampak', group: GroupCategory.shell);

  new({
    required this.path,
    required this.name,
    required this.group,
    this.requiredAuth = true,
    this.requiredPermission = const <Permission>{},
  });

  final String path;
  final String name;
  final GroupCategory group;
  final bool requiredAuth;
  final Set<Permission> requiredPermission;
}
