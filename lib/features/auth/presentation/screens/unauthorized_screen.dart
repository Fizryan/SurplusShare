import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/core/permission/permission_policy.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_brand_logo.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';

class UnauthorizedScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<UnauthorizedScreen> createState() => _UnauthorizedScreenState();
}

class _UnauthorizedScreenState extends ConsumerState<UnauthorizedScreen> {
  bool _isLoggingOut = false;

  Future<void> _handleLogout() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);
    try {
      await ref.read(fcmNotificationServiceProvider).unregisterCurrentToken();
      if (!mounted) return;
      await ref.read(authNotifierProvider.notifier).logout();
    } finally {
      if (mounted) setState(() => _isLoggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final canReturnToFeed = PermissionPolicy.hasAll(
      ref.watch(currentPermissionProvider),
      RouteEnum.feed.requiredPermission,
    );

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppBrandLogo(size: 48),
                  const SizedBox(height: AppSpacing.lg),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: AppRadius.circular(AppRadius.lg),
                    ),
                    child: Icon(
                      Icons.lock_person_outlined,
                      color: colorScheme.onErrorContainer,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Akses Dilarang',
                    style: textTheme.titleLarge?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Akun Anda tidak memiliki izin untuk membuka halaman ini.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  if (canReturnToFeed) ...[
                    FilledButton.icon(
                      key: const Key('unauthorized_back_to_feed_button'),
                      onPressed: _isLoggingOut
                          ? null
                          : () => context.go(RouteEnum.feed.path),
                      icon: const Icon(Icons.home_outlined, size: 18),
                      label: const Text('Kembali ke Beranda'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  OutlinedButton(
                    onPressed: _isLoggingOut ? null : _handleLogout,
                    child: const Text('Keluar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
