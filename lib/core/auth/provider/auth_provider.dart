import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/auth/google/google_auth_client.dart';
import 'package:surplus_share/core/auth/models/auth_failure.dart';
import 'package:surplus_share/core/auth/models/auth_state.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';
import 'package:surplus_share/core/auth/repository/auth_repository.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/config/api_config.dart';
import 'package:surplus_share/core/logging/debug_log_buffer.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/network/auth_interceptor.dart';
import 'package:surplus_share/core/network/dio_client.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/constants/box_strings.dart';

final apiConfigProvider = Provider<ApiConfig>((ref) {
  return const ApiConfig.fromEnvironment();
});

final flutterSecureStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return appSecureStorage;
});

final tokenStorageProvider = Provider<TokenStorage>((ref) {
  final storage = ref.watch(flutterSecureStorageProvider);
  return SecureTokenStorage(storage);
});

final googleAuthClientProvider = Provider<GoogleAuthClient>((ref) {
  final config = ref.watch(apiConfigProvider);
  return GoogleSignInClient(
    clientId: config.effectiveGoogleClientId,
    serverClientId: config.effectiveGoogleServerClientId,
  );
});

final publicDioProvider = Provider<Dio>((ref) {
  final config = ref.watch(apiConfigProvider);
  final dio = createPublicDio(config);
  ref.onDispose(dio.close);
  return dio;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  final tokenStorage = ref.watch(tokenStorageProvider);

  if (config.isDemoMode) {
    final hasGoogleOAuth =
        config.effectiveGoogleServerClientId != null ||
        config.effectiveGoogleClientId != null;
    return DummyAuthRepository(
      tokenStorage: tokenStorage,
      googleAuthClient: hasGoogleOAuth
          ? ref.watch(googleAuthClientProvider)
          : null,
      clock: ref.watch(clockProvider),
    );
  }

  final dio = ref.watch(publicDioProvider);
  final googleClient = ref.watch(googleAuthClientProvider);
  return AuthRepositoryImpl(
    dio: dio,
    tokenStorage: tokenStorage,
    googleAuthClient: googleClient,
  );
});

