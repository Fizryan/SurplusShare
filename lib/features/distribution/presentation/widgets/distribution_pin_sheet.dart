import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/handover_pin_widgets.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';

enum DistributionPinMode { pickup, delivery, selfPickup }

class DistributionPinSheet extends ConsumerStatefulWidget {
  const new({
    required this.taskId,
    required this.listingTitle,
    required this.counterpartyName,
    required this.mode,
    this.orderCode,
    super.key,
  });

  final String taskId;
  final String listingTitle;
  final String counterpartyName;
  final DistributionPinMode mode;
  final String? orderCode;

  @override
  ConsumerState<DistributionPinSheet> createState() =>
      _DistributionPinSheetState();
}

class _DistributionPinSheetState extends ConsumerState<DistributionPinSheet> {
  final _formKey = GlobalKey<FormState>();
  final _pinController = TextEditingController();

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromQr() async {
    final res = await HandoverPinFormSection.pasteQrFromClipboard(
      controller: _pinController,
      expectedOrderCode: widget.orderCode,
    );
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (res.ok) {
      snack.showInfo(res.message);
    } else {
      snack.showError(res.message);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final notifier = ref.read(distributionNotifierProvider.notifier);
    final pin = _pinController.text.trim();

    final ok = switch (widget.mode) {
      DistributionPinMode.pickup => await notifier.markPickedUp(
        taskId: widget.taskId,
        pin: pin,
      ),
      DistributionPinMode.delivery => await notifier.markDelivered(
        taskId: widget.taskId,
        pin: pin,
      ),
      DistributionPinMode.selfPickup => await notifier.completeSelfPickup(
        taskId: widget.taskId,
        pin: pin,
      ),
    };
    if (!mounted) return;

    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      final successText = switch (widget.mode) {
        DistributionPinMode.pickup =>
          'PIN Pickup valid! Silakan antar paket ke penerima.',
        DistributionPinMode.delivery =>
          'PIN Terima valid! Distribusi selesai diserahkan.',
        DistributionPinMode.selfPickup =>
          'PIN valid! Paket berhasil diambil langsung dari toko.',
      };
      snack.showSuccess(successText);
      Navigator.of(context).pop(true);
    } else {
      snack.showError(
        ref.read(distributionNotifierProvider).failure?.message ??
            'Verifikasi PIN distribusi gagal.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(
      distributionNotifierProvider.select((s) => s.isLoading),
    );
    final title = switch (widget.mode) {
      DistributionPinMode.pickup => 'Verifikasi PIN Pickup Toko',
      DistributionPinMode.delivery => 'Verifikasi PIN Penerima Donasi',
      DistributionPinMode.selfPickup => 'Verifikasi PIN Ambil Sendiri',
    };
    final fieldLabel = switch (widget.mode) {
      DistributionPinMode.pickup ||
      DistributionPinMode.selfPickup => 'Masukkan 6 Digit PIN dari Mitra Toko',
      DistributionPinMode.delivery =>
        'Masukkan 6 Digit PIN dari Panti / Penerima',
    };
    final buttonLabel = switch (widget.mode) {
      DistributionPinMode.pickup => 'Konfirmasi Pickup Paket',
      DistributionPinMode.delivery => 'Selesaikan Pengantaran',
      DistributionPinMode.selfPickup => 'Konfirmasi Ambil di Toko',
    };
    final codePrefix = widget.orderCode != null
        ? '#${widget.orderCode} • '
        : '';

    return AppBottomSheetScaffold(
      title: title,
      subtitle:
          '$codePrefix${widget.listingTitle} • ${widget.counterpartyName}',
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: HandoverPinFormSection(
          controller: _pinController,
          fieldLabel: fieldLabel,
          buttonLabel: buttonLabel,
          isLoading: isLoading,
          inputKey: const Key('distribution_pin_input'),
          pasteKey: const Key('distribution_pin_paste_qr'),
          submitKey: const Key('distribution_pin_submit'),
          onPasteQr: _pasteFromQr,
          onSubmit: _submit,
        ),
      ),
    );
  }
}
