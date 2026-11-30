import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/update/app_update_service.dart';

/// Auto-update dialog triggered on Android startup when a newer GitHub Release
/// APK is detected. Immediately starts downloading and opens the Android
/// package installer once complete.
class AppUpdateDialog extends ConsumerStatefulWidget {
  const new({required this.release, super.key});

  final AppReleaseInfo release;

  static Future<void> show(BuildContext context, AppReleaseInfo release) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppUpdateDialog(release: release),
    );
  }

  @override
  ConsumerState<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends ConsumerState<AppUpdateDialog> {
  CancelToken _cancelToken = CancelToken();
  double _progress = 0;
  bool _isDownloading = true;
  bool _installTriggered = false;
  String? _downloadedApkPath;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_startDownload());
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
    final ok = await ref.read(appUpdateServiceProvider).installApk(apkPath);
    if (!mounted) return;
    if (ok) {
      setState(() {
        _installTriggered = true;
        _errorMessage = null;
      });
    } else {
      setState(() {
        _errorMessage =
            'Installer belum dapat dibuka otomatis. Aktifkan izin '
            '"Izinkan dari sumber ini" lalu ketuk Pasang Sekarang.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final percent = (_progress * 100).round();

    return AlertDialog(
      icon: Icon(Icons.system_update_rounded, color: colorScheme.primary),
      title: Text('Update Tersedia (${widget.release.tagName})'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
        TextButton(
          onPressed: () {
            if (!_cancelToken.isCancelled) {
              _cancelToken.cancel('User dismissed');
            }
            Navigator.of(context).pop();
          },
          child: Text(_installTriggered ? 'Tutup' : 'Nanti'),
        ),
        if (!_isDownloading && _downloadedApkPath != null)
          FilledButton.icon(
            onPressed: () => _launchInstaller(_downloadedApkPath!),
            icon: const Icon(Icons.install_mobile_rounded, size: 18),
            label: const Text('Pasang Sekarang'),
          )
        else if (!_isDownloading && !_installTriggered)
          FilledButton.icon(
            onPressed: _startDownload,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba Lagi'),
          ),
      ],
    );
  }
}
