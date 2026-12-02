import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';

/// Shows the SSOT dialog for setting or updating the partner store's Halal MUI
/// certificate code once per store.
Future<bool?> showStoreHalalCertificateDialog(
  BuildContext context, {
  String? currentCode,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _StoreHalalCertificateDialog(currentCode: currentCode),
  );
}

class _StoreHalalCertificateDialog extends ConsumerStatefulWidget {
  const new({this.currentCode});

  final String? currentCode;

  @override
  ConsumerState<_StoreHalalCertificateDialog> createState() =>
      _StoreHalalCertificateDialogState();
}

class _StoreHalalCertificateDialogState
    extends ConsumerState<_StoreHalalCertificateDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;
  String? _serverError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentCode ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (_serverError != null) {
      setState(() => _serverError = null);
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);
    final err = await ref
        .read(partnerHalalCertificateProvider.notifier)
        .saveCode(_controller.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isSaving = false;
        _serverError = err;
      });
      return;
    }
    context.safePop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sertifikasi Halal MUI Toko'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Cukup dipasang 1x untuk toko Anda. Kode akan otomatis '
              'terlampir setiap kali mengunggah stok berstatus Halal MUI.',
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('store_halal_cert_dialog_field'),
              controller: _controller,
              enabled: !_isSaving,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) {
                if (_serverError != null) {
                  setState(() => _serverError = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Kode Sertifikasi Halal MUI *',
                hintText: 'Contoh: ID31110000123450123',
                errorText: _serverError,
              ),
              validator: FoodSafetyDeclaration.validateHalalCertificateCode,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => context.safePop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('store_halal_cert_dialog_save'),
          onPressed: _isSaving ? null : _save,
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