final authenticatedDioProvider = Provider<Dio>((ref) {
  final config = ref.watch(apiConfigProvider);
  final tokenStorage = ref.watch(tokenStorageProvider);

  final dio = createAuthenticatedDio(
    config: config,
    interceptorBuilder: (_) => AuthInterceptor(
      tokenStorage: tokenStorage,
      onSessionExpired: () {
        if (!ref.mounted) return;
        ref.read(authNotifierProvider.notifier).expireSession();
      },
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

final authNotifierProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

/// SSOT provider exposing parsed [JwtClaims] for the active session, or `null`.
final currentClaimsProvider = Provider<JwtClaims?>((ref) {
  return ref.watch(
    authNotifierProvider.select(
      (state) => state is AuthAuthenticated ? state.claims : null,
    ),
  );
});

/// SSOT provider exposing the active user's subject ID, or `null`.
/// Watched by user-scoped notifiers so switching accounts resets state cleanly.
final currentUserIdProvider = Provider<String?>((ref) {
  return ref.watch(currentClaimsProvider.select((claims) => claims?.subject));
});

/// User-scoped custom display name override (persisted locally & synced to
/// `PATCH /me` in production mode).
final customDisplayNameProvider =
    NotifierProvider<CustomDisplayNameNotifier, String?>(
      CustomDisplayNameNotifier.new,
    );

/// SSOT provider exposing the active user's effective display name:
/// custom name if set, otherwise the Google/JWT `displayName`.
final effectiveDisplayNameProvider = Provider<String?>((ref) {
  final custom = ref.watch(customDisplayNameProvider);
  if (custom != null && custom.trim().isNotEmpty) return custom.trim();
  return ref.watch(currentClaimsProvider.select((c) => c?.displayName));
});

class CustomDisplayNameNotifier extends Notifier<String?> {
  static const int minLength = 2;
  static const int maxLength = 60;

  @override
  String? build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return null;
    final cached = ref
        .read(cacheStoreProvider)
        .readJson(CacheKeys.displayNameOverrideFor(userId));
    final raw = cached?['name'];
    if (raw is String && raw.trim().length >= minLength) {
      return raw.trim();
    }
    return null;
  }

  /// Updates the user's display name. Returns an error message or `null` on
  /// success.
  Future<String?> updateName(String rawName) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return 'Sesi tidak valid. Silakan masuk kembali.';

    final trimmed = rawName.trim();
    if (trimmed.length < minLength) {
      return 'Nama minimal $minLength karakter.';
    }
    if (trimmed.length > maxLength) {
      return 'Nama maksimal $maxLength karakter.';
    }

    final existingCache = ref
        .read(cacheStoreProvider)
        .readJson(CacheKeys.displayNameOverrideFor(userId));
    final originalGoogleName =
        (existingCache?['originalName'] as String?)?.trim().isNotEmpty == true
        ? (existingCache!['originalName'] as String).trim()
        : ref.read(currentClaimsProvider)?.displayName?.trim();

    final config = ref.read(apiConfigProvider);
    if (!config.isDemoMode) {
      try {
        final response = await ref
            .read(authenticatedDioProvider)
            .patch<Map<String, dynamic>>(
              ApiEndpoints.me,
              data: <String, dynamic>{'name': trimmed},
            );
        final data = response.data;
        if (data != null && ref.mounted) {
          final updatedClaims = JwtClaims.fromSessionUserJson(data);
          if (updatedClaims != null) {
            ref.read(authNotifierProvider.notifier).updateClaims(updatedClaims);
          }
        }
      } on DioException catch (e) {
        return ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memperbarui nama profil.',
        );
      } on Object {
        return 'Gagal memperbarui nama profil. Silakan coba lagi.';
      }
    }

    if (!ref.mounted) return null;
    await ref.read(cacheStoreProvider).writeJson(
      CacheKeys.displayNameOverrideFor(userId),
      <String, dynamic>{
        'name': trimmed,
        if (originalGoogleName != null && originalGoogleName.isNotEmpty)
          'originalName': originalGoogleName,
      },
    );
    if (!ref.mounted) return null;
    state = trimmed;
    return null;
  }

  /// Clears any local custom display name override and reverts the backend
  /// profile name to the original Google account name in production mode.
  Future<void> resetToGoogleName() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      final cached = ref
          .read(cacheStoreProvider)
          .readJson(CacheKeys.displayNameOverrideFor(userId));
      final originalName = (cached?['originalName'] as String?)?.trim();
      final config = ref.read(apiConfigProvider);
      if (!config.isDemoMode &&
          originalName != null &&
          originalName.length >= minLength) {
        try {
          final response = await ref
              .read(authenticatedDioProvider)
              .patch<Map<String, dynamic>>(
                ApiEndpoints.me,
                data: <String, dynamic>{'name': originalName},
              );
          final data = response.data;
          if (data != null && ref.mounted) {
            final updatedClaims = JwtClaims.fromSessionUserJson(data);
            if (updatedClaims != null) {
              ref
                  .read(authNotifierProvider.notifier)
                  .updateClaims(updatedClaims);
            }
          }
        } on Object {
          // Best-effort revert on server; still clear local override.
        }
      }
      if (!ref.mounted) return;
      await ref
          .read(cacheStoreProvider)
          .delete(CacheKeys.displayNameOverrideFor(userId));
    }
    if (!ref.mounted) return;
    state = null;
  }
}

class AuthNotifier extends Notifier<AuthState> {
  bool _isRefreshingSession = false;

  @override
  AuthState build() => const AuthInitial();

  /// Silently re-fetches `/api/v1/me` without entering [AuthLoading] so
  /// role/KYC promotions (e.g. after Admin approves KYC) apply live without
  /// forcing a logout or resetting navigation. Returns the new [AppRole] when
  /// the role changed, or `null` otherwise.
  Future<AppRole?> refreshSession() async {
    final current = state;
    if (current is! AuthAuthenticated || _isRefreshingSession) return null;
    final startSubject = current.claims?.subject;
    _isRefreshingSession = true;
    try {
      final result = await ref.read(authRepositoryProvider).restoreSession();
      if (!ref.mounted) return null;
      return result.fold<AppRole?>(
        (failure) {
          if (failure is UnauthorizedFailure) {
            final latest = state;
            if (latest is AuthAuthenticated &&
                latest.claims?.subject == startSubject) {
              expireSession();
            }
          }
          return null;
        },
        (tokens) {
          if (tokens == null) return null;
          final latest = state;
          if (latest is! AuthAuthenticated) return null;
          if (latest.claims?.subject != startSubject) return null;
          final previousClaims = latest.claims;
          final nextClaims = _resolveClaims(tokens);
          if (nextClaims == null) return null;
          if (nextClaims != previousClaims) {
            state = AuthAuthenticated(tokens: tokens, claims: nextClaims);
          }
          if (previousClaims?.role != nextClaims.role) {
            return nextClaims.role;
          }
          return null;
        },
      );
    } finally {
      _isRefreshingSession = false;
    }
  }

