import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shoply/core/design/avo_design_scope.dart';
import 'package:shoply/core/localization/app_localizations.dart';
import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shoply/core/theme/app_theme.dart';
import 'package:shoply/data/services/subscription_service.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/presentation/state/theme_provider.dart';
import 'package:shoply/presentation/state/language_provider.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/shopping_history_provider.dart';
import 'package:shoply/presentation/providers/subscription_provider.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/tips/tip_slot.dart';
import 'package:shoply/routes/app_router.dart';
import 'package:shoply/data/services/deep_link_service.dart';
import 'package:shoply/data/services/mascot_notification_service.dart';
import 'package:shoply/data/services/navigation_service.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/presentation/state/lists_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/zoom_page.dart';

class AvoApp extends ConsumerStatefulWidget {
  const AvoApp({super.key});

  @override
  ConsumerState<AvoApp> createState() => _AvoAppState();
}

class _AvoAppState extends ConsumerState<AvoApp> with WidgetsBindingObserver {
  /// Last status bar style handed to SystemChrome.
  SystemUiOverlayStyle? _appliedOverlayStyle;

  late final StreamSubscription<AuthState> _authSubscription;
  String? _accountUserId = SupabaseService.instance.currentUser?.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The paywall grows out of the tap that opened it (Konzept 18 §8.2).
    ZoomOrigin.ensureTracking();

    // One-time tips (Konzept 17 §6.1) read their state before the first
    // screen builds; main() has the preferences loaded already.
    ref.listenManual(sharedPreferencesProvider, (_, next) {
      final prefs = next.valueOrNull;
      if (prefs != null) ref.read(tipServiceProvider).attach(prefs);
    }, fireImmediately: true);

    // List changes made offline in an earlier session go out once someone
    // is signed in (nothing happens while signed out).
    ref.listenManual(itemWriteQueueStarterProvider, (_, _) {});

