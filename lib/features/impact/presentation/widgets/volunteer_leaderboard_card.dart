import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/shared/widgets/pdf_export_actions_row.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/features/impact/data/remote_leaderboard_repository.dart';
import 'package:surplus_share/features/impact/presentation/provider/impact_provider.dart';

enum _LeaderboardTab { volunteers, partners, consumers }

/// Displays the monthly Leaderboards (Relawan, Mitra, Konsumen) backed by
/// `/api/v1/leaderboards/*` (with demo fallback) and monthly appreciation PDF
/// certificate export controls for Volunteer & Admin.
class VolunteerLeaderboardCard extends ConsumerStatefulWidget {
  const new({
    required this.canExportCertificate,
    required this.volunteerDisplayName,
    super.key,
  });

  final bool canExportCertificate;
  final String volunteerDisplayName;

  @override
  ConsumerState<VolunteerLeaderboardCard> createState() =>
      _VolunteerLeaderboardCardState();
}

class _VolunteerLeaderboardCardState
    extends ConsumerState<VolunteerLeaderboardCard> {
  _LeaderboardTab _tab = _LeaderboardTab.volunteers;

  @override
  Widget build(BuildContext context) {
    final localVolunteers = ref.watch(volunteerLeaderboardProvider);
    final remoteAsync = ref.watch(remoteLeaderboardProvider);
    final remote = remoteAsync.asData?.value;

    final hasRemote = remote != null;
    if (!widget.canExportCertificate &&
        !hasRemote &&
        !remoteAsync.isLoading &&
        localVolunteers.isEmpty) {
      return const SizedBox.shrink();
    }

    final certState = widget.canExportCertificate
        ? ref.watch(volunteerCertificateNotifierProvider)
        : const VolunteerCertificateState();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppSurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Papan Peringkat & Apresiasi',
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const AppStatusChip(
                  label: 'Bulan Ini',
                  icon: Icons.emoji_events_outlined,
                  tone: AppChipTone.primary,
                ),
              ],
            ),
            if (hasRemote) ...[
              const SizedBox(height: AppSpacing.sm),
              SegmentedButton<_LeaderboardTab>(
                key: const Key('leaderboard_tab_selector'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _LeaderboardTab.volunteers,
                    label: Text('Relawan'),
                  ),
                  ButtonSegment(
                    value: _LeaderboardTab.partners,
                    label: Text('Mitra'),
                  ),
                  ButtonSegment(
                    value: _LeaderboardTab.consumers,
                    label: Text('Konsumen'),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (next) {
                  if (next.isNotEmpty) setState(() => _tab = next.first);
                },
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (remoteAsync.isLoading && !hasRemote)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (hasRemote)
              ..._buildRemoteRows(remote, colorScheme, textTheme)
            else if (localVolunteers.isEmpty)
              Text(
                'Belum ada pengantaran selesai bulan ini. Ambil '
                'tugas distribusi untuk naik ke papan peringkat!',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              )
            else
              for (var i = 0; i < localVolunteers.length && i < 5; i++)
                _LeaderboardRow(
                  rank: i + 1,
                  name: localVolunteers[i].volunteerName,
                  metric:
                      '${localVolunteers[i].totalPortions} porsi • '
                      '${localVolunteers[i].co2AvoidedKg} kg CO2e',
                  colorScheme: colorScheme,
                  textTheme: textTheme,
                ),
            if (widget.canExportCertificate) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  FilledButton.tonalIcon(
                    key: const Key('impact_export_volunteer_cert_button'),
                    onPressed: certState.isGenerating
                        ? null
                        : () async {
                            final notifier = ref.read(
                              volunteerCertificateNotifierProvider.notifier,
                            );
                            final bytes = await notifier.exportMyCertificate(
                              volunteerName: widget.volunteerDisplayName,
                            );
                            if (!context.mounted) return;
                            final snack = ref.read(snackbarServiceProvider);
                            final cert = ref.read(
                              volunteerCertificateNotifierProvider,
                            );
                            if (bytes != null) {
                              snack.showSuccess(
                                'Sertifikat relawan PDF siap dibuka.',
                              );
                            } else {
                              snack.showError(
                                cert.errorMessage ??
                                    'Gagal membuat sertifikat.',
                              );
                            }
                          },
                    icon: certState.isGenerating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.workspace_premium_outlined,
                            size: 18,
                          ),
                    label: const Text('Sertifikat Bulanan (PDF)'),
                  ),
                  if (certState.lastSavedPath != null)
                    PdfExportActionsRow(
                      openButtonKey: const Key(
                        'impact_open_volunteer_cert_button',
                      ),
                      shareButtonKey: const Key(
                        'impact_share_volunteer_cert_button',
                      ),
                      onOpen: () async {
                        final opened = await ref
                            .read(volunteerCertificateNotifierProvider.notifier)
                            .openLastCertificate();
                        if (!context.mounted) return;
                        if (!opened) {
                          ref
                              .read(snackbarServiceProvider)
                              .showError(
                                'Tidak dapat membuka file PDF di perangkat.',
                              );
                        }
                      },
                      onShare: () async {
                        final ok = await ref
                            .read(volunteerCertificateNotifierProvider.notifier)
                            .shareLastCertificate();
                        if (!context.mounted) return;
                        if (!ok) {
                          ref
                              .read(snackbarServiceProvider)
                              .showError('Gagal membagikan sertifikat PDF.');
                        }
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildRemoteRows(
    LeaderboardSnapshot snapshot,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    switch (_tab) {
      case _LeaderboardTab.volunteers:
        if (snapshot.volunteers.isEmpty) {
          return [
            Text(
              'Belum ada relawan pada papan peringkat bulan ini.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ];
        }
        return [
          for (final item in snapshot.volunteers.take(5))
            _LeaderboardRow(
              rank: item.rank,
              name: item.name,
              metric: '${item.deliveredItems} porsi diantar',
              colorScheme: colorScheme,
              textTheme: textTheme,
            ),
        ];
      case _LeaderboardTab.partners:
        if (snapshot.partners.isEmpty) {
          return [
            Text(
              'Belum ada mitra pada papan peringkat bulan ini.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ];
        }
        return [
          for (final item in snapshot.partners.take(5))
            _LeaderboardRow(
              rank: item.rank,
              name: item.name,
              metric: '${item.totalItems} porsi (${item.donatedItems} donasi)',
              colorScheme: colorScheme,
              textTheme: textTheme,
            ),
        ];
      case _LeaderboardTab.consumers:
        if (snapshot.consumers.isEmpty) {
          return [
            Text(
              'Belum ada konsumen pada papan peringkat bulan ini.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ];
        }
        return [
          for (final item in snapshot.consumers.take(5))
            _LeaderboardRow(
              rank: item.rank,
              name: item.name,
              metric: '${item.boughtItems} porsi diselamatkan',
              colorScheme: colorScheme,
              textTheme: textTheme,
            ),
        ];
    }
  }
}

class _LeaderboardRow extends StatelessWidget {
  const new({
    required this.rank,
    required this.name,
    required this.metric,
    required this.colorScheme,
    required this.textTheme,
  });

  final int rank;
  final String name;
  final String metric;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final isTop = rank == 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: isTop
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest,
            child: Text(
              '$rank',
              style: textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: isTop
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            metric,
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
