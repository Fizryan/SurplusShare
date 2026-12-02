import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';

/// Step 1 of KYC submission: lets the user choose which role they are applying
/// for before opening the dedicated role-specific KYC form.
class SelectKycRoleSheet extends StatelessWidget {
  const new({super.key});

  static const _options = <_KycRoleOption>[
    _KycRoleOption(
      role: AppRole.verifiedRecipient,
      icon: Icons.volunteer_activism_outlined,
      description:
          'Panti asuhan atau yayasan sosial penerima donasi makanan surplus.',
      tileKey: Key('kyc_role_option_verifiedRecipient'),
    ),
    _KycRoleOption(
      role: AppRole.donorPartner,
      icon: Icons.storefront_outlined,
      description:
          'Restoran, toko roti, hotel, atau UMKM penyedia makanan surplus.',
      tileKey: Key('kyc_role_option_donorPartner'),
    ),
    _KycRoleOption(
      role: AppRole.volunteer,
      icon: Icons.local_shipping_outlined,
      description:
          'Relawan atau komunitas yang menjemput dan menyalurkan donasi.',
      tileKey: Key('kyc_role_option_volunteer'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return AppBottomSheetScaffold(
      title: 'Pilih Peran Verifikasi',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Pilih peran yang ingin Anda ajukan. Formulir dan dokumen '
            'verifikasi akan disesuaikan dengan peran tersebut.',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < _options.length; i++) ...[
            _KycRoleOptionCard(
              option: _options[i],
              onTap: () => context.safePop(_options[i].role),
            ),
            if (i < _options.length - 1) const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

class _KycRoleOption {
  const new({
    required this.role,
    required this.icon,
    required this.description,
    required this.tileKey,
  });

  final AppRole role;
  final IconData icon;
  final String description;
  final Key tileKey;
}

class _KycRoleOptionCard extends StatelessWidget {
  const new({required this.option, required this.onTap});

  final _KycRoleOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: AppRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: option.tileKey,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: AppRadius.circular(AppRadius.md),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: AppRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  option.icon,
                  color: colorScheme.onPrimaryContainer,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppFormatters.roleLabel(option.role),
                      style: textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      option.description,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
