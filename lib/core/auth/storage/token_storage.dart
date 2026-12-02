import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';

/// Shared SSOT [FlutterSecureStorage] configuration used across startup and
/// auth providers.
const FlutterSecureStorage appSecureStorage = FlutterSecureStorage(
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);

abstract interface class TokenStorage {
  Future<void> saveTokens(AuthTokens tokens);

  Future<AuthTokens?> getTokens();

  Future<String?> getAccessToken();

  Future<void> clearTokens();
}

class SecureTokenStorage implements TokenStorage {
  new(this._storage);

  static const accessTokenKey = 'auth_access_token';
  static const sessionClaimsKey = 'auth_session_claims';
  static const _legacyRefreshTokenKey = 'auth_refresh_token';

  final FlutterSecureStorage _storage;

  String? _cachedAccessToken;
  JwtClaims? _cachedClaims;
  bool _accessCached = false;
  bool _claimsCached = false;

  @override
  Future<void> saveTokens(AuthTokens tokens) async {
    await _storage.write(key: accessTokenKey, value: tokens.accessToken);
    _cachedAccessToken = tokens.accessToken;
    _accessCached = true;
    if (tokens.claims != null) {
      await _storage.write(
        key: sessionClaimsKey,
        value: jsonEncode(tokens.claims!.toSessionCacheJson()),
      );
    } else {
      await _storage.delete(key: sessionClaimsKey);
    }
    _cachedClaims = tokens.claims;
    _claimsCached = true;
  }

  @override
  Future<AuthTokens?> getTokens() async {
    final accessToken = await getAccessToken();
    if (accessToken == null) return null;
    final claims = await _getClaims();
    return AuthTokens(accessToken: accessToken, claims: claims);
  }

  Future<JwtClaims?> _getClaims() async {
    if (_claimsCached) return _cachedClaims;
    final raw = await _storage.read(key: sessionClaimsKey);
    _cachedClaims = JwtClaims.tryParseSessionCache(raw);
    _claimsCached = true;
    return _cachedClaims;
  }

  @override
  Future<String?> getAccessToken() async {
    if (_accessCached) return _cachedAccessToken;
    final raw = (await _storage.read(key: accessTokenKey))?.trim();
    final token = (raw == null || raw.isEmpty) ? null : raw;
    _cachedAccessToken = token;
    _accessCached = true;
    return token;
  }

  @override
  Future<void> clearTokens() async {
    await Future.wait([
      _storage.delete(key: accessTokenKey),
      _storage.delete(key: sessionClaimsKey),
      _storage.delete(key: _legacyRefreshTokenKey),
    ]);
    _cachedAccessToken = null;
    _cachedClaims = null;
    _accessCached = true;
    _claimsCached = true;
  }
}
