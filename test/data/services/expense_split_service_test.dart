import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:shoply/data/services/expense_split_service.dart';

import 'shopping_history_service_test.dart' show prodTripColumns;

/// `expense_splits` on production (27.11.2026, no `b_trip_checkout`).
const prodSplitColumns = {
  'id',
  'history_id',
  'user_id',
  'participant_name',
  'amount',
  'is_paid',
  'paid_at',
  'created_at',
  'updated_at',
};

/// A split backend without a server; [rpcMissing] answers like a database
/// without the migration `b_trip_checkout`. [prodSchema] also refuses every
/// write of a column production does not have (42703).
class FakeSplitBackend implements SplitBackend {
  FakeSplitBackend({bool rpcMissing = false, this.prodSchema = false})
    : rpcMissing = rpcMissing || prodSchema;

  bool rpcMissing;
  final bool prodSchema;
  bool failPaid = false;
  final log = <String>[];
  final rpcShares = <List<Map<String, dynamic>>>[];
  String? rpcMode;
  List<Map<String, dynamic>> openRows = [];

  /// `open_split_shares` fails with this (else [rpcMissing] decides).
  Object? openSharesError;

  /// What the fallback writes (rows inserted, trip payment values).
  final insertedRows = <Map<String, dynamic>>[];
  final paymentWrites = <Map<String, dynamic>>[];

  /// Rows of the two older "Offene Beträge" queries.
  List<Map<String, dynamic>> paidByMeRows = [];
  List<Map<String, dynamic>> myUnpaidRows = [];

  static const _missing = PostgrestException(
    message: 'Could not find the function public.save_trip_split',
    code: 'PGRST202',
  );

  void _checkColumns(Iterable<String> keys, Set<String> allowed) {
    if (!prodSchema) return;
    for (final key in keys) {
      if (!allowed.contains(key)) {
        throw PostgrestException(
          message: 'column "$key" does not exist',
          code: '42703',
        );
      }
    }
  }

  Map<String, dynamic> _row(Map<String, dynamic> s, int i) => {
    'id': 'n$i',
    'history_id': 'trip',
    'user_id': s['user_id'],
    'participant_name': s['participant_name'],
    'amount': s['amount'],
    'is_paid': s['is_paid'] ?? false,
    'created_at': '2026-11-09T10:00:00Z',
    'updated_at': '2026-11-09T10:00:00Z',
    'position': i,
    'split_mode': rpcMode ?? 'custom',
  };

  @override
  String? get currentUserId => 'me';

  @override
  Future<List<Map<String, dynamic>>> saveSplitRpc({
    required String historyId,
    required double totalCost,
    required String? paidByUserId,
    required String? paidByName,
    required String splitMode,
    required List<Map<String, dynamic>> shares,
  }) async {
    log.add('rpc');
    if (rpcMissing) throw _missing;
    rpcMode = splitMode;
    rpcShares.add(shares);
    return [for (var i = 0; i < shares.length; i++) _row(shares[i], i)];
  }

  @override
  Future<List<String>> splitIds(String historyId) async {
    log.add('select');
    return ['old1', 'old2'];
  }

  @override
  Future<List<Map<String, dynamic>>> insertSplits(
    List<Map<String, dynamic>> rows,
  ) async {
    log.add('insert');
    for (final row in rows) {
      _checkColumns(row.keys, prodSplitColumns);
    }
    insertedRows.addAll(rows);
    return [for (var i = 0; i < rows.length; i++) _row(rows[i], i)];
  }

  @override
  Future<void> updateTripPayment(
    String historyId,
    Map<String, dynamic> values,
  ) async {
    log.add('trip');
    _checkColumns(values.keys, prodTripColumns);
    paymentWrites.add(values);
  }

  @override
  Future<void> deleteSplits(List<String> ids) async =>
      log.add('delete ${ids.join(',')}');

  /// Set: `clear_trip_split` refuses with this error.
  Object? clearError;

  @override
  Future<void> clearSplitRpc({
    required String historyId,
    required double? totalCost,
    required String? paidByUserId,
    required String? paidByName,
  }) async {
    log.add('clear $totalCost');
    if (rpcMissing) throw _missing;
    if (clearError != null) throw clearError!;
  }

  @override
  Future<Map<String, dynamic>> updatePaid(String splitId, bool isPaid) async {
    if (failPaid) throw Exception('offline');
    return _row({
      'user_id': 'lena',
      'participant_name': 'Lena',
      'amount': 3.33,
      'is_paid': isPaid,
    }, 0);
  }