    // Initialize deep link service after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeDeepLinks();
      // Push Avo's scheduled restock reminder a day ahead: while the app is
      // being used, the in-app card is the surface — the notification should
      // only fire when the app has NOT been opened since yesterday.
      unawaited(MascotNotificationService.instance.rearmRestockReminder());
      unawaited(MascotNotificationService.instance.rearmDinnerIdeasReminder());
    });

    _authSubscription = SupabaseService.instance.authStateChanges.listen((
      data,
    ) {
      if (data.event == AuthChangeEvent.passwordRecovery) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ref.read(routerProvider).go('/reset-password');
        });
        return;
      }

      if (data.event == AuthChangeEvent.initialSession ||
          data.event == AuthChangeEvent.signedIn ||
          data.event == AuthChangeEvent.signedOut) {
        // Providers were first built for the session restored before
        // runApp, so only an actual account switch needs a refetch.
        final userId = data.session?.user.id;
        if (userId == _accountUserId) return;
        _accountUserId = userId;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _refreshAccountScopedState();
        });
      }
    });
  }

  void _refreshAccountScopedState() {
    ref.invalidate(currentUserProvider);
    ref.invalidate(shoppingHistoryProvider);
    ref.invalidate(recentHistoryProvider);
    ref.invalidate(shoppingHistoryNotifierProvider);
    ref.invalidate(subscriptionStatusProvider);
    ref.invalidate(subscriptionNotifierProvider);

    unawaited(SubscriptionService.instance.refreshStatusForCurrentUser());
  }

  /// Initialize deep link handling
  Future<void> _initializeDeepLinks() async {
    try {
      final router = ref.read(routerProvider);

      // Set router in NavigationService for notification handling
      NavigationService.instance.setRouter(router);

      DeepLinkService.instance.onAddItemRequested = _handleSiriAddItem;
      DeepLinkService.instance.onCreateListRequested = _handleSiriCreateList;

      await DeepLinkService.instance.initialize(router);
    } catch (e) {
      debugPrint('⚠️ [APP] Failed to initialize deep links: $e');
    }
  }

  /// "Add {item} to {list}" via Siri/Shortcuts (`AddItemToListIntent` in
  /// AppIntents.swift). [listName] comes from Siri's own suggestion list or
  /// free text, so it may not match a real list's casing/name exactly —
  /// reuse the list on an exact case-insensitive match, otherwise create a
  /// new one with that name (matches what the Siri dialog told the user
  /// would happen).
  Future<void> _handleSiriAddItem(
    String itemName,
    String listName,
    double? quantity,
  ) async {
    try {
      final lists = await ref.read(userListsProvider.future);
      final target =
          _findListByName(lists, listName) ??
          await ref.read(listsNotifierProvider.notifier).createList(listName);

      await ref
          .read(itemsNotifierProvider(target.id).notifier)
          .addItem(name: itemName, quantity: quantity ?? 1.0);

      _openList(target);
      debugPrint('✅ [SIRI] add-item done');
    } catch (e) {
      debugPrint('❌ [SIRI] add-item failed: ${e.runtimeType}');
    }
  }

  /// "Create list {name}" via Siri/Shortcuts (`CreateListIntent`). Reuses an
  /// existing list with the same name instead of creating a duplicate.
  Future<void> _handleSiriCreateList(String listName) async {
    try {
      final lists = await ref.read(userListsProvider.future);
      final target =
          _findListByName(lists, listName) ??
          await ref.read(listsNotifierProvider.notifier).createList(listName);

      _openList(target);
      debugPrint('✅ [SIRI] create-list done');
    } catch (e) {
      debugPrint('❌ [SIRI] create-list failed: ${e.runtimeType}');
    }
  }

  /// Pushes [list] on top of the current stack (instead of replacing the
  /// whole stack with `go`), so back/swipe-back works like every other list
  /// entry point.
  void _openList(ShoppingListModel list) {
    ref
        .read(routerProvider)
        .push(
          Uri(
            path: '/lists/${list.id}',
            queryParameters: {'name': list.name},
          ).toString(),
        );
  }

  ShoppingListModel? _findListByName(
    List<ShoppingListModel> lists,
    String name,
  ) {
    for (final list in lists) {
      if (list.name.toLowerCase() == name.toLowerCase()) return list;
    }
    return null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Re-arm on every return to the app (throttled inside the service).
      unawaited(MascotNotificationService.instance.rearmRestockReminder());
      unawaited(MascotNotificationService.instance.rearmDinnerIdeasReminder());
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final languageCode = ref.watch(languageProvider);

    return AdaptiveApp.router(
      // No key here: a key built from theme or language rebuilt the whole
      // app on every change and lost scroll positions and input (A2).
      title: 'Avo',
      materialLightTheme: AppTheme.lightTheme,
      materialDarkTheme: AppTheme.darkTheme,
      cupertinoLightTheme: AppTheme.cupertinoLight,
      cupertinoDarkTheme: AppTheme.cupertinoDark,
      themeMode: themeMode,
      routerConfig: router,
      locale: Locale(languageCode),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final isDarkUi =
            themeMode == ThemeMode.dark ||
            (themeMode == ThemeMode.system &&
                MediaQuery.platformBrightnessOf(context) == Brightness.dark);
        final overlayStyle = isDarkUi
            ? SystemUiOverlayStyle
                  .light // light icons for dark backgrounds
            : SystemUiOverlayStyle.dark; // dark icons for light backgrounds
        // The AnnotatedRegion alone did not reach iOS (pushed AppBars
        // annotate their own, wrong style), so the style is also set
        // directly, but only when it actually changes.
        if (overlayStyle != _appliedOverlayStyle) {
          _appliedOverlayStyle = overlayStyle;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            SystemChrome.setSystemUIOverlayStyle(overlayStyle);
          });
        }
        // On iOS AdaptiveApp builds a CupertinoApp: no Material Theme and no
        // ScaffoldMessenger. The Theme makes leftover Material widgets follow
        // the D2 tokens; without the messenger every showSnackBar throws.
        return AvoDesignScope(
          child: Theme(
            data: AppTheme.of(isDarkUi ? Brightness.dark : Brightness.light),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlayStyle,
              child: ScaffoldMessenger(child: AvoToastHost(child: child!)),
            ),
          ),
        );
      },
    );
  }
}
