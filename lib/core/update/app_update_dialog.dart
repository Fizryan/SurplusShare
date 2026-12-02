import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/update/app_update_service.dart';

/// Auto-update dialog triggered on Android startup when a newer Release APK is
/// detected. Immediately starts downloading and opens the Android package
/// installer once complete.
///
/// When [mandatory] is `true` (used in `kDebugMode`), dismissal actions
/// (`Nanti` / `Tutup`) are hidden so the user must complete the update before
/// continuing.
class AppUpdateDialog extends ConsumerStatefulWidget {
  const new({
    required this.release,
    this.mandatory = false,
    this.onDismiss,
    super.key,
  });

  final AppReleaseInfo release;
  final bool mandatory;
  final VoidCallback? onDismiss;

  static Future<void> show(
    BuildContext context,
    AppReleaseInfo release, {
    bool mandatory = false,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: !mandatory,
        child: AppUpdateDialog(release: release, mandatory: mandatory),
      ),
    );
  }

  @override
  ConsumerState<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends ConsumerState<AppUpdateDialog> {
  CancelToken _cancelToken = CancelToken();
  double _progress = 0;
  bool _isDownloading = true;
  bool _isInstalling = false;
  bool _installTriggered = false;
  String? _downloadedApkPath;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(Future.microtask(_startDownload));
  }

  @override
  void dispose() {
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel('Dialog closed');
    }
    super.dispose();
  }

  Future<void> _startDownload() async {
    _cancelToken = CancelToken();
    setState(() {
      _isDownloading = true;
      _installTriggered = false;
      _downloadedApkPath = null;
      _progress = 0;
      _errorMessage = null;
    });

    try {
      final service = ref.read(appUpdateServiceProvider);
      final apkPath = await service.downloadApk(
        widget.release,
        cancelToken: _cancelToken,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _downloadedApkPath = apkPath;
        _progress = 1;
      });
      await _launchInstaller(apkPath);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || !mounted) return;
      setState(() {
        _isDownloading = false;
        _errorMessage =
            'Gagal mengunduh update. Periksa koneksi internet Anda.';
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _errorMessage = 'Terjadi kesalahan saat memperbarui aplikasi.';
      });
    }
  }

  Future<void> _launchInstaller(String apkPath) async {
    if (_isInstalling) return;
    setState(() {
      _isInstalling = true;
      _errorMessage = null;
    });
    try {
      final ok = await ref.read(appUpdateServiceProvider).installApk(apkPath);
      if (!mounted) return;
      if (ok) {
        setState(() {
          _isInstalling = false;
          _installTriggered = true;
          _errorMessage = null;
        });
      } else {
        setState(() {
          _isInstalling = false;
          _errorMessage =
              'Installer belum dapat dibuka otomatis. Aktifkan izin '
              '"Izinkan dari sumber ini" lalu ketuk Pasang Sekarang.';
        });
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _isInstalling = false;
        _errorMessage =
            'Gagal membuka installer APK. Pastikan izin instalasi aplikasi '
            'dari sumber ini sudah aktif lalu coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final percent = (_progress * 100).round();

    return AlertDialog(
      key: const Key('app_update_dialog'),
      icon: Icon(Icons.system_update_rounded, color: colorScheme.primary),
      title: Text(
        widget.mandatory
            ? 'Update Wajib (${widget.release.tagName})'
            : 'Update Tersedia (${widget.release.tagName})',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.mandatory) ...[
            Text(
              'Versi debug terbaru tersedia. Selesaikan pembaruan terlebih '
              'dahulu sebelum melanjutkan menggunakan aplikasi.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (widget.release.changelog.isNotEmpty) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: SingleChildScrollView(
                child: Text(
                  widget.release.changelog,
                  style: textTheme.bodySmall,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_isDownloading) ...[
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            const SizedBox(height: AppSpacing.xs),
            Text(
              _progress > 0
                  ? 'Mengunduh pembaruan... $percent%'
                  : 'Menyiapkan unduhan pembaruan...',
              style: textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ] else if (_installTriggered) ...[
            Text(
              'Unduhan selesai. Ikuti konfirmasi instalasi Android untuk '
              'menyelesaikan pembaruan.',
              style: textTheme.bodySmall,
            ),
          ] else if (_errorMessage != null) ...[
            Text(
              _errorMessage!,
              style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        if (!widget.mandatory)
          TextButton(
            key: const Key('app_update_dismiss_button'),
            onPressed: () {
              if (!_cancelToken.isCancelled) {
                _cancelToken.cancel('User dismissed');
              }
              final onDismiss = widget.onDismiss;
              if (onDismiss != null) {
                onDismiss();
              } else {
                context.safePop();
              }
            },
            child: Text(_installTriggered ? 'Tutup' : 'Nanti'),
          ),
        if (!_isDownloading && _downloadedApkPath != null)
          FilledButton.icon(
            key: const Key('app_update_install_button'),
            onPressed: _isInstalling
                ? null
                : () => _launchInstaller(_downloadedApkPath!),
            icon: const Icon(Icons.install_mobile_rounded, size: 18),
            label: const Text('Pasang Sekarang'),
          )
        else if (!_isDownloading && !_installTriggered)
          FilledButton.icon(
            key: const Key('app_update_retry_button'),
            onPressed: _startDownload,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba Lagi'),
          ),
      ],
    );
  }
}
