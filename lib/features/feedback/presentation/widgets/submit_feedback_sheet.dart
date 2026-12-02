import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/features/auth/presentation/widgets/auth_submit_button.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';
import 'package:surplus_share/features/feedback/presentation/provider/feedback_provider.dart';

class SubmitFeedbackSheet extends ConsumerStatefulWidget {
  const new({
    required this.targetId,
    required this.orderCode,
    required this.partnerId,
    required this.partnerName,
    required this.itemTitle,
    this.source = ReviewSource.reservation,
    super.key,
  });

  final String targetId;
  final String orderCode;
  final String partnerId;
  final String partnerName;
  final String itemTitle;
  final ReviewSource source;

  @override
  ConsumerState<SubmitFeedbackSheet> createState() =>
      _SubmitFeedbackSheetState();
}

class _SubmitFeedbackSheetState extends ConsumerState<SubmitFeedbackSheet> {
  final _commentController = TextEditingController();
  int _rating = 5;
  bool _isFoodSafe = true;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ok = await ref
        .read(feedbackNotifierProvider.notifier)
        .submit(
          targetId: widget.targetId,
          orderCode: widget.orderCode,
          partnerId: widget.partnerId,
          partnerName: widget.partnerName,
          rating: _rating,
          isFoodSafe: _isFoodSafe,
          source: widget.source,
          comment: _commentController.text,
        );
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess(
        _isFoodSafe
            ? 'Terima kasih atas penilaian Anda!'
            : 'Laporan keamanan pangan tercatat untuk ditinjau.',
      );
      context.safePop(true);
    } else {
      snack.showError(
        ref.read(feedbackNotifierProvider).errorMessage ??
            'Gagal mengirim penilaian.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isSubmitting = ref.watch(
      feedbackNotifierProvider.select((s) => s.isSubmitting),
    );

    return AppBottomSheetScaffold(
      title: 'Rating & Keamanan Pangan',
      subtitle: '#${widget.orderCode} • ${widget.itemTitle}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Kualitas paket dari ${widget.partnerName}',
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var star = 1; star <= 5; star++)
                IconButton(
                  key: Key('feedback_star_$star'),
                  tooltip: '$star bintang',
                  onPressed: isSubmitting
                      ? null
                      : () => setState(() => _rating = star),
                  icon: Icon(
                    star <= _rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 32,
                    color: star <= _rating
                        ? Colors.amber.shade600
                        : colorScheme.outline,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile.adaptive(
            key: const Key('feedback_food_safe_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Makanan higienis & layak konsumsi'),
            subtitle: Text(
              _isFoodSafe
                  ? 'Kemasan baik, tidak basi, sesuai deskripsi.'
                  : 'Matikan jika ditemukan makanan basi/tidak layak.',
              style: textTheme.bodySmall?.copyWith(
                color: _isFoodSafe
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.error,
              ),
            ),
            value: _isFoodSafe,
            onChanged: isSubmitting
                ? null
                : (v) => setState(() => _isFoodSafe = v),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const Key('feedback_comment_input'),
            controller: _commentController,
            enabled: !isSubmitting,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: _isFoodSafe
                  ? 'Catatan Tambahan (Opsional)'
                  : 'Jelaskan Masalah Keamanan Pangan (Wajib)',
              hintText: _isFoodSafe
                  ? 'Mis. Makanan masih hangat dan porsi sangat pas'
                  : 'Mis. Kemasan terbuka atau makanan berbau asam',
              prefixIcon: const Icon(Icons.rate_review_outlined),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AuthSubmitButton(
            key: const Key('feedback_submit_button'),
            label: _isFoodSafe ? 'Kirim Penilaian' : 'Kirim Laporan Keamanan',
            isLoading: isSubmitting,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
