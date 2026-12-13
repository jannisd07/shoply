import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/presentation/screens/profile/account/account_backend_supabase.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, FunctionException, FunctionResponse;
import 'package:url_launcher/url_launcher.dart';

/// How the account signs in (Konzept 18 §7.1 "Angemeldet mit").
enum SignInMethod { apple, google, email }

/// The sign-in method from Supabase's `app_metadata` (`provider`, the way
/// the account was created). Anything that is not Apple or Google is an
/// email account (code or password).
SignInMethod signInMethodFromMetadata(Map<String, dynamic>? appMetadata) {
  final provider = appMetadata?['provider'];
  return switch (provider) {
    'apple' => SignInMethod.apple,
    'google' => SignInMethod.google,
    _ => SignInMethod.email,
  };
}

/// The sign-in method an account really has: [signInMethodFromMetadata],
/// unless [identityProviders] (the `provider` of each linked identity; null
/// or empty when unknown) no longer contain it. `app_metadata.provider` keeps the way
/// the account was created even after that identity is gone, and confirming
/// with it can never work: the server checks Apple against the linked Apple
/// identity, and Google would sign in another account. Such an account
/// confirms with a linked Apple or Google identity, else with an email
/// code (F9 finding).
SignInMethod signInMethodOf({
  Map<String, dynamic>? appMetadata,
  Iterable<String>? identityProviders,
  String? email,
}) {
  final created = signInMethodFromMetadata(appMetadata);
  final linked = identityProviders?.toSet() ?? const <String>{};
  // Every real account has at least one identity: none means unknown.
  if (linked.isEmpty || created == SignInMethod.email) return created;
  if (linked.contains(created.name)) return created;
  for (final method in const [SignInMethod.apple, SignInMethod.google]) {
    if (linked.contains(method.name)) return method;
  }
  if (email != null && email.trim().isNotEmpty) return SignInMethod.email;
  return created;
}

/// The signed-in account as the account pages need it, available in the
/// first frame (from the restored session, no request).
@immutable
class AccountIdentity {
  const AccountIdentity({
    required this.userId,
    required this.email,
    required this.method,
  });

  final String userId;
  final String email;
  final SignInMethod method;

  @override
  bool operator ==(Object other) =>
      other is AccountIdentity &&
      other.userId == userId &&
      other.email == email &&
      other.method == method;

  @override
  int get hashCode => Object.hash(userId, email, method);
}

/// The signed-in account, or null when signed out. Follows every auth event
/// (an email change arrives as `userUpdated`). Overridden in tests.
final accountIdentityProvider = Provider<AccountIdentity?>((ref) {
  final user =
      ref.watch(authUserProvider).valueOrNull ??
      SupabaseService.instance.currentUser;
  if (user == null) return null;
  return AccountIdentity(
    userId: user.id,
    email: user.email ?? '',
    method: signInMethodOf(
      appMetadata: user.appMetadata,
      identityProviders: user.identities?.map((i) => i.provider),
      email: user.email,
    ),
  );
});

/// Name and photo of the account (Konzept 18 §4.4): the name from the
/// device cache in the first frame, then from `users`; the photo URL once
/// the profile is loaded (the image itself comes from the disk cache).
@immutable
class AccountProfile {
  const AccountProfile({this.displayName, this.avatarUrl});

  final String? displayName;
  final String? avatarUrl;

  @override
  bool operator ==(Object other) =>
      other is AccountProfile &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl;

  @override
  int get hashCode => Object.hash(displayName, avatarUrl);
}

/// The profile of the signed-in account. Overridden in tests.
final accountProfileProvider = Provider<AccountProfile>((ref) {
  final cached = ref.watch(cachedUserProfileProvider);
  final user = ref.watch(currentUserProvider).valueOrNull;
  return AccountProfile(
    displayName: user?.displayName ?? cached?.displayName,
    avatarUrl: user?.avatarUrl,
  );
});

