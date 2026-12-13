import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/app_localizations.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_sign_in_again.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/routes/route_paths.dart';

// G12-B: "Neu anmelden" after a 401. With a local session the sign-in route
// leads straight back to Home, so the button renews the session first.

Future<void> _pump(
  WidgetTester tester,
  AvoSessionRenewal result, {
  VoidCallback? onAskAgain,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Center(
          child: GestureDetector(
            onTap: () => avoSignInAgain(
              context,
              onAskAgain: onAskAgain,
              renew: () async => result,
            ),
            child: const Text('Neu anmelden'),
          ),
        ),
      ),
      GoRoute(
        path: RoutePaths.login,
        builder: (_, _) => const Text('login screen'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      builder: (context, child) =>
          AvoDesignScope(child: AvoToastHost(child: child!)),
    ),
  );
  await tester.tap(find.text('Neu anmelden'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('renewed: the same question is asked again, no sign-in', (
    tester,
  ) async {
    var asked = 0;
    await _pump(tester, AvoSessionRenewal.renewed, onAskAgain: () => asked++);
    expect(asked, 1);
    expect(find.text('login screen'), findsNothing);
  });

  testWidgets('offline: asks again too (the card then shows offline)', (
    tester,
  ) async {
    var asked = 0;
    await _pump(tester, AvoSessionRenewal.offline, onAskAgain: () => asked++);
    expect(asked, 1);
    expect(find.text('login screen'), findsNothing);
  });

  testWidgets('renewed without a retry: a toast says to ask again', (
    tester,
  ) async {
    await _pump(tester, AvoSessionRenewal.renewed);
    final message = AppTranslations.get(
      'avo_session_renewed',
      AppLocalizations.currentLanguageCode,
    );
    expect(find.text(message), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('offline without a retry: says offline, not "signed in"', (
    tester,
  ) async {
    await _pump(tester, AvoSessionRenewal.offline);
    String t(String key) =>
        AppTranslations.get(key, AppLocalizations.currentLanguageCode);
    expect(find.text(t('avo_offline')), findsOneWidget);
    expect(find.text(t('avo_session_renewed')), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a second tap while renewing asks only once', (tester) async {
    var asked = 0;
    final gate = Completer<AvoSessionRenewal>();
    late BuildContext tapContext;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          tapContext = context;
          return const SizedBox();
        },
      ),
    );
    final first = avoSignInAgain(
      tapContext,
      onAskAgain: () => asked++,
      renew: () => gate.future,
    );
    final second = avoSignInAgain(
      tapContext,
      onAskAgain: () => asked++,
      renew: () async => AvoSessionRenewal.renewed,
    );
    gate.complete(AvoSessionRenewal.renewed);
    await first;
    await second;
    expect(asked, 1);
  });

  testWidgets('refused: the sign-in opens', (tester) async {
    var asked = 0;
    await _pump(
      tester,
      AvoSessionRenewal.signedOut,
      onAskAgain: () => asked++,
    );
    await tester.pumpAndSettle();
    expect(find.text('login screen'), findsOneWidget);
    expect(asked, 0);
  });
}
