import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/handover_pin_widgets.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';

class PinValidationSheet extends ConsumerStatefulWidget {
  const new({
    required this.reservationId,
    required this.listingTitle,
    this.orderCode,
    super.key,
  });

  final String reservationId;
  final String listingTitle;
  final String? orderCode;

  @override
  ConsumerState<PinValidationSheet> createState() => _PinValidationSheetState();
}

class _PinValidationSheetState extends ConsumerState<PinValidationSheet> {
  final _formKey = GlobalKey<FormState>();
  final _pinController = TextEditingController();

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromQr() async {
    final res = await HandoverPinFormSection.pasteQrFromClipboard(
      expectedOrderCode: widget.orderCode,
    );
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (res.ok && res.pin != null) {
      _pinController.text = res.pin!;
      snack.showInfo(res.message);
    } else {
      snack.showError(res.message);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final ok = await ref
        .read(reservationNotifierProvider.notifier)
        .validatePickupPin(
          reservationId: widget.reservationId,
          pin: _pinController.text.trim(),
        );
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess('PIN valid! Bukti digital serah terima diterbitkan.');
      context.safePop();
    } else {
      snack.showError(
        ref.read(reservationNotifierProvider).failure?.message ??
            'Validasi PIN gagal.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(
      reservationNotifierProvider.select((s) => s.isLoading),
    );

    return AppBottomSheetScaffold(
      title: 'Validasi PIN Serah Terima',
      subtitle: widget.orderCode != null
          ? '#${widget.orderCode} • ${widget.listingTitle}'
          : widget.listingTitle,
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: HandoverPinFormSection(
          controller: _pinController,
          fieldLabel: 'Masukkan 6 Digit PIN Pelanggan',
          buttonLabel: 'Verifikasi & Selesaikan',
          isLoading: isLoading,
          inputKey: const Key('pin_validation_input'),
          pasteKey: const Key('pin_validation_paste_qr'),
          submitKey: const Key('pin_validation_submit'),
          onPasteQr: _pasteFromQr,
          onSubmit: _submit,
        ),
      ),
    );
  }
}
