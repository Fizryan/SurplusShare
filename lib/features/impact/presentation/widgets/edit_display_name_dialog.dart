import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';

/// Single source of truth for the 1x account setup checklist progress displayed
/// on both the Impact profile screen and Account Setup screen.
({int completed, int total}) computeAccountSetupProgress({
  required KycStatus effectiveKycStatus,
  required bool canPinFixedLocation,
  required bool hasPinnedLocation,
  required bool isPartner,
  required String? storeHalalCode,
}) {
  final total = 1 + (canPinFixedLocation ? 1 : 0) + (isPartner ? 1 : 0);
  final completed =
      (effectiveKycStatus == KycStatus.approved ? 1 : 0) +
      (canPinFixedLocation && hasPinnedLocation ? 1 : 0) +
      (isPartner && storeHalalCode != null && storeHalalCode.isNotEmpty
          ? 1
          : 0);
  return (completed: completed, total: total);
}

/// Shared dialog + state/snackbar handler for editing a user's display name.
Future<void> showEditDisplayNameDialog(
  BuildContext context,
  WidgetRef ref, {
  required String currentName,
  required bool hasCustomName,
  Key inputKey = const Key('profile_name_input'),
  Key confirmKey = const Key('profile_name_save_button'),
}) async {
  const resetSentinel = '__RESET_TO_GOOGLE_NAME__';
  final result = await showDialog<String>(
    context: context,
    builder: (_) => _EditDisplayNameDialog(
      initialValue: currentName,
      showResetToGoogle: hasCustomName,
      resetSentinel: resetSentinel,
      inputKey: inputKey,
      confirmKey: confirmKey,
    ),
  );
  if (!context.mounted || result == null) return;

  final notifier = ref.read(customDisplayNameProvider.notifier);
  final snack = ref.read(snackbarServiceProvider);
  if (result == resetSentinel) {
    await notifier.resetToGoogleName();
    if (!context.mounted) return;
    snack.showInfo('Nama dikembalikan ke nama akun Google.');
    return;
  }

  final error = await notifier.updateName(result);
  if (!context.mounted) return;
  if (error != null) {
    snack.showError(error);
  } else {
    snack.showSuccess('Nama tampilan berhasil diperbarui.');
  }
}

class _EditDisplayNameDialog extends StatefulWidget {
  const new({
    required this.initialValue,
    required this.showResetToGoogle,
    required this.resetSentinel,
    required this.inputKey,
    required this.confirmKey,
  });

  final String initialValue;
  final bool showResetToGoogle;
  final String resetSentinel;
  final Key inputKey;
  final Key confirmKey;

  @override
  State<_EditDisplayNameDialog> createState() => _EditDisplayNameDialogState();
}

class _EditDisplayNameDialogState extends State<_EditDisplayNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ubah Nama Tampilan'),
      content: TextField(
        key: widget.inputKey,
        controller: _controller,
        maxLength: CustomDisplayNameNotifier.maxLength,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Nama Tampilan',
          hintText: 'Masukkan nama tampilan Anda',
        ),
      ),
      actions: [
        if (widget.showResetToGoogle)
          TextButton(
            onPressed: () => context.safePop(widget.resetSentinel),
            child: const Text('Pakai Nama Google'),
          ),
        TextButton(
          onPressed: () => context.safePop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: widget.confirmKey,
          onPressed: () => context.safePop(_controller.text.trim()),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