/// Whether an email account has a password (Konzept 18 §7.1, F-17-01).
enum PasswordState { unknown, set, notSet }

/// Writes name and photo (Profil bearbeiten). Implementations refresh the
/// profile providers after a change.
abstract class ProfileEditor {
  /// `users.display_name` and the auth metadata.
  Future<void> saveName(String name);

  /// Uploads a square JPEG to the bucket `profile-pictures`; returns the URL.
  Future<String> uploadPhoto(String filePath);

  /// Deletes the stored photo and clears `users.avatar_url`.
  Future<void> removePhoto();
}

final profileEditorProvider = Provider<ProfileEditor>(
  (ref) => SupabaseProfileEditor(ref),
);

/// Password and email of an email account (Konzept 18 §7.1).
abstract class AccountSecurityService {
  /// Asks the server; [PasswordState.unknown] when it cannot tell.
  Future<PasswordState> passwordState();

  /// Saves a new password for the signed-in account.
  Future<void> updatePassword(String password);

  /// Sends the 6-digit code to [newEmail].
  Future<void> requestEmailChange(String newEmail);

  /// Checks the code; the account has the new address afterwards.
  Future<void> verifyEmailChange(String newEmail, String code);
}

final accountSecurityProvider = Provider<AccountSecurityService>(
  (ref) => SupabaseAccountSecurity(ref),
);

/// The password state of the signed-in account, asked once per account.
final passwordStateProvider = FutureProvider<PasswordState>((ref) async {
  final identity = ref.watch(accountIdentityProvider);
  if (identity == null || identity.method != SignInMethod.email) {
    return PasswordState.unknown;
  }
  return ref.watch(accountSecurityProvider).passwordState();
});

/// A password was saved in this session (shows "Festgelegt" at once).
final passwordSavedProvider = StateProvider<bool>((ref) {
  ref.watch(accountIdentityProvider.select((i) => i?.userId));
  return false;
});

/// A fresh sign-in, the condition for deleting the account (Konzept 18
/// §7.3: under 5 minutes old). For Apple the identity token is the proof the
/// server verifies; the authorization code is only used to revoke the Apple
/// token afterwards.
@immutable
class ReauthProof {
  const ReauthProof({
    required this.method,
    required this.at,
    this.appleAuthorizationCode,
    this.appleIdentityToken,
    this.appleNonce,
  });

  final SignInMethod method;
  final DateTime at;
  final String? appleAuthorizationCode;

  /// The server verifies it against Apple's keys as the proof of a fresh
  /// Apple sign-in.
  final String? appleIdentityToken;

  /// The raw nonce whose sha256 went to Apple; the server checks it against
  /// the token's `nonce` claim.
  final String? appleNonce;

  /// How long a proof counts as fresh.
  static const Duration maxAge = Duration(minutes: 5);

  bool isFresh(DateTime now) => now.difference(at) < maxAge;
}

/// The person confirmed with a different account than the one to delete.
class AccountMismatchException implements Exception {
  const AccountMismatchException();
}

/// `delete-account` answered with an error; nothing was deleted.
class AccountDeletionFailed implements Exception {
  const AccountDeletionFailed(this.reason);

  final String reason;

  @override
  String toString() => 'AccountDeletionFailed($reason)';
}

/// The server refused with 403 `reauth_required`: the sign-in was too old or
/// the Apple token was rejected. Confirming again fixes it; nothing was
/// deleted.
class AccountReauthRequired extends AccountDeletionFailed {
  const AccountReauthRequired() : super('reauth required');
}

/// JSON body for `delete-account`: Apple sends its identity token and code,
/// Google and email only the method.
Map<String, dynamic> deleteAccountRequestBody(ReauthProof proof) => {
  'method': proof.method.name,
  if (proof.appleIdentityToken != null)
    'apple_identity_token': proof.appleIdentityToken,
  if (proof.appleNonce != null) 'apple_nonce': proof.appleNonce,
  if (proof.appleAuthorizationCode != null)
    'apple_authorization_code': proof.appleAuthorizationCode,
};

