import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/utils/server_features.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const function = 'get_public_profiles';

  bool missing(Object error, {String name = function}) =>
      isMissingServerFunction(error, function: name);

  group('isMissingServerFunction', () {
    test('true for PGRST202 (not in the schema cache)', () {
      expect(
        missing(
          const PostgrestException(
            message:
                'Could not find the function public.get_public_profiles(p_ids) in the schema cache',
            code: 'PGRST202',
          ),
        ),
        isTrue,
      );
    });

    test('true for PGRST202 whatever the message says', () {
      expect(
        missing(const PostgrestException(message: 'x', code: 'PGRST202')),
        isTrue,
      );
    });

    test('true for 42883 that names the function', () {
      expect(
        missing(
          const PostgrestException(
            message:
                'function public.get_public_profiles(uuid[]) does not exist',
            code: '42883',
          ),
        ),
        isTrue,
      );
    });

    test('42883 is matched case-insensitively', () {
      expect(
        missing(
          const PostgrestException(
            message: 'Function PUBLIC.GET_PUBLIC_PROFILES(uuid[]) missing',
            code: '42883',
          ),
        ),
        isTrue,
      );
    });

    test('false for a 42883 about another function (inside a trigger)', () {
      expect(
        missing(
          const PostgrestException(
            message: 'function public.g8_check_owner(uuid) does not exist',
            code: '42883',
          ),
        ),
        isFalse,
      );
      expect(
        missing(const PostgrestException(message: 'x', code: '42883')),
        isFalse,
      );
    });

    test('true for the message alone when it names the function', () {
      expect(
        missing(
          const PostgrestException(
            message:
                'Could Not Find The Function public.get_public_profiles() in cache',
            code: '404',
          ),
        ),
        isTrue,
      );
    });

    test('false for "could not find the function" about another function', () {
      expect(
        missing(
          const PostgrestException(
            message: 'Could not find the function public.other() in cache',
            code: '404',
          ),
        ),
        isFalse,
      );
      expect(
        missing(
          const PostgrestException(
            message: 'Could not find the function public.other() in cache',
            code: '404',
          ),
          name: 'other',
        ),
        isTrue,
      );
    });

    test('false for a message that only names the function', () {
      expect(
        missing(
          const PostgrestException(
            message: 'get_public_profiles failed',
            code: '500',
          ),
        ),
        isFalse,
      );
    });

    test('false for refusals, server faults and other errors', () {
      for (final code in ['42501', 'P0001', '500', 'PGRST301', '23505']) {
        expect(
          missing(PostgrestException(message: 'too_many_attempts', code: code)),
          isFalse,
          reason: code,
        );
        expect(
          missing(
            PostgrestException(
              message: 'get_public_profiles: boom',
              code: code,
            ),
          ),
          isFalse,
          reason: code,
        );
      }
      expect(missing(const PostgrestException(message: 'x')), isFalse);
      expect(missing(Exception('boom')), isFalse);
      expect(missing(StateError('boom')), isFalse);
      expect(missing(const SocketException('offline')), isFalse);
    });
  });
}
