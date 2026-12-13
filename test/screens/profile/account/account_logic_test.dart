import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/presentation/screens/lists/widgets/share_members.dart';
import 'package:shoply/presentation/screens/profile/account/account_backend.dart';
import 'package:shoply/presentation/screens/profile/account/account_local_data.dart';
import 'package:shoply/presentation/screens/profile/account/account_search.dart';
import 'package:shoply/presentation/screens/profile/account/account_widgets.dart';
import 'package:shoply/presentation/screens/profile/account/deletion_summary.dart';
import 'package:shoply/presentation/screens/profile/account/profile_edit_controller.dart';
import 'package:shoply/routes/route_paths.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

ShoppingListModel _list(String id, String owner, {bool shared = false}) {
  final now = DateTime(2026, 11, 7);
  return ShoppingListModel(
    id: id,
    name: id,
    ownerId: owner,
    isShared: shared,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('sign-out clean-up (§7.2, K18-09)', () {
    test(
      'keeps Darstellung, Sprache and device facts, drops the rest',
      () async {
        SharedPreferences.setMockInitialValues({
          'theme_mode': 'dark',
          'language': 'de',
          'onboarding_complete_v1': true,
          'notif_permission_prompted_v1': true,
          'app_review_open_count': 7,
          'app_flags_v1': '{}',
          'app_modules_v1': '{"calories":true}',
          'calorie_tracking_enabled': true,
          'tips_state_v1': '{}',
          'offers_zip_code_v2': '79098',
          'subscription_status': true,
          'avo_pro_hint_shown_at': '2026-11-01',
          'pinned_list_u1': 'w',
          'onb_draft_v2': '{}',
          'password_reset_pending': true,
          'cal_write_queue_v1': '[]',
          'show_article_images': false,
          'notif_shopping_started': false,
          'setp_notif_time_restock': '9:00',
          'notif_master_enabled': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final removed = await clearAccountBoundPreferences(prefs);
        expect(prefs.getKeys(), {
          'theme_mode',
          'language',
          'onboarding_complete_v1',
          'notif_permission_prompted_v1',
          'app_review_open_count',
          'app_flags_v1',
        });
        expect(removed, contains('app_modules_v1'));
        expect(removed, contains('offers_zip_code_v2'));
        expect(removed, contains('subscription_status'));
        expect(removed, contains('tips_state_v1'));
        expect(removed, contains('notif_shopping_started'));
        expect(removed, contains('setp_notif_time_restock'));
      },
    );
  });

  group('identity', () {
    test('sign-in method from app_metadata', () {
      expect(
        signInMethodFromMetadata({'provider': 'apple'}),
        SignInMethod.apple,
      );
      expect(
        signInMethodFromMetadata({'provider': 'google'}),
        SignInMethod.google,
      );
      expect(
        signInMethodFromMetadata({'provider': 'email'}),
        SignInMethod.email,
      );
      expect(signInMethodFromMetadata(null), SignInMethod.email);
    });

    test('F9: a method whose identity is gone is not used to confirm', () {
      const apple = {'provider': 'apple'};
      // Linked as created, or unknown: as before.
      expect(
        signInMethodOf(appMetadata: apple, identityProviders: ['apple']),
        SignInMethod.apple,
      );
      expect(signInMethodOf(appMetadata: apple), SignInMethod.apple);
      // Apple identity gone: another linked identity, else an email code.
      expect(
        signInMethodOf(
          appMetadata: apple,
          identityProviders: ['google', 'email'],
          email: 'a@b.de',
        ),
        SignInMethod.google,
      );
      expect(
        signInMethodOf(
          appMetadata: apple,
          identityProviders: ['email'],
          email: 'a@b.de',
        ),
        SignInMethod.email,
      );
      expect(
        signInMethodOf(
          appMetadata: {'provider': 'google'},
          identityProviders: ['email'],
          email: 'a@b.de',
        ),
        SignInMethod.email,
      );
      // No identities in the session means unknown: stays.
      expect(
        signInMethodOf(
          appMetadata: apple,
          identityProviders: const [],
          email: 'a@b.de',
        ),
        SignInMethod.apple,
      );
      // Nothing better known: stays.
      expect(
        signInMethodOf(appMetadata: apple, identityProviders: ['phone']),
        SignInMethod.apple,
      );
      // Email accounts stay email, even with Apple linked later.
      expect(
        signInMethodOf(
          appMetadata: {'provider': 'email'},
          identityProviders: ['email', 'apple'],
          email: 'a@b.de',
        ),
        SignInMethod.email,
      );
    });

    test('emails break after @ and dots only', () {
      expect(breakableEmail('a.b@c.de'), 'a.​b@​c.​de');
    });

    test('a proof is fresh for 5 minutes', () {
      final at = DateTime(2026, 11, 7, 10);
      final proof = ReauthProof(method: SignInMethod.apple, at: at);
      expect(proof.isFresh(at.add(const Duration(minutes: 4))), isTrue);
      expect(proof.isFresh(at.add(const Duration(minutes: 5))), isFalse);
    });
  });

  group('display name (§4.3)', () {
    test('2 to 40 characters after trimming', () {
      expect(isValidDisplayName(' J '), isFalse);
      expect(isValidDisplayName('Jo'), isTrue);
      expect(isValidDisplayName('  Jannis D.  '), isTrue);
      expect(isValidDisplayName('A' * 40), isTrue);
      expect(isValidDisplayName('A' * 41), isFalse);
      // An emoji counts as one character.
      expect(isValidDisplayName('👍👍'), isTrue);
    });
  });

  group('photo (§4.3)', () {
    test('crops a landscape photo to a centred 512 px square JPEG', () {
      final source = img.Image(width: 900, height: 600);
      final bytes = Uint8List.fromList(img.encodePng(source));
      final out = img.decodeJpg(squareProfileJpeg(bytes))!;
      expect(out.width, kProfilePhotoSide);
      expect(out.height, kProfilePhotoSide);
    });

    test('rejects data that is not an image', () {
      expect(
        () => squareProfileJpeg(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    });
  });

  group('deletion summary (§7.3, F18-08)', () {
    test('own, handed over and left lists', () {
      final members = {
        'shared': [
          ListMember(
            userId: 'u1',
            name: 'Jannis',
            isOwner: true,
            joinedAt: DateTime(2026, 1, 1),
          ),
          ListMember(
            userId: 'mia',
            name: 'Mia',
            joinedAt: DateTime(2026, 5, 1),
          ),
          ListMember(
            userId: 'lena',
            name: 'Lena',
            joinedAt: DateTime(2026, 2, 1),
          ),
        ],
        'alone': [const ListMember(userId: 'u1', name: 'J', isOwner: true)],
      };
      final sorted = sortListsForDeletion(
        userId: 'u1',
        lists: [
          _list('plain', 'u1'),
          _list('alone', 'u1', shared: true),
          _list('shared', 'u1', shared: true),
          _list('unknown', 'u1', shared: true),
          _list('foreign', 'lena', shared: true),
        ],
        membersOf: (list) => members[list.id],
      );
      expect(sorted.own, 2);
      expect(sorted.left, 1);
      expect(sorted.handovers, const [
        ListHandover(listName: 'shared', memberName: 'Lena'),
        ListHandover(listName: 'unknown'),
      ]);
    });

    test('unknown join dates come last', () {
      final heir = firstJoined([
        const ListMember(userId: 'a', name: 'A'),
        ListMember(userId: 'b', name: 'B', joinedAt: DateTime(2026, 3, 1)),
      ]);
      expect(heir.userId, 'b');
    });
  });

  group('search entries (§3.5)', () {
    test('every key exists in both languages', () {
      final keys = <String>{
        for (final e in accountSearchEntries) ...[
          e.titleKey,
          ...e.pathKeys,
          ...e.keywordsKeys,
        ],
      };
      for (final key in keys) {
        expect(AppTranslations.get(key, 'en'), isNot(key), reason: key);
        expect(AppTranslations.get(key, 'de'), isNot(key), reason: key);
      }
    });

    test('rows point to their pages; "löschen" finds both places', () {
      for (final e in accountSearchEntries) {
        expect([
          RoutePaths.settingsProfile,
          RoutePaths.settingsAccount,
        ], contains(e.route));
        final row = e.rowId;
        if (row == null) continue;
        expect(
          row.startsWith(
            e.route == RoutePaths.settingsProfile ? 'profile.' : 'account.',
          ),
          isTrue,
          reason: row,
        );
      }
      final deleteHits = accountSearchEntries.where(
        (e) => e.keywordsKeys.any(
          (k) => AppTranslations.get(k, 'de').contains('löschen'),
        ),
      );
      expect(deleteHits.map((e) => e.rowId), {
        ProfileEditRows.photo,
        AccountRows.delete,
      });
    });
  });

  group('delete-account contract', () {
    final at = DateTime(2026, 11, 28);

    test('request body: Apple sends token and code', () {
      final body = deleteAccountRequestBody(
        ReauthProof(
          method: SignInMethod.apple,
          at: at,
          appleAuthorizationCode: 'code',
          appleIdentityToken: 'token',
          appleNonce: 'nonce',
        ),
      );
      expect(body, {
        'method': 'apple',
        'apple_identity_token': 'token',
        'apple_nonce': 'nonce',
        'apple_authorization_code': 'code',
      });
    });

    test('request body: Google and email send only the method', () {
      expect(
        deleteAccountRequestBody(
          ReauthProof(method: SignInMethod.google, at: at),
        ),
        {'method': 'google'},
      );
      expect(
        deleteAccountRequestBody(
          ReauthProof(method: SignInMethod.email, at: at),
        ),
        {'method': 'email'},
      );
    });

    test('error mapping: 403 reauth_required, map or string details', () {
      expect(
        accountDeletionErrorFrom(403, {
          'ok': false,
          'error': 'reauth_required',
        }),
        isA<AccountReauthRequired>(),
      );
      expect(
        accountDeletionErrorFrom(403, '{"ok":false,"error":"reauth_required"}'),
        isA<AccountReauthRequired>(),
      );
    });

    test('error mapping: everything else stays a plain failure', () {
      for (final error in [
        accountDeletionErrorFrom(403, {'error': 'other'}),
        accountDeletionErrorFrom(403, null),
        accountDeletionErrorFrom(500, {'error': 'delete_failed'}),
        accountDeletionErrorFrom(401, 'not json'),
      ]) {
        expect(error, isNot(isA<AccountReauthRequired>()));
        expect(error, isA<AccountDeletionFailed>());
      }
      expect(accountDeletionErrorFrom(500, null).reason, 'status 500');
    });
  });

  group('runAccountDeletion (lost 200, I3)', () {
    final proof = ReauthProof(
      method: SignInMethod.apple,
      at: DateTime(2026, 11, 28),
      appleIdentityToken: 'token',
    );
    const goneProbe = AuthException(
      'User from sub claim in JWT does not exist',
      statusCode: '403',
      code: 'user_not_found',
    );

    var probes = 0;
    setUp(() => probes = 0);

    Future<void> run(
      Future<FunctionResponse> Function(Map<String, dynamic>) invoke,
      Future<void> Function() probe,
    ) => runAccountDeletion(
      proof: proof,
      invoke: invoke,
      probeUser: () {
        probes++;
        return probe();
      },
    );

    Future<void> foundUser() async {}

    test('200 ok returns', () async {
      await run(
        (_) async => FunctionResponse(status: 200, data: {'ok': true}),
        foundUser,
      );
      expect(probes, 0);
    });

    test('403 reauth_required throws AccountReauthRequired', () async {
      await expectLater(
        run(
          (_) async => throw const FunctionException(
            status: 403,
            details: {'ok': false, 'error': 'reauth_required'},
          ),
          foundUser,
        ),
        throwsA(isA<AccountReauthRequired>()),
      );
      expect(probes, 0);
    });

    test('500 and the user is gone: returns', () async {
      await run(
        (_) async => throw const FunctionException(status: 500),
        () async => throw goneProbe,
      );
    });

    test('401 and the user is gone: returns', () async {
      await run(
        (_) async => throw const FunctionException(status: 401),
        () async => throw goneProbe,
      );
    });

    test('500 and the user still exists: fails', () {
      expect(
        run((_) async => throw const FunctionException(status: 500), foundUser),
        throwsA(isA<AccountDeletionFailed>()),
      );
    });

    test('session_not_found does not count as deleted', () {
      expect(
        run(
          (_) async => throw const FunctionException(status: 500),
          () async => throw const AuthException('x', code: 'session_not_found'),
        ),
        throwsA(isA<AccountDeletionFailed>()),
      );
    });

    test('transport error and probe offline: fails', () {
      expect(
        run(
          (_) async => throw http.ClientException('offline'),
          () async => throw http.ClientException('offline'),
        ),
        throwsA(isA<AccountDeletionFailed>()),
      );
    });

    test('transport error and the user is gone: returns', () async {
      await run(
        (_) async => throw http.ClientException('lost'),
        () async => throw goneProbe,
      );
    });

    test('200 without ok true fails', () async {
      await expectLater(
        run(
          (_) async => FunctionResponse(status: 200, data: {'ok': false}),
          foundUser,
        ),
        throwsA(isA<AccountDeletionFailed>()),
      );
      expect(probes, 0);
    });
  });
}