  Future<void> restoreSession() async {
    state = const AuthLoading();
    final repo = ref.read(authRepositoryProvider);
    final result = await repo.restoreSession();
    if (!ref.mounted) return;

    await result.fold<Future<void>>(
      (failure) async {
        state = AuthUnauthenticated(failure: failure);
      },
      (tokens) async {
        if (tokens == null) {
          state = const AuthUnauthenticated();
          return;
        }

        final claims = _resolveClaims(tokens);
        final now = ref.read(clockProvider)();
        if (claims != null &&
            claims.isExpiringSoon(buffer: Duration.zero, now: now)) {
          await ref.read(tokenStorageProvider).clearTokens();
          if (!ref.mounted) return;
          state = const AuthUnauthenticated(failure: UnauthorizedFailure());
          return;
        }

        state = _authenticatedState(tokens);
      },
    );
  }

  Future<bool> signInWithGoogle({String? debugAccountId}) {
    if (state is AuthLoading) return Future<bool>.value(false);
    return _authenticate(
      () => ref
          .read(authRepositoryProvider)
          .signInWithGoogle(debugAccountId: debugAccountId),
    );
  }

  Future<bool> _authenticate(
    Future<Either<AuthFailure, AuthTokens>> Function() action,
  ) async {
    state = const AuthLoading();
    final result = await action();
    if (!ref.mounted) return false;
    return result.fold<bool>(
      (failure) {
        state = AuthUnauthenticated(failure: failure);
        return false;
      },
      (tokens) {
        state = _authenticatedState(tokens);
        return true;
      },
    );
  }

  Future<void> logout() async {
    if (state is AuthLoading) return;
    final cacheStore = ref.read(cacheStoreProvider);
    state = const AuthLoading();
    final result = await ref.read(authRepositoryProvider).logout();
    try {
      await cacheStore.clear();
    } on Object {
      // Best-effort cache cleanup on logout.
    }
    if (kDebugMode) {
      DebugLogBuffer.instance.clear();
    }
    if (!ref.mounted) return;
    state = result.fold(
      (failure) => AuthUnauthenticated(failure: failure),
      (_) => const AuthUnauthenticated(),
    );
  }

  void updateClaims(JwtClaims claims) {
    final current = state;
    if (current is! AuthAuthenticated) return;
    final mergedClaims = claims.mergeWith(current.claims);
    final updatedTokens = current.tokens.copyWith(claims: mergedClaims);
    state = AuthAuthenticated(tokens: updatedTokens, claims: mergedClaims);
    unawaited(
      ref
          .read(tokenStorageProvider)
          .saveTokens(updatedTokens)
          .catchError((Object _) {}),
    );
  }

  void updateHalalCertNumber(String? number) {
    final current = state;
    if (current is! AuthAuthenticated || current.claims == null) return;
    final trimmed = number?.trim();
    final updatedClaims = trimmed == null || trimmed.isEmpty
        ? current.claims!.copyWith(clearHalalCertNumber: true)
        : current.claims!.copyWith(halalCertNumber: trimmed);
    final updatedTokens = current.tokens.copyWith(claims: updatedClaims);
    state = AuthAuthenticated(tokens: updatedTokens, claims: updatedClaims);
    unawaited(
      ref
          .read(tokenStorageProvider)
          .saveTokens(updatedTokens)
          .catchError((Object _) {}),
    );
  }

  void expireSession() {
    unawaited(ref.read(cacheStoreProvider).clear().catchError((Object _) {}));
    if (kDebugMode) {
      DebugLogBuffer.instance.clear();
    }
    state = const AuthUnauthenticated(failure: UnauthorizedFailure());
  }

  JwtClaims? _resolveClaims(AuthTokens tokens) {
    return tokens.claims ?? JwtClaims.tryParse(tokens.accessToken);
  }

  AuthAuthenticated _authenticatedState(AuthTokens tokens) {
    return AuthAuthenticated(tokens: tokens, claims: _resolveClaims(tokens));
  }
}