/// Maps a non-2xx answer of `delete-account` to the error to throw. [details]
/// is a decoded map or a raw string.
AccountDeletionFailed accountDeletionErrorFrom(int status, Object? details) {
  Object? decoded = details;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } catch (_) {}
  }
  if (status == 403 &&
      decoded is Map &&
      decoded['error'] == 'reauth_required') {
    return const AccountReauthRequired();
  }
  return AccountDeletionFailed('status $status');
}

/// One `delete-account` call. The 200 can get lost after the server deleted
/// everything, so after a 401, a 5xx or a transport error [probeUser] asks
/// the server for the user: `user_not_found` means the account is gone and
/// this returns normally. Any other probe outcome throws the mapped error.
Future<void> runAccountDeletion({
  required ReauthProof proof,
  required Future<FunctionResponse> Function(Map<String, dynamic> body) invoke,
  required Future<void> Function() probeUser,
}) async {
  Future<bool> accountIsGone() async {
    try {
      await probeUser();
    } on AuthException catch (e) {
      return e.code == 'user_not_found';
    } catch (_) {}
    return false;
  }

  final AccountDeletionFailed failure;
  try {
    final response = await invoke(deleteAccountRequestBody(proof));
    final data = response.data;
    if (response.status == 200 && data is Map && data['ok'] == true) return;
    failure = AccountDeletionFailed('status ${response.status}');
  } on FunctionException catch (e) {
    final mapped = accountDeletionErrorFrom(e.status, e.details);
    if (e.status != 401 && e.status < 500) throw mapped;
    if (await accountIsGone()) return;
    throw mapped;
  } catch (e) {
    if (await accountIsGone()) return;
    throw AccountDeletionFailed('request failed: ${e.runtimeType}');
  }
  throw failure;
}

/// Everything "Konto löschen" needs from the server (Konzept 18 §7.3,
/// E18-09). The default implementation calls the Edge Function
/// `delete-account` (`supabase/functions/delete-account/`), which fails
/// until the owner deployed it (docs/finish/OWNER.md §8). Tests override
/// [accountDeletionProvider] with a fake.
abstract class AccountDeletionService {
  /// Apple or Google confirmation sheet. Null when the person closed it;
  /// throws [AccountMismatchException] for another account.
  Future<ReauthProof?> confirmWithProvider(SignInMethod method);

  /// Email accounts: sends a code to [email].
  Future<void> sendCode(String email);

  /// Email accounts: checks the code.
  Future<ReauthProof> verifyCode(String email, String code);

  /// Deletes the account in one server call. Throws when anything failed;
  /// then nothing was deleted (one transaction).
  Future<void> deleteAccount(ReauthProof proof);
}

final accountDeletionProvider = Provider<AccountDeletionService>(
  (ref) => SupabaseAccountDeletion(ref),
);

/// Signing out and the local clean-up (Konzept 18 §7.2, K18-09).
abstract class AccountSession {
  /// Removes this device's push token, signs out (locally even when the
  /// server is not reachable) and deletes the account-bound local values.
  Future<void> signOut();

  /// After `delete-account`: drops the session locally and deletes the
  /// account-bound local values.
  Future<void> finishDeletion();
}

final accountSessionProvider = Provider<AccountSession>(
  (ref) => DefaultAccountSession(ref),
);

/// The clock of the account pages (proof age). Tests move it.
final accountClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Apple's subscription management ("Abo verwalten", Konzept 18 §7.3).
/// Overridden in tests.
final manageSubscriptionsProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      await launchUrl(
        Uri.parse('https://apps.apple.com/account/subscriptions'),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('[ACCOUNT] subscriptions not opened: ${e.runtimeType}');
    }
  },
);