  @override
  Future<List<Map<String, dynamic>>> openSharesRpc() async {
    if (openSharesError case final e?) throw e;
    if (rpcMissing) throw _missing;
    return openRows;
  }

  @override
  Future<List<Map<String, dynamic>>> tripsPaidBy(String userId) async =>
      paidByMeRows;

  @override
  Future<List<Map<String, dynamic>>> unpaidSharesOf(String userId) async =>
      myUnpaidRows;
}

void main() {
  const participants = [
    SplitShare(userId: 'me', participantName: 'Jannis', amount: 0),
    SplitShare(userId: 'lena', participantName: 'Lena', amount: 0),
    SplitShare(participantName: 'Tom', amount: 0),
  ];

  test('saves through save_trip_split with the mode and cents', () async {
    final backend = FakeSplitBackend();
    final service = ExpenseSplitService.withBackend(backend);

    final splits = await service.saveSplit(
      historyId: 'trip',
      totalCents: 1000,
      participants: participants,
      shareCents: const [334, 333, 333],
      equal: true,
    );

    expect(backend.log, ['rpc'], reason: 'no insert-then-delete');
    expect(backend.rpcMode, 'equal');
    expect([for (final s in backend.rpcShares.single) s['amount']], [
      3.34,
      3.33,
      3.33,
    ]);
    expect(splits.map((s) => s.position), [0, 1, 2]);
    expect(splits.first.splitMode, 'equal');
  });

  test('refuses shares that do not add up', () {
    final service = ExpenseSplitService.withBackend(FakeSplitBackend());
    expect(
      () => service.saveSplit(
        historyId: 'trip',
        totalCents: 1000,
        participants: participants,
        shareCents: const [333, 333, 333],
        equal: true,
      ),
      throwsArgumentError,
    );
  });

  test('without the migration: inserts first, deletes the old rows last', () async {
    final backend = FakeSplitBackend(rpcMissing: true);
    final splits = await ExpenseSplitService.withBackend(backend).saveSplit(
      historyId: 'trip',
      totalCents: 1000,
      participants: participants,
      shareCents: const [334, 333, 333],
      equal: true,
    );

    expect(backend.log, ['rpc', 'select', 'insert', 'trip', 'delete old1,old2']);
    expect(splits, hasLength(3));
    expect(splits.first.isPaid, isTrue, reason: "the payer's own share");
    expect(splits[1].isPaid, isFalse);
  });

  test('I3: clearing a first split restores the amount via clear_trip_split', () async {
    final backend = FakeSplitBackend();
    await ExpenseSplitService.withBackend(backend).clearSplit('trip', totalCents: 1000);
    expect(backend.log, ['clear 10.0']);
  });

  test('I3: without clear_trip_split the rows go and the amount comes back', () async {
    final backend = FakeSplitBackend(rpcMissing: true);
    await ExpenseSplitService.withBackend(backend).clearSplit('trip', totalCents: null);
    expect(backend.log, ['clear null', 'select', 'delete old1,old2', 'trip']);
  });

  test('I3: a refusal of clear_trip_split is thrown, nothing else runs', () async {
    final backend = FakeSplitBackend()
      ..clearError = const PostgrestException(message: 'not a member', code: '42501');
    await expectLater(
      ExpenseSplitService.withBackend(backend).clearSplit('trip', totalCents: 1000),
      throwsA(isA<PostgrestException>()),
    );
    expect(backend.log, ['clear 10.0']);
  });

  test('setPaid never throws: null when it was not saved', () async {
    final backend = FakeSplitBackend()..failPaid = true;
    final service = ExpenseSplitService.withBackend(backend);
    expect(await service.setPaid('s1', true), isNull);

    backend.failPaid = false;
    final saved = await service.setPaid('s1', true);
    expect(saved?.isPaid, isTrue);
  });

  test('open shares come from open_split_shares in cents', () async {
    final backend = FakeSplitBackend()
      ..openRows = [
        {
          'split_id': 's1',
          'history_id': 'trip',
          'user_id': 'lena',
          'participant_name': 'Lena',
          'amount': 3.33,
          'is_paid': false,
          'paid_at': null,
          'split_position': 1,
          'list_id': 'l1',
          'list_name': 'WG',
          'completed_at': '2026-11-09T10:00:00Z',
          'total_cost': 10.0,
          'paid_by_user_id': 'me',
          'paid_by_name': null,
          'store_chain': 'lidl',
        },
      ];
    final shares = await ExpenseSplitService.withBackend(backend).getOpenShares();
    expect(shares.single.amountCents, 333);
    expect(shares.single.totalCostCents, 1000);
    expect(shares.single.isOwedTo('me'), isTrue);
    expect(shares.single.isOwedBy('me'), isFalse);
  });

  group('on the production schema (no b_trip_checkout)', () {
    test('save_trip_split missing: rows and trip get existing columns only', () async {
      final backend = FakeSplitBackend(prodSchema: true);
      final splits = await ExpenseSplitService.withBackend(backend).saveSplit(
        historyId: 'trip',
        totalCents: 1000,
        participants: participants,
        shareCents: const [334, 333, 333],
        equal: true,
        paidByName: null,
      );

      expect(splits, hasLength(3));
      expect(backend.insertedRows, hasLength(3));
      for (final row in backend.insertedRows) {
        expect(prodSplitColumns.containsAll(row.keys), isTrue, reason: '$row');
      }
      expect(backend.paymentWrites.single, {
        'total_cost': 10.0,
        'paid_by_user_id': 'me',
        'paid_by_name': null,
      });
      expect(backend.log.last, 'delete old1,old2');
    });

    test('clear_trip_split missing: deletes the rows, puts amount and payer back', () async {
      final backend = FakeSplitBackend(prodSchema: true);
      await ExpenseSplitService.withBackend(backend).clearSplit(
        'trip',
        totalCents: 1250,
        paidByUserId: 'me',
      );
      expect(backend.log, ['clear 12.5', 'select', 'delete old1,old2', 'trip']);
      expect(backend.paymentWrites.single, {
        'total_cost': 12.5,
        'paid_by_user_id': 'me',
        'paid_by_name': null,
      });
    });

    for (final code in ['PGRST202', '42703']) {
      test('open_split_shares failing with $code: the two older queries', () async {
        final backend = FakeSplitBackend()
          ..openSharesError = PostgrestException(message: 'missing', code: code)
          ..paidByMeRows = [
            {
              'id': 'trip-1',
              'list_name': 'WG',
              'completed_at': '2026-11-09T10:00:00Z',
              'total_cost': 10.0,
              'paid_by_user_id': 'me',
              'paid_by_name': null,
              'splits': [
                _split('s-me', 'trip-1', user: 'me', paid: true),
                _split('s-lena', 'trip-1', user: 'lena'),
                _split('s-tom', 'trip-1', name: 'Tom'),
              ],
            },
          ]
          ..myUnpaidRows = [
            {
              ..._split('s-mine', 'trip-2', user: 'me', cents: 1730),
              'trip': {
                'id': 'trip-2',
                'list_name': 'Party',
                'completed_at': '2026-11-08T10:00:00Z',
                'total_cost': 34.6,
                'paid_by_user_id': 'lena',
                'paid_by_name': 'Lena',
              },
            },
          ];

        final shares = await ExpenseSplitService.withBackend(
          backend,
        ).getOpenShares();

        expect(
          [for (final s in shares) (s.splitId, s.amountCents)],
          [('s-lena', 333), ('s-tom', 333), ('s-mine', 1730)],
        );
        expect(shares[0].isOwedTo('me'), isTrue);
        expect(shares[2].isOwedBy('me'), isTrue);
        expect(shares[2].listName, 'Party');
      });
    }

    test('a refusal of open_split_shares is thrown', () async {
      final backend = FakeSplitBackend()
        ..openSharesError = const PostgrestException(
          message: 'no',
          code: '42501',
        );
      await expectLater(
        ExpenseSplitService.withBackend(backend).getOpenShares(),
        throwsA(isA<PostgrestException>()),
      );
    });
  });
}

Map<String, dynamic> _split(
  String id,
  String historyId, {
  String? user,
  String? name,
  int cents = 333,
  bool paid = false,
}) => {
  'id': id,
  'history_id': historyId,
  'user_id': user,
  'participant_name': name ?? user ?? '',
  'amount': cents / 100,
  'is_paid': paid,
  'paid_at': null,
  'created_at': '2026-11-09T10:00:00Z',
  'updated_at': '2026-11-09T10:00:00Z',
};
