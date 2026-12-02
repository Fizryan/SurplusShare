import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/auth/presentation/widgets/auth_submit_button.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/listing_template.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/domain/models/update_listing_input.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_photo_view.dart';
import 'package:surplus_share/features/location/domain/models/pinned_location.dart';
import 'package:surplus_share/features/location/presentation/provider/pinned_location_provider.dart';
import 'package:uuid/uuid.dart';

class CreateListingSheet extends ConsumerStatefulWidget {
  const new({this.existingListing, super.key});

  final SurplusListing? existingListing;

  @override
  ConsumerState<CreateListingSheet> createState() => _CreateListingSheetState();
}

class _CreateListingSheetState extends ConsumerState<CreateListingSheet> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final _origPriceController = TextEditingController(text: '50000');
  final _discPriceController = TextEditingController(text: '25000');
  final _qtyController = TextEditingController(text: '5');
  final _volunteerPortionsController = TextEditingController(text: '0');

  ListingChannel _channel = ListingChannel.discount;
  DiscountFormat _format = DiscountFormat.flashSale;
  HalalStatus _halalStatus = HalalStatus.halalCertified;
  FoodCategory _category = FoodCategory.readyToEat;
  final Set<FoodAllergen> _allergens = {};
  int _pickupDurationMinutes = 120;
  int _safeHoursAfterPickup = 4;
  bool _allocateToVolunteer = false;
  bool _hygieneConfirmed = true;
  bool _showHygieneError = false;
  bool _showPhotoError = false;
  bool _showHalalCertError = false;
  bool _isUploadingPhoto = false;
  bool _isSubmitting = false;
  String? _imageUrl;
  String? _imageKey;
  String? _selectedRecipientId;

  bool get _isEditMode => widget.existingListing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingListing;
    if (existing != null) {
      _titleController.text = existing.title;
      _descController.text = existing.description;
      _origPriceController.text = existing.originalPrice > 0
          ? '${existing.originalPrice}'
          : '50000';
      _discPriceController.text = existing.discountedPrice > 0
          ? '${existing.discountedPrice}'
          : '25000';
      _qtyController.text = '${existing.remainingQuantity}';
      _channel = existing.channel;
      _imageUrl = existing.imageUrl;
      _imageKey = existing.imageKey;
      if (existing.discountFormat != null) {
        _format = existing.discountFormat!;
      }
      final safety = existing.foodSafety;
      if (safety != null) {
        _halalStatus = safety.halalStatus;
        _category = safety.category;
        _allergens.addAll(safety.allergens);
        final safeDiff = safety.safeUntil
            .difference(existing.pickupWindow.end)
            .inHours;
        if (safeDiff >= 1 && safeDiff <= 12) {
          _safeHoursAfterPickup = safeDiff;
        }
      }
      final durationMinutes = existing.pickupWindow.end
          .difference(existing.pickupWindow.start)
          .inMinutes
          .clamp(15, 24 * 60);
      _pickupDurationMinutes = durationMinutes;
    }
    unawaited(
      Future.microtask(() async {
        if (!mounted) return;
        final notifier = ref.read(pinnedLocationNotifierProvider.notifier);
        final state = ref.read(pinnedLocationNotifierProvider);
        if (state.myLocation == null) await notifier.loadMyLocation();
        if (!mounted) return;
        if (state.verifiedRecipients.isEmpty) {
          await notifier.loadVerifiedRecipients();
        }
      }),
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    _origPriceController.dispose();
    _discPriceController.dispose();
    _qtyController.dispose();
    _volunteerPortionsController.dispose();
    super.dispose();
  }

  Future<void> _openAccountSetup() async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await context.push(RouteEnum.accountSetup.path);
      if (mounted) {
        setState(() => _showHalalCertError = false);
      }
    }
  }

  String? _validateOriginalPrice(String? raw) {
    if (_channel == ListingChannel.donation) return null;
    final price = int.tryParse(raw?.trim() ?? '');
    if (price == null || price <= CreateListingInput.minDiscountedPrice) {
      return 'Harus > Rp 2.000';
    }
    if (price > 10000000) {
      return 'Maks. Rp 10 jt';
    }
    return null;
  }

  String? _validateDiscountPrice(String? raw) {
    if (_channel != ListingChannel.discount) return null;
    final disc = int.tryParse(raw?.trim() ?? '');
    if (disc == null || disc < CreateListingInput.minDiscountedPrice) {
      return 'Min. Rp 2.000';
    }
    final orig = int.tryParse(_origPriceController.text.trim()) ?? 0;
    if (orig > 0 && disc >= orig) {
      return 'Harus < harga asli';
    }
    if (orig > 0) {
      final pct = SurplusListing.calculateDiscountPercent(
        originalPrice: orig,
        discountedPrice: disc,
      );
      if (pct < CreateListingInput.minDiscountPercent ||
          pct > CreateListingInput.maxDiscountPercent) {
        return 'Diskon wajib '
            '${CreateListingInput.minDiscountPercent}%–'
            '${CreateListingInput.maxDiscountPercent}%';
      }
    }
    return null;
  }

  String? _validateVolunteerPortions(String? raw) {
    if (!_allocateToVolunteer) return null;
    final v = int.tryParse(raw?.trim() ?? '');
    if (v == null || v <= 0) return 'Min. 1';
    final total = int.tryParse(_qtyController.text.trim()) ?? 0;
    if (total > 0 && v > total) {
      return 'Maks. $total porsi';
    }
    return null;
  }

  PinnedLocation? _resolveRecipient(List<PinnedLocation> recipients) {
    if (recipients.isEmpty) return null;
    for (final r in recipients) {
      if (r.ownerId == _selectedRecipientId) return r;
    }
    return recipients.first;
  }

  Future<void> _pickPhoto({required bool fromCamera}) async {
    if (_isUploadingPhoto || _isSubmitting) return;
    setState(() => _isUploadingPhoto = true);
    try {
      final result = await ref
          .read(listingPhotoServiceProvider)
          .pickAndUpload(fromCamera: fromCamera);
      if (!mounted) return;
      result.fold(
        (failure) =>
            ref.read(snackbarServiceProvider).showError(failure.message),
        (uploaded) {
          if (uploaded != null) {
            setState(() {
              _imageUrl = uploaded.previewPathOrUrl;
              _imageKey = uploaded.imageKey;
              _showPhotoError = false;
            });
          }
        },
      );
    } finally {
      if (mounted) {
        setState(() => _isUploadingPhoto = false);
      }
    }
  }

  void _applyTemplate(ListingTemplate tpl) {
    setState(() {
      _titleController.text = tpl.title;
      _descController.text = tpl.description;
      _channel = tpl.channel;
      if (tpl.discountFormat != null) _format = tpl.discountFormat!;
      if (tpl.originalPrice > 0) {
        _origPriceController.text = '${tpl.originalPrice}';
      }
      if (tpl.discountedPrice > 0) {
        _discPriceController.text = '${tpl.discountedPrice}';
      }
      _qtyController.text = '${tpl.defaultQuantity}';
      _pickupDurationMinutes = (tpl.pickupDurationHours.clamp(1, 24)) * 60;
      _halalStatus = tpl.halalStatus;
      _category = tpl.category;
      _allergens.clear();
      _imageUrl = tpl.imageUrl;
      _imageKey = tpl.imageKey;
      if (tpl.imageUrl != null && tpl.imageUrl!.trim().isNotEmpty) {
        _showPhotoError = false;
      }
    });
  }

  Future<void> _saveCurrentAsTemplate() async {
    final title = _titleController.text.trim();
    final desc = _descController.text.trim();
    if (title.length < 3 || desc.length < 5) {
      ref
          .read(snackbarServiceProvider)
          .showError('Isi nama paket & deskripsi terlebih dahulu.');
      return;
    }
    final tpl = ListingTemplate(
      id: const Uuid().v4(),
      title: title,
      description: desc,
      channel: _channel,
      discountFormat: _channel == ListingChannel.discount ? _format : null,
      originalPrice: _channel == ListingChannel.donation
          ? 0
          : (int.tryParse(_origPriceController.text.trim()) ?? 0),
      discountedPrice: _channel == ListingChannel.donation
          ? 0
          : (int.tryParse(_discPriceController.text.trim()) ?? 0),
      defaultQuantity: int.tryParse(_qtyController.text.trim()) ?? 5,
      pickupDurationHours: (_pickupDurationMinutes / 60).ceil().clamp(1, 24),
      halalStatus: _halalStatus,
      category: _category,
      imageUrl: _imageUrl,
      imageKey: _imageKey,
    );
    final error = await ref
        .read(listingTemplatesProvider.notifier)
        .saveTemplate(tpl);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (error != null) {
      snack.showError(error);
    } else {
      snack.showSuccess('Template "$title" tersimpan untuk unggah cepat!');
    }
  }

  ({DateTime start, DateTime end}) _resolvePickupWindow(DateTime nowUtc) {
    if (_isEditMode) {
      final existingStart = widget.existingListing!.pickupWindow.start.toUtc();
      final candidateEnd = existingStart.add(
        Duration(minutes: _pickupDurationMinutes),
      );
      if (candidateEnd.isAfter(nowUtc)) {
        return (start: existingStart, end: candidateEnd);
      }
    }
    final start = nowUtc.add(const Duration(minutes: 15));
    return (
      start: start,
      end: start.add(Duration(minutes: _pickupDurationMinutes)),
    );
  }

  void _applyDiscountPreset(int percentOff) {
    final orig = int.tryParse(_origPriceController.text.trim()) ?? 0;
    if (orig <= CreateListingInput.minDiscountedPrice) return;
    final raw = orig * (100 - percentOff) / 100;
    final maxDisc = orig - 100;
    final minDisc = maxDisc >= CreateListingInput.minDiscountedPrice
        ? CreateListingInput.minDiscountedPrice
        : 500;
    final rounded = ((raw / 500).round() * 500).clamp(minDisc, maxDisc);
    setState(() {
      _discPriceController.text = '$rounded';
    });
    unawaited(HapticFeedback.selectionClick());
  }

  String? _discountPreviewLabel() {
    final orig = int.tryParse(_origPriceController.text.trim()) ?? 0;
    final disc = int.tryParse(_discPriceController.text.trim()) ?? 0;
    if (orig <= 0 || disc <= 0 || disc >= orig) return null;
    final savings = orig - disc;
    final pct = SurplusListing.calculateDiscountPercent(
      originalPrice: orig,
      discountedPrice: disc,
    );
    return 'Diskon $pct% • Hemat ${AppFormatters.formatRupiah(savings)}/porsi';
  }

  String _formatDurationLabel(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours > 0 && mins > 0) return '$hours jam $mins mnt';
    if (hours > 0) return '$hours jam';
    return '$mins mnt';
  }

  String? _validateQuantity(String? value) {
    final qty = int.tryParse(value?.trim() ?? '') ?? 0;
    if (qty <= 0) return 'Min. 1';
    if (qty > 500) return 'Maks. 500';
    return null;
  }

  String? _resolveHalalCertificateCode(String? storeCertCode) {
    final existingCode = widget
        .existingListing
        ?.foodSafety
        ?.halalCertificateCode
        ?.trim();
    if (_isEditMode && existingCode != null && existingCode.isNotEmpty) {
      return existingCode;
    }
    return storeCertCode ?? existingCode;
  }

  Future<void> _pickCustomEndTime() async {
    final nowUtc = ref.read(clockProvider)().toUtc();
    final anchorUtc = _isEditMode
        ? widget.existingListing!.pickupWindow.start.toUtc()
        : nowUtc.add(const Duration(minutes: 15));
    final startWib = AppFormatters.toWib(anchorUtc);
    final currentEndWib = startWib.add(
      Duration(minutes: _pickupDurationMinutes),
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: currentEndWib.hour,
        minute: currentEndWib.minute,
      ),
      helpText: 'Pilih Waktu Berakhir Stok (WIB)',
    );
    if (picked == null || !mounted) return;
    var candidate = DateTime.utc(
      startWib.year,
      startWib.month,
      startWib.day,
      picked.hour,
      picked.minute,
    );
    if (!candidate.isAfter(startWib)) {
      candidate = candidate.add(const Duration(days: 1));
    }
    final diffMinutes = candidate
        .difference(startWib)
        .inMinutes
        .clamp(15, 24 * 60);
    setState(() => _pickupDurationMinutes = diffMinutes);
  }

  Future<void> _submit() async {
    if (_isSubmitting || _isUploadingPhoto) return;
    final validForm = _formKey.currentState?.validate() ?? false;
    final hasPhoto = _imageUrl != null && _imageUrl!.trim().isNotEmpty;
    final storeHalalCode = _resolveHalalCertificateCode(
      ref.read(partnerHalalCertificateProvider),
    );
    final missingHalalCert =
        _halalStatus == HalalStatus.halalCertified &&
        (storeHalalCode == null || storeHalalCode.isEmpty);
    if (!hasPhoto) {
      setState(() => _showPhotoError = true);
    }
    if (missingHalalCert) {
      setState(() => _showHalalCertError = true);
    }
    if (!_hygieneConfirmed) {
      setState(() => _showHygieneError = true);
    }
    if (!hasPhoto || missingHalalCert || !_hygieneConfirmed || !validForm) {
      return;
    }

    final snack = ref.read(snackbarServiceProvider);
    final claims = ref.read(currentClaimsProvider);
    final partnerId = claims?.subject;
    if (partnerId == null || partnerId.trim().isEmpty) {
      snack.showError('Sesi mitra tidak valid. Silakan masuk kembali.');
      return;
    }

    final pinnedState = ref.read(pinnedLocationNotifierProvider);
    final storeLocation = pinnedState.myLocation;
    if (!_isEditMode && storeLocation == null) {
      snack.showError(
        'Titik lokasi toko wajib diatur terlebih dahulu di Pengaturan Awal.',
      );
      return;
    }

    final qty = int.tryParse(_qtyController.text.trim()) ?? 0;
    final volunteerPortions = _allocateToVolunteer
        ? (int.tryParse(_volunteerPortionsController.text.trim()) ?? 0)
        : 0;
    final recipient = _resolveRecipient(pinnedState.verifiedRecipients);
    if (!_isEditMode && volunteerPortions > 0 && recipient == null) {
      snack.showError(
        'Pilih panti / penerima terverifikasi tujuan untuk porsi relawan.',
      );
      return;
    }

    final now = ref.read(clockProvider)().toUtc();
    final window = _resolvePickupWindow(now);
    final pickupStart = window.start;
    final pickupEnd = window.end;
    final origPrice = _channel == ListingChannel.donation
        ? 0
        : (int.tryParse(_origPriceController.text.trim()) ?? 0);
    final discPrice = _channel == ListingChannel.donation
        ? 0
        : (int.tryParse(_discPriceController.text.trim()) ?? 0);

    final safety = FoodSafetyDeclaration(
      halalStatus: _halalStatus,
      halalCertificateCode: _halalStatus == HalalStatus.halalCertified
          ? storeHalalCode
          : null,
      category: _category,
      allergens: Set<FoodAllergen>.unmodifiable(_allergens),
      safeUntil: pickupEnd.add(Duration(hours: _safeHoursAfterPickup)),
      hygieneConfirmed: _hygieneConfirmed,
      storageNote: widget.existingListing?.foodSafety?.storageNote,
    );

    setState(() => _isSubmitting = true);
    try {
      if (_isEditMode) {
        final ok = await ref
            .read(listingNotifierProvider.notifier)
            .updateListing(
              listingId: widget.existingListing!.id,
              input: UpdateListingInput(
                title: _titleController.text.trim(),
                description: _descController.text.trim(),
                channel: _channel,
                discountFormat: _channel == ListingChannel.discount
                    ? _format
                    : null,
                originalPrice: origPrice,
                discountedPrice: discPrice,
                remainingQuantity: qty,
                pickupStart: pickupStart,
                pickupEnd: pickupEnd,
                imageKey: _imageKey,
                imageUrl: _imageUrl,
                foodSafety: safety,
              ),
            );
        if (!mounted) return;
        if (!ok) {
          snack.showError(
            ref.read(listingNotifierProvider).failure?.message ??
                'Gagal memperbarui stok.',
          );
          return;
        }
        await ref.read(listingNotifierProvider.notifier).loadListings();
        if (!mounted) return;
        snack.showSuccess(
          'Stok diperbarui. Reservasi yang sudah masuk tetap berlaku.',
        );
        context.safePop(true);
        return;
      }

      if (storeLocation == null) return;

      final input = CreateListingInput(
        partnerId: partnerId,
        partnerName: storeLocation.placeName,
        title: _titleController.text.trim(),
        description: _descController.text.trim(),
        channel: _channel,
        discountFormat: _channel == ListingChannel.discount ? _format : null,
        originalPrice: origPrice,
        discountedPrice: discPrice,
        quantity: qty,
        volunteerAllocatedPortions: volunteerPortions,
        pickupStart: pickupStart,
        pickupEnd: pickupEnd,
        location: storeLocation.point,
        address: storeLocation.address,
        imageKey: _imageKey,
        imageUrl: _imageUrl,
        foodSafety: safety,
      );

      final createdListing = await ref
          .read(listingNotifierProvider.notifier)
          .createListing(input);
      if (!mounted) return;
      if (createdListing == null) {
        final msg =
            ref.read(listingNotifierProvider).failure?.message ??
            'Gagal mengunggah stok.';
        snack.showError(msg);
        return;
      }

      var distributionOk = true;
      if (volunteerPortions > 0 && recipient != null) {
        distributionOk = await ref
            .read(distributionNotifierProvider.notifier)
            .createTask(
              CreateDistributionInput(
                listingId: createdListing.id,
                listingTitle: createdListing.title,
                partnerId: partnerId,
                partnerName: storeLocation.placeName,
                storeAddress: storeLocation.address,
                storeLocation: storeLocation.point,
                recipientId: recipient.ownerId,
                recipientName: recipient.placeName,
                recipientAddress: recipient.address,
                recipientLocation: recipient.point,
                portions: volunteerPortions,
              ),
            );
        if (!mounted) return;
      }

      await ref.read(listingNotifierProvider.notifier).loadListings();
      if (!mounted) return;
      if (volunteerPortions > 0) {
        await ref.read(distributionNotifierProvider.notifier).loadTasks();
        if (!mounted) return;
      }

      if (volunteerPortions > 0 && !distributionOk) {
        snack.showInfo(
          'Stok berhasil diunggah, namun tugas relawan gagal dibuat. '
          'Anda dapat mengalokasikannya kembali dari Beranda.',
        );
      } else {
        snack.showSuccess(
          volunteerPortions > 0
              ? 'Stok diunggah & $volunteerPortions porsi dikirim ke relawan.'
              : 'Stok berhasil diunggah.',
        );
      }
      context.safePop(true);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isLoading =
        _isSubmitting ||
        ref.watch(listingNotifierProvider.select((s) => s.isLoading)) ||
        ref.watch(distributionNotifierProvider.select((s) => s.isLoading));
    final storeLocation = ref.watch(
      pinnedLocationNotifierProvider.select((s) => s.myLocation),
    );
    final recipients = ref.watch(
      pinnedLocationNotifierProvider.select((s) => s.verifiedRecipients),
    );
    final templates = ref.watch(listingTemplatesProvider);
    final storeHalalCode = _resolveHalalCertificateCode(
      ref.watch(partnerHalalCertificateProvider),
    );
    final missingHalalCert =
        _halalStatus == HalalStatus.halalCertified &&
        (storeHalalCode == null || storeHalalCode.isEmpty);
    final selectedRecipient = _resolveRecipient(recipients);

    return AppBottomSheetScaffold(
      title: _isEditMode
          ? 'Edit Stok Makanan Surplus'
          : 'Unggah Stok Makanan Surplus',
      subtitle: _isEditMode
          ? 'Reservasi yang sudah masuk tetap berlaku pada data sebelumnya.'
          : null,
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_isEditMode && storeLocation == null) ...[
              _MissingSetupBanner(
                key: const Key('create_listing_missing_location_banner'),
                icon: Icons.location_off_outlined,
                message:
                    'Titik lokasi toko belum diatur. Atur sekali di '
                    'Pengaturan Awal sebelum mengunggah stok.',
                actionKey: const Key('create_listing_pin_store_button'),
                actionLabel: 'Atur Sekarang',
                onAction: isLoading ? null : _openAccountSetup,
                isError: true,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            _FormSectionCard(
              icon: Icons.inventory_2_outlined,
              title: '1. Foto & Detail Paket',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_isEditMode && templates.isNotEmpty) ...[
                    const _SubLabel('Template Rutin'),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final tpl in templates)
                          InputChip(
                            label: Text(tpl.title),
                            avatar: const Icon(Icons.bolt_rounded, size: 16),
                            onPressed: isLoading
                                ? null
                                : () => _applyTemplate(tpl),
                            onDeleted: isLoading
                                ? null
                                : () async {
                                    final err = await ref
                                        .read(listingTemplatesProvider.notifier)
                                        .deleteTemplate(tpl.id);
                                    if (!mounted || err == null) return;
                                    ref
                                        .read(snackbarServiceProvider)
                                        .showError(err);
                                  },
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  const _SubLabel('Foto Produk *'),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      if (_imageUrl != null && _imageUrl!.isNotEmpty)
                        ListingPhotoView(
                          imageUrl: _imageUrl!,
                          width: 64,
                          height: 64,
                        )
                      else
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: AppRadius.circular(AppRadius.md),
                            border: _showPhotoError
                                ? Border.all(
                                    color: colorScheme.error,
                                    width: 1.5,
                                  )
                                : null,
                          ),
                          child: _isUploadingPhoto
                              ? const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : Icon(
                                  Icons.add_a_photo_outlined,
                                  color: _showPhotoError
                                      ? colorScheme.error
                                      : colorScheme.onSurfaceVariant,
                                ),
                        ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('create_listing_photo_gallery'),
                              onPressed: isLoading || _isUploadingPhoto
                                  ? null
                                  : () => _pickPhoto(fromCamera: false),
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 16,
                              ),
                              label: const Text('Galeri'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('create_listing_photo_camera'),
                              onPressed: isLoading || _isUploadingPhoto
                                  ? null
                                  : () => _pickPhoto(fromCamera: true),
                              icon: const Icon(
                                Icons.photo_camera_outlined,
                                size: 16,
                              ),
                              label: const Text('Kamera'),
                            ),
                            if (_imageUrl != null && _imageUrl!.isNotEmpty)
                              TextButton.icon(
                                key: const Key('create_listing_photo_remove'),
                                onPressed: isLoading || _isUploadingPhoto
                                    ? null
                                    : () => setState(() {
                                        _imageUrl = null;
                                        _imageKey = null;
                                      }),
                                icon: const Icon(Icons.close_rounded, size: 16),
                                label: const Text('Hapus'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_showPhotoError &&
                      (_imageUrl == null || _imageUrl!.isEmpty))
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        'Foto produk wajib diunggah sebelum publikasi.',
                        key: const Key('create_listing_photo_error'),
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  const _SubLabel('Saluran Stok'),
                  const SizedBox(height: AppSpacing.xs),
                  SegmentedButton<ListingChannel>(
                    key: const Key('create_listing_channel_selector'),
                    segments: const [
                      ButtonSegment(
                        value: ListingChannel.discount,
                        label: Text('Mode Diskon'),
                        icon: Icon(Icons.local_offer_outlined),
                      ),
                      ButtonSegment(
                        value: ListingChannel.donation,
                        label: Text('Donasi Gratis'),
                        icon: Icon(Icons.volunteer_activism_outlined),
                      ),
                    ],
                    selected: {_channel},
                    onSelectionChanged: _isEditMode || isLoading
                        ? null
                        : (s) => setState(() => _channel = s.first),
                  ),
                  if (_isEditMode)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        'Saluran tidak dapat diubah saat edit. Gunakan opsi '
                        'Konversi ke Donasi pada kartu listing.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: const Key('create_listing_title'),
                    controller: _titleController,
                    enabled: !isLoading,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Nama Paket Makanan',
                      hintText: 'Mis. Paket Nasi Campur Sore',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return 'Nama paket wajib diisi.';
                      if (text.length < 3) return 'Minimal 3 karakter.';
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    key: const Key('create_listing_desc'),
                    controller: _descController,
                    enabled: !isLoading,
                    maxLength: 300,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Deskripsi Singkat',
                      hintText: 'Kondisi segar, dikemas rapi',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return 'Deskripsi wajib diisi.';
                      if (text.length < 5) return 'Minimal 5 karakter.';
                      return null;
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _FormSectionCard(
              icon: Icons.sell_outlined,
              title: '2. Harga & Stok',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_channel == ListingChannel.discount) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const Key('create_listing_orig_price'),
                            controller: _origPriceController,
                            enabled: !isLoading,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Harga Asli (Rp)',
                            ),
                            onChanged: (_) => setState(() {}),
                            validator: _validateOriginalPrice,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextFormField(
                            key: const Key('create_listing_disc_price'),
                            controller: _discPriceController,
                            enabled: !isLoading,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Harga Diskon (Rp)',
                            ),
                            onChanged: (_) => setState(() {}),
                            validator: _validateDiscountPrice,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final pct in const [30, 50, 70])
                          ActionChip(
                            key: Key('create_listing_discount_preset_$pct'),
                            label: Text('-$pct%'),
                            visualDensity: VisualDensity.compact,
                            onPressed: isLoading
                                ? null
                                : () => _applyDiscountPreset(pct),
                          ),
                      ],
                    ),
                    if (_discountPreviewLabel() case final preview?) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        preview,
                        style: textTheme.labelMedium?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      key: const Key('create_listing_qty'),
                      controller: _qtyController,
                      enabled: !isLoading,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Jumlah Porsi Tersedia',
                      ),
                      validator: _validateQuantity,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const _SubLabel('Format Penjualan'),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        ChoiceChip(
                          label: const Text('Flash Sale (10–99%)'),
                          selected: _format == DiscountFormat.flashSale,
                          onSelected: isLoading
                              ? null
                              : (_) => setState(
                                  () => _format = DiscountFormat.flashSale,
                                ),
                        ),
                        ChoiceChip(
                          label: const Text('Surprise Bag'),
                          selected: _format == DiscountFormat.surpriseBag,
                          onSelected: isLoading
                              ? null
                              : (_) => setState(
                                  () => _format = DiscountFormat.surpriseBag,
                                ),
                        ),
                      ],
                    ),
                  ] else
                    TextFormField(
                      key: const Key('create_listing_qty'),
                      controller: _qtyController,
                      enabled: !isLoading,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Jumlah Porsi Donasi Gratis',
                      ),
                      validator: _validateQuantity,
                    ),
                  if (!_isEditMode) ...[
                    const SizedBox(height: AppSpacing.sm),
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const Key('create_listing_volunteer_toggle'),
                      contentPadding: EdgeInsets.zero,
                      value: _allocateToVolunteer,
                      onChanged: isLoading
                          ? null
                          : (enabled) => setState(() {
                              _allocateToVolunteer = enabled;
                              if (!enabled) {
                                _volunteerPortionsController.text = '0';
                              } else if (_volunteerPortionsController.text
                                      .trim() ==
                                  '0') {
                                _volunteerPortionsController.text = '1';
                              }
                            }),
                      title: Text(
                        'Alokasikan porsi untuk Relawan',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Sebagian porsi diantar relawan ke panti.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (_allocateToVolunteer) ...[
                      TextFormField(
                        key: const Key('create_listing_volunteer_portions'),
                        controller: _volunteerPortionsController,
                        enabled: !isLoading,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Jumlah Porsi untuk Relawan',
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: _validateVolunteerPortions,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const _SubLabel('Panti / Penerima Tujuan'),
                      const SizedBox(height: AppSpacing.xs),
                      if (recipients.isEmpty)
                        Text(
                          'Belum ada penerima terverifikasi yang menandai '
                          'titik peta.',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.error,
                          ),
                        )
                      else
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final r in recipients)
                              ChoiceChip(
                                label: Text(r.placeName),
                                selected:
                                    selectedRecipient?.ownerId == r.ownerId,
                                onSelected: isLoading
                                    ? null
                                    : (_) => setState(
                                        () => _selectedRecipientId = r.ownerId,
                                      ),
                              ),
                          ],
                        ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _FormSectionCard(
              icon: Icons.timer_outlined,
              title: '3. Jadwal & Ketahanan Pangan',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Builder(
                    builder: (_) {
                      final nowUtc = ref.watch(clockProvider)().toUtc();
                      final previewEnd = _resolvePickupWindow(nowUtc).end;
                      final duration = _formatDurationLabel(
                        _pickupDurationMinutes,
                      );
                      final endTime = AppFormatters.formatWibTime(previewEnd);
                      return Text(
                        'Durasi: $duration • Berakhir: $endTime',
                        key: const Key('create_listing_timer_preview'),
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const _SubLabel('Durasi Pengambilan'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final minutes in const [60, 120, 240, 360])
                        ChoiceChip(
                          key: Key('timer_preset_$minutes'),
                          label: Text(_formatDurationLabel(minutes)),
                          selected: _pickupDurationMinutes == minutes,
                          onSelected: isLoading
                              ? null
                              : (_) => setState(
                                  () => _pickupDurationMinutes = minutes,
                                ),
                        ),
                      OutlinedButton.icon(
                        key: const Key('timer_pick_end_time'),
                        onPressed: isLoading ? null : _pickCustomEndTime,
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.schedule_rounded, size: 16),
                        label: const Text('Atur Jam'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const _SubLabel('Aman dikonsumsi setelah ambil'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final h in const [2, 4, 6, 12])
                        ChoiceChip(
                          label: Text('+$h jam'),
                          selected: _safeHoursAfterPickup == h,
                          onSelected: isLoading
                              ? null
                              : (_) =>
                                    setState(() => _safeHoursAfterPickup = h),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _FormSectionCard(
              icon: Icons.verified_user_outlined,
              title: '4. Keamanan Pangan & Higienitas',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _SubLabel('Status Halal'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final h in HalalStatus.values)
                        ChoiceChip(
                          key: Key('halal_status_${h.name}'),
                          label: Text(AppFormatters.halalLabel(h)),
                          selected: _halalStatus == h,
                          onSelected: isLoading
                              ? null
                              : (_) => setState(() {
                                  _halalStatus = h;
                                  if (h != HalalStatus.halalCertified) {
                                    _showHalalCertError = false;
                                  }
                                }),
                        ),
                    ],
                  ),
                  if (missingHalalCert) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _MissingSetupBanner(
                      key: const Key('create_listing_store_halal_banner'),
                      icon: Icons.verified_outlined,
                      message:
                          'Kode Sertifikasi Halal MUI toko belum diatur di '
                          'Pengaturan Awal.',
                      actionKey: const Key(
                        'create_listing_set_halal_cert_button',
                      ),
                      actionLabel: 'Atur Sekarang',
                      onAction: isLoading ? null : _openAccountSetup,
                      isError: _showHalalCertError,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  const _SubLabel('Kategori Pangan'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final c in FoodCategory.values)
                        ChoiceChip(
                          label: Text(AppFormatters.foodCategoryLabel(c)),
                          selected: _category == c,
                          onSelected: isLoading
                              ? null
                              : (_) => setState(() => _category = c),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const _SubLabel('Alergen (Opsional)'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final a in FoodAllergen.values)
                        FilterChip(
                          label: Text(AppFormatters.allergenLabel(a)),
                          selected: _allergens.contains(a),
                          onSelected: isLoading
                              ? null
                              : (selected) => setState(() {
                                  if (selected) {
                                    _allergens.add(a);
                                  } else {
                                    _allergens.remove(a);
                                  }
                                }),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _hygieneConfirmed,
                    onChanged: isLoading
                        ? null
                        : (v) => setState(() {
                            _hygieneConfirmed = v ?? false;
                            if (_hygieneConfirmed) _showHygieneError = false;
                          }),
                    title: const Text(
                      'Saya menyatakan makanan higienis dan layak konsumsi.',
                    ),
                  ),
                  if (_showHygieneError && !_hygieneConfirmed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Text(
                        'Konfirmasi higienitas wajib dicentang sebelum '
                        'publikasi.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (!_isEditMode) ...[
              OutlinedButton.icon(
                key: const Key('create_listing_save_template'),
                onPressed: isLoading ? null : _saveCurrentAsTemplate,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('Simpan sebagai Template Rutin'),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            AuthSubmitButton(
              key: const Key('create_listing_submit'),
              label: _isEditMode ? 'Simpan Perubahan' : 'Publikasikan Stok',
              isLoading: isLoading || _isUploadingPhoto,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _FormSectionCard extends StatelessWidget {
  const new({required this.icon, required this.title, required this.child});

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.circular(AppRadius.md),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: colorScheme.primary),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            child,
          ],
        ),
      ),
    );
  }
}

class _SubLabel extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Text(
      text,
      style: textTheme.labelMedium?.copyWith(
        color: colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _MissingSetupBanner extends StatelessWidget {
  const new({
    required this.icon,
    required this.message,
    required this.actionKey,
    required this.actionLabel,
    required this.onAction,
    required this.isError,
    super.key,
  });

  final IconData icon;
  final String message;
  final Key actionKey;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: isError
            ? colorScheme.errorContainer.withValues(alpha: 0.45)
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: AppRadius.circular(AppRadius.md),
        border: Border.all(
          color: isError ? colorScheme.error : colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: isError ? colorScheme.error : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(
                color: isError ? colorScheme.error : colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            key: actionKey,
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
