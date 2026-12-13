import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/utils/server_features.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('isMissingServerFunction', () {
    test('true for PGRST202 (not in the schema cache)', () {
      expect(
        isMissingServerFunction(
          const PostgrestException(
            message:
                'Could not find the function public.get_public_profiles(p_ids) in the schema cache',
            code: 'PGRST202',
          ),
        ),
        isTrue,
      );
    });

    test('true for 42883 (undefined function)', () {
      expect(
        isMissingServerFunction(
          const PostgrestException(message: 'x', code: '42883'),
        ),
        isTrue,
      );
    });

    test('true for the message alone, any case', () {
      expect(
        isMissingServerFunction(
          const PostgrestException(
            message: 'Could Not Find The Function public.x() in cache',
            code: '404',
          ),
        ),
        isTrue,
      );
    });

    test('false for refusals, server faults and other errors', () {
      for (final code in ['42501', 'P0001', '500', 'PGRST301', '23505']) {
        expect(
          isMissingServerFunction(
            PostgrestException(message: 'too_many_attempts', code: code),
          ),
          isFalse,
          reason: code,
        );
      }
      expect(
        isMissingServerFunction(const PostgrestException(message: 'x')),
        isFalse,
      );
      expect(isMissingServerFunction(Exception('boom')), isFalse);
      expect(isMissingServerFunction(StateError('boom')), isFalse);
      expect(
        isMissingServerFunction(const SocketException('offline')),
        isFalse,
      );
    });
  });
}
