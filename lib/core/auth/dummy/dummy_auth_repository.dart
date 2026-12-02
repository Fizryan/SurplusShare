import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:fpdart/fpdart.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:surplus_share/core/auth/google/google_auth_client.dart';
import 'package:surplus_share/core/auth/models/auth_failure.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/repository/auth_repository.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/time/clock_provider.dart';

@immutable
class DummyAuthAccount {
  const new({
    required this.id,
    required this.email,
    required this.role,
    required this.kycStatus,
    required this.displayName,
    this.photoUrl,
  });

  final String id;
  final String email;
  final AppRole role;
  final KycStatus kycStatus;
  final String displayName;
  final String? photoUrl;
}

/// One debug-only demo Google account for each [AppRole].
abstract final class DummyAuthAccounts {
  static const consumer = DummyAuthAccount(
    id: 'usr-consumer-1',
    email: 'consumer@surplusshare.id',
    role: AppRole.consumer,
    kycStatus: KycStatus.unverified,
    displayName: 'Budi Konsumen',
  );

  static const verifiedRecipient = DummyAuthAccount(
    id: 'usr-recipient-1',
    email: 'recipient@surplusshare.id',
    role: AppRole.verifiedRecipient,
    kycStatus: KycStatus.approved,
    displayName: 'Panti Asuhan Harapan',
  );

  static const donorPartner = DummyAuthAccount(
    id: 'usr-partner-1',
    email: 'partner@surplusshare.id',
    role: AppRole.donorPartner,
    kycStatus: KycStatus.approved,
    displayName: 'Resto Nusantara',
  );

  static const volunteer = DummyAuthAccount(
    id: 'usr-volunteer-1',
    email: 'volunteer@surplusshare.id',
    role: AppRole.volunteer,
    kycStatus: KycStatus.approved,
    displayName: 'Relawan Distribusi',
  );

  static const admin = DummyAuthAccount(
    id: 'usr-admin-1',
    email: 'admin@surplusshare.id',
    role: AppRole.admin,
    kycStatus: KycStatus.approved,
    displayName: 'Admin Surplus Share',
  );

  static const List<DummyAuthAccount> all = [
    consumer,
    verifiedRecipient,
    donorPartner,
    volunteer,
    admin,
  ];
}

/// Debug-only in-memory [AuthRepository] used when `API_BASE_URL` is not set.
///
/// When a [GoogleAuthClient] is provided (i.e. `GOOGLE_SERVER_CLIENT_ID` is set
/// in debug mode without a live backend), [signInWithGoogle] invokes the real
/// Google Sign-In flow and issues a local JWT with the user's real Google
/// email & display name under the selected debug role.
class DummyAuthRepository implements AuthRepository {
  new({required this._tokenStorage, this._googleAuthClient, Clock? clock})
    : _clock = clock ?? DateTime.now;

  final TokenStorage _tokenStorage;
  final GoogleAuthClient? _googleAuthClient;
  final Clock _clock;

  @override
  Future<Either<AuthFailure, AuthTokens>> signInWithGoogle({
    String? debugAccountId,
  }) async {
    final baseAccount = debugAccountId == null
        ? DummyAuthAccounts.consumer
        : _findById(debugAccountId);
    if (baseAccount == null) {
      return left(const UnauthorizedFailure('Akun demo tidak ditemukan.'));
    }

    var effectiveAccount = baseAccount;
    final googleClient = _googleAuthClient;
    if (googleClient != null) {
      try {
        final credential = await googleClient.signIn();
        final name = (credential.displayName?.trim().isNotEmpty ?? false)
            ? credential.displayName!.trim()
            : credential.email;
        effectiveAccount = DummyAuthAccount(
          id: baseAccount.id,
          email: credential.email,
          role: baseAccount.role,
          kycStatus: baseAccount.kycStatus,
          displayName: name,
          photoUrl: credential.photoUrl,
        );
      } on GoogleAuthCancelledException {
        return left(const AuthCancelledFailure());
      } on GoogleSignInException catch (e) {
        return left(
          UnknownFailure(e.description ?? 'Autentikasi Google gagal.'),
        );
      } on FormatException catch (e) {
        return left(ServerFailure(e.message));
      } on Object catch (e) {
        return left(UnknownFailure(e.toString()));
      }
    }

    return await _issueAndStoreTokens(effectiveAccount);
  }

  @override
  Future<Either<AuthFailure, Unit>> logout() async {
    try {
      await _googleAuthClient?.signOut();
      await _tokenStorage.clearTokens();
      return right(unit);
    } on PlatformException catch (e) {
      return left(StorageFailure(e.message ?? 'Gagal menghapus token aman.'));
    } on Object catch (e) {
      return left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<AuthFailure, AuthTokens?>> restoreSession() async {
    try {
      final tokens = await _tokenStorage.getTokens();
      return right(tokens);
    } on PlatformException catch (e) {
      return left(StorageFailure(e.message ?? 'Gagal membaca sesi tersimpan.'));
    } on Object catch (e) {
      return left(UnknownFailure(e.toString()));
    }
  }

  Future<Either<AuthFailure, AuthTokens>> _issueAndStoreTokens(
    DummyAuthAccount account,
  ) async {
    try {
      final tokens = _buildTokens(account);
      await _tokenStorage.saveTokens(tokens);
      return right(tokens);
    } on PlatformException catch (e) {
      return left(StorageFailure(e.message ?? 'Gagal menyimpan token aman.'));
    } on Object catch (e) {
      return left(UnknownFailure(e.toString()));
    }
  }

  AuthTokens _buildTokens(DummyAuthAccount account) {
    final now = _clock().toUtc();
    final exp = now.add(const Duration(hours: 2));
    final accessToken = _encodeJwt({
      'sub': account.id,
      'email': account.email,
      'name': account.displayName,
      if (account.photoUrl != null && account.photoUrl!.trim().isNotEmpty)
        'picture': account.photoUrl!.trim(),
      'role': account.role.name,
      'kyc_status': account.kycStatus.name,
      'exp': exp.millisecondsSinceEpoch ~/ 1000,
    });

    return AuthTokens(accessToken: accessToken);
  }

  DummyAuthAccount? _findById(String id) {
    for (final account in DummyAuthAccounts.all) {
      if (account.id == id) return account;
    }
    return null;
  }

  static String _encodeJwt(Map<String, dynamic> payload) {
    final header = base64Url
        .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
        .replaceAll('=', '');
    final body = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    return '$header.$body.dummy-signature';
  }
}
