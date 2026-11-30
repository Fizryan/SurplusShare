import 'package:flutter/foundation.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';

/// Single session token issued by backend after Google OAuth sign-in,
/// optionally paired with hydrated session/user claims from Better Auth.
@immutable
class AuthTokens {
  const new({required this.accessToken, this.claims});

  factory fromJson(Map<String, dynamic> json) {
    final payload = _extractPayload(json);
    final rawAccess =
        payload['token'] ??
        payload['session_token'] ??
        payload['access_token'] ??
        payload['accessToken'];

    if (rawAccess is! String || rawAccess.trim().isEmpty) {
      throw const FormatException(
        'Missing or invalid session token in auth response.',
      );
    }

    return AuthTokens(
      accessToken: rawAccess.trim(),
      claims: JwtClaims.fromSessionUserJson(payload),
    );
  }

  final String accessToken;
  final JwtClaims? claims;

  AuthTokens copyWith({String? accessToken, JwtClaims? claims}) {
    return AuthTokens(
      accessToken: accessToken ?? this.accessToken,
      claims: claims ?? this.claims,
    );
  }

  static Map<String, dynamic> _extractPayload(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return json;
  }

  Map<String, dynamic> toJson() => {'access_token': accessToken};

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuthTokens &&
        other.accessToken == accessToken &&
        other.claims == claims;
  }

  @override
  int get hashCode => Object.hash(accessToken, claims);

  @override
  String toString() => 'AuthTokens(accessToken: [REDACTED])';
}
