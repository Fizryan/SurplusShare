import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:webview_flutter/webview_flutter.dart';

enum XenditCheckoutOutcome { returnedSuccess, returnedCancel, closedByUser }

@immutable
class XenditCheckoutArgs {
  const new({required this.paymentUrl, required this.returnUrlBase});

  final Uri paymentUrl;
  final String returnUrlBase;
}

/// In-app WebView hosting Xendit Payment Session checkout (`paymentUrl`).
///
/// Intercepts `<origin>/payments/success` and `<origin>/payments/cancel`
/// redirects per Backend SPEC 0.2.3 & 2.4.3 and closes immediately so the
/// caller can poll `GET /reservations/:id` for webhook confirmation.
class XenditCheckoutScreen extends StatefulWidget {
  const new({required this.paymentUrl, required this.returnUrlBase, super.key});

  final Uri paymentUrl;
  final String returnUrlBase;

  @override
  State<XenditCheckoutScreen> createState() => _XenditCheckoutScreenState();
}

class _XenditCheckoutScreenState extends State<XenditCheckoutScreen> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _popped = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController();
    unawaited(_initController());
  }

  Future<void> _initController() async {
    final paymentUri = widget.paymentUrl;
    if (paymentUri.scheme.toLowerCase() != 'https' || paymentUri.host.isEmpty) {
      if (!mounted) return;
      setState(
        () => _loadError = 'Tautan pembayaran tidak valid (wajib HTTPS).',
      );
      return;
    }

    final normalizedBase = widget.returnUrlBase.replaceAll(RegExp(r'/+$'), '');
    final returnBaseUri = normalizedBase.isEmpty
        ? null
        : Uri.tryParse(normalizedBase);

    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _progress = progress);
          },
          onPageStarted: (_) {
            if (!mounted || _loadError == null) return;
            setState(() => _loadError = null);
          },
          onWebResourceError: (error) {
            if (!mounted || error.isForMainFrame != true) return;
            setState(() => _loadError = error.description);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null ||
                uri.scheme.toLowerCase() != 'https' ||
                uri.host.isEmpty) {
              return NavigationDecision.prevent;
            }
            if (returnBaseUri != null &&
                _matchesReturnBase(uri, returnBaseUri)) {
              final isCancel = uri.pathSegments.any(
                (seg) => seg.toLowerCase() == 'cancel',
              );
              _finish(
                isCancel
                    ? XenditCheckoutOutcome.returnedCancel
                    : XenditCheckoutOutcome.returnedSuccess,
              );
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );
      await _controller.loadRequest(paymentUri);
    } on Object {
      if (!mounted) return;
      setState(() => _loadError = 'Gagal menginisialisasi halaman pembayaran.');
    }
  }

  static bool _matchesReturnBase(Uri target, Uri base) {
    if (target.scheme.toLowerCase() != base.scheme.toLowerCase() ||
        target.host.toLowerCase() != base.host.toLowerCase() ||
        target.port != base.port) {
      return false;
    }
    final normalizedBasePath = base.path.replaceAll(RegExp(r'/+$'), '');
    final normalizedTargetPath = target.path.replaceAll(RegExp(r'/+$'), '');
    return normalizedTargetPath == normalizedBasePath ||
        normalizedTargetPath.startsWith('$normalizedBasePath/');
  }

  void _finish(XenditCheckoutOutcome outcome) {
    if (_popped || !mounted) return;
    _popped = true;
    context.safePop(outcome);
  }

  Future<void> _handleBack() async {
    try {
      if (await _controller.canGoBack()) {
        if (!mounted) return;
        await _controller.goBack();
        return;
      }
    } on Object {
      // Fall through to close checkout screen cleanly.
    }
    _finish(XenditCheckoutOutcome.closedByUser);
  }

  Future<void> _retryLoad() async {
    if (!mounted) return;
    setState(() => _loadError = null);
    await _initController();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleBack());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pembayaran Xendit'),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Tutup pembayaran',
            onPressed: () => _finish(XenditCheckoutOutcome.closedByUser),
          ),
        ),
        body: Column(
          children: [
            if (_progress < 100 && _loadError == null)
              LinearProgressIndicator(value: _progress / 100),
            Expanded(
              child: _loadError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.wifi_off_rounded, size: 48),
                            const SizedBox(height: 12),
                            Text(
                              'Gagal memuat halaman pembayaran Xendit.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => unawaited(_retryLoad()),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Coba Lagi'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _controller),
            ),
          ],
        ),
      ),
    );
  }
}
