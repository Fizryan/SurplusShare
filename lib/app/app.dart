import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/app_router.dart';
import 'package:surplus_share/core/auth/models/auth_state.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/theme/green/green_theme.dart';
import 'package:surplus_share/core/theme/text_theme.dart';
import 'package:surplus_share/core/update/app_update_dialog.dart';
import 'package:surplus_share/core/update/app_update_service.dart';

class MainApp extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

class _MainAppState extends ConsumerState<MainApp> {
  static bool _checkedAppUpdateThisLaunch = false;

  final _backButtonDispatcher = _UpdateAwareBackButtonDispatcher();
  ThemeData? _lightTheme;
  ThemeData? _darkTheme;
  AppReleaseInfo? _pendingUpdate;

  @override
  void initState() {
    super.initState();
    unawaited(
      Future.microtask(() {
        if (!mounted) return;
        if (ref.read(authNotifierProvider) is AuthInitial) {
          unawaited(ref.read(authNotifierProvider.notifier).restoreSession());
        }
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkForAppUpdate());
    });
  }

  Future<void> _checkForAppUpdate() async {
    if (_checkedAppUpdateThisLaunch ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _checkedAppUpdateThisLaunch = true;
    final release = await ref.read(appUpdateServiceProvider).checkForUpdate();
    if (!mounted || release == null) return;
    _backButtonDispatcher.blockBack = kDebugMode;
    setState(() => _pendingUpdate = release);
  }

  void _dismissOptionalUpdate() {
    if (kDebugMode) return;
    _backButtonDispatcher.blockBack = false;
    setState(() => _pendingUpdate = null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lightTheme == null || _darkTheme == null) {
      final textTheme = createTextTheme(context, 'Inter', 'Inter');
      final green = GreenTheme(textTheme);
      _lightTheme = green.light();
      _darkTheme = green.dark();
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(
      themeNotifierProvider.select((state) => state.mode),
    );
    final snackbarService = ref.watch(snackbarServiceProvider);
    final router = ref.watch(appRouterProvider);
    final pendingUpdate = _pendingUpdate;
    final isMandatoryUpdate = kDebugMode && pendingUpdate != null;
    _backButtonDispatcher.blockBack = isMandatoryUpdate;

    return MaterialApp.router(
      title: 'Surplus Share',
      debugShowCheckedModeBanner: false,
      routeInformationProvider: router.routeInformationProvider,
      routeInformationParser: router.routeInformationParser,
      routerDelegate: router.routerDelegate,
      backButtonDispatcher: _backButtonDispatcher,
      scaffoldMessengerKey: snackbarService.scaffoldKey,
      themeMode: themeMode,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        if (pendingUpdate == null) return content;
        return Stack(
          children: [
            content,
            const ModalBarrier(dismissible: false, color: Colors.black54),
            Center(
              child: AppUpdateDialog(
                release: pendingUpdate,
                mandatory: isMandatoryUpdate,
                onDismiss: isMandatoryUpdate ? null : _dismissOptionalUpdate,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Intercepts Android system back button / predictive back gestures while a
/// mandatory debug update overlay is active above the router.
final class _UpdateAwareBackButtonDispatcher extends RootBackButtonDispatcher {
  bool blockBack = false;

  @override
  Future<bool> didPopRoute() {
    if (blockBack) return SynchronousFuture<bool>(true);
    return super.didPopRoute();
  }
}
