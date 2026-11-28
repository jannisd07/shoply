import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/core/constants/app_config.dart';
import 'package:shoply/routes/deep_links.dart';

/// Longest item name accepted from an action link (Siri/Shortcuts).
const int actionItemNameMaxLength = 200;

/// Longest list name accepted from an action link.
const int actionListNameMaxLength = 100;

/// Cleans a text from an action link: control characters become spaces,
/// repeated spaces collapse, invisible direction and zero-width characters
/// (U+202A-U+202E, U+2066-U+2069, U+200B, U+200E, U+200F, U+FEFF) are removed
/// (U+200D stays: emoji), trims, cuts to [maxLength] (never in the middle of
/// a surrogate pair). Null when nothing is left.
String? sanitizeActionText(String? raw, {required int maxLength}) {
  if (raw == null) return null;
  var text = raw
      .replaceAll(RegExp(r'[\u0000-\u001F\u007F-\u009F]'), ' ')
      .replaceAll(
        RegExp(r'[\u202A-\u202E\u2066-\u2069\u200B\u200E\u200F\uFEFF]'),
        '',
      )
      .replaceAll(RegExp(r' {2,}'), ' ')
      .trim();
  if (text.length > maxLength) {
    var end = maxLength;
    final last = text.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end -= 1;
    text = text.substring(0, end).trim();
  }
  return text.isEmpty ? null : text;
}

/// A quantity from an action link, or null (= default 1) unless it is finite
/// and 0 < x <= 999. `double.tryParse` also accepts NaN and Infinity.
double? sanitizeActionQuantity(String? raw) {
  if (raw == null) return null;
  final value = double.tryParse(raw.trim());
  if (value == null || !value.isFinite || value <= 0 || value > 999) {
    return null;
  }
  return value;
}

/// Service for handling deep links and universal/app links
/// Supports both custom scheme (shoply://) and HTTPS universal links
class DeepLinkService {
  static final DeepLinkService instance = DeepLinkService._();
  DeepLinkService._();

  // Domain for universal links
  static const String webDomain = AppConfig.webHost;
  static const String webScheme = 'https';
  
  // Custom URL scheme for fallback
  static const String customScheme = 'shoply';

  final _appLinks = AppLinks();
  GoRouter? _router;
  StreamSubscription<Uri>? _linkSubscription;
  bool _isInitialized = false;

  // Last handled link, used to drop a duplicate delivery of the same URI.
  String? _lastLink;
  DateTime? _lastLinkAt;
  static const _duplicateWindow = Duration(seconds: 2);

  /// Handles `shoply://add-item?name=...&list=...&quantity=...` — fired by
  /// the Siri/Shortcuts "add item" App Intent (see `AppIntents.swift`). Set
  /// once during app init (in `app.dart`, where a Riverpod `ref` is
  /// available) since this service itself has no provider access.
  Future<void> Function(String itemName, String listName, double? quantity)?
      onAddItemRequested;

  /// Handles `shoply://create-list?name=...` — fired by the Siri/Shortcuts
  /// "create list" App Intent.
  Future<void> Function(String listName)? onCreateListRequested;

  /// Initialize the deep link service with the app router.
  ///
  /// app_links (>= 6.0) delivers the initial link (app cold-started from a
  /// link) on [AppLinks.uriLinkStream] too, so subscribing is enough; reading
  /// `getInitialLink()` as well would handle that link twice.
  Future<void> initialize(GoRouter router) async {
    if (_isInitialized) return;

    _router = router;
    _isInitialized = true;

    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleDeepLink,
      onError: (error) {
        debugPrint('⚠️ [DEEP_LINK] Link stream error: $error');
      },
    );

    debugPrint('✅ [DEEP_LINK] DeepLinkService initialized');
  }

  /// Handle incoming deep link
  void _handleDeepLink(Uri uri) {
    final link = uri.toString();
    final now = DateTime.now();
    if (link == _lastLink &&
        _lastLinkAt != null &&
        now.difference(_lastLinkAt!) < _duplicateWindow) {
      debugPrint('⚠️ [DEEP_LINK] Ignoring duplicate link (${_describe(uri)})');
      return;
    }
    _lastLink = link;
    _lastLinkAt = now;

    debugPrint('🔗 [DEEP_LINK] Received link: ${_describe(uri)}');

    // Action-type links (Siri/Shortcuts) perform a data mutation instead of a
    // plain navigation — handle them before the path-based routing below.
    if (uri.scheme == customScheme && _handleActionLink(uri)) return;

    // Handle different link types
    final path = _extractPath(uri);
    if (path != null) {
      debugPrint('🔗 [DEEP_LINK] Navigating (${_describe(uri)})');
      _router!.go(path);
    }
  }

  /// Handles Siri/Shortcuts action links (`add-item`, `create-list`) that
  /// mutate app data rather than just navigate. Returns true if [uri] was an
  /// action link (handled or not — either way, normal navigation is skipped).
  bool _handleActionLink(Uri uri) {
    switch (uri.host) {
      case 'add-item':
        final name = sanitizeActionText(
          uri.queryParameters['name'],
          maxLength: actionItemNameMaxLength,
        );
        final list = sanitizeActionText(
          uri.queryParameters['list'],
          maxLength: actionListNameMaxLength,
        );
        if (name == null || list == null) {
          debugPrint('⚠️ [DEEP_LINK] add-item missing or empty name/list');
          return true;
        }
        final quantity = sanitizeActionQuantity(
          uri.queryParameters['quantity'],
        );
        final handler = onAddItemRequested;
        if (handler == null) {
          debugPrint('⚠️ [DEEP_LINK] add-item received before app was ready');
          return true;
        }
        unawaited(handler(name, list, quantity));
        return true;

      case 'create-list':
        final name = sanitizeActionText(
          uri.queryParameters['name'],
          maxLength: actionListNameMaxLength,
        );
        if (name == null) {
          debugPrint('⚠️ [DEEP_LINK] create-list missing or empty name');
          return true;
        }
        final handler = onCreateListRequested;
        if (handler == null) {
          debugPrint('⚠️ [DEEP_LINK] create-list received before app was ready');
          return true;
        }
        unawaited(handler(name));
        return true;

      default:
        return false;
    }
  }

  /// Log-safe description of a link: scheme and host only, never the path,
  /// query (names, `?code=` invite codes) or fragment.
  static String _describe(Uri uri) => '${uri.scheme}://${uri.host}';

  /// Extract the navigation path from a URI
  String? _extractPath(Uri uri) {
    final path = webPathFor(uri);
    if (path == null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      debugPrint('⚠️ [DEEP_LINK] Ignoring link from foreign host: ${uri.host}');
    }
    return path;
  }

  /// The in-app route for [uri], or null: https/http links only from the
  /// app's own hosts ([AppConfig.isAppHost]), `shoply://` links as before.
  @visibleForTesting
  static String? webPathFor(Uri uri) {
    // Handle HTTPS universal links
    if (uri.scheme == 'https' || uri.scheme == 'http') {
      if (!AppConfig.isAppHost(uri.host)) return null;
      return _parseWebPath(uri);
    }

    // Handle custom scheme (shoply://)
    if (uri.scheme == customScheme) {
      return _parseCustomSchemePath(uri);
    }

    return null;
  }

  /// Parse path from web URL (universal/app links)
  static String? _parseWebPath(Uri uri) {
    final segments = uri.pathSegments;
    if (segments.isEmpty) return '/home';

    switch (segments[0]) {
      case 'recipe':
        if (segments.length >= 2) {
          return '/recipe/${segments[1]}';
        }
        return '/recipes';
        
      case 'list':
        // With a valid `?code=` it joins, like `mapCustomSchemeLink`.
        if (segments.length >= 2) {
          return joinPathFor(uri.queryParameters['code']) ??
              '/list/${segments[1]}';
        }
        return '/home';
        
      case 'author':
        if (segments.length >= 2) {
          return '/author/${segments[1]}';
        }
        return '/recipes';

      case 'join':
        // The share link the app builds (`AppConfig.generateShareLink`).
        if (segments.length >= 2) {
          return joinPathFor(segments[1]) ?? '/home';
        }
        return '/home';

      case 'invite':
        // A list invite; with a valid `?code=` it joins by that code.
        if (segments.length >= 2) {
          return joinPathFor(uri.queryParameters['code']) ??
              '/invite/${segments[1]}';
        }
        return '/home';

      default:
        return '/home';
    }
  }

  /// Parse path from custom scheme URL (shoply://)
  static String? _parseCustomSchemePath(Uri uri) {
    final host = uri.host;
    final segments = uri.pathSegments;

    switch (host) {
      case 'recipe':
        if (segments.isNotEmpty) {
          return '/recipe/${segments[0]}';
        }
        return '/recipes';
        
      case 'list':
        if (segments.isNotEmpty) {
          return '/list/${segments[0]}';
        }
        return '/home';

      // `shoply://join/<CODE>` and `shoply://invite/<id>?code=`: the same
      // targets as the router's redirect (`mapCustomSchemeLink`), so the two
      // deliveries of one link never disagree.
      case 'join':
      case 'invite':
        return mapCustomSchemeLink(uri);

      case 'lists':
        // No standalone "all lists" screen — Home is the lists overview.
        return '/home';

      case 'recipes':
        if (segments.isNotEmpty) {
          switch (segments[0]) {
            case 'saved':
              return '/recipes/saved';
            case 'search':
              final q = uri.queryParameters['q'] ?? '';
              return Uri(path: '/recipes', queryParameters: {'q': q}).toString();
          }
        }
        return '/recipes';

      case 'author':
        if (segments.isNotEmpty) {
          return '/author/${segments[0]}';
        }
        return '/recipes';

      case 'addItem':
        // Google Assistant action
        return '/home';

      default:
        // Handle path-based format (shoply:///recipe/123)
        if (uri.path.isNotEmpty) {
          return uri.path;
        }
        return '/home';
    }
  }

  /// Generate a shareable web URL for a recipe
  static String getRecipeShareUrl(String recipeId) {
    return '$webScheme://$webDomain/recipe/$recipeId';
  }

  /// Generate a shareable web URL for a list
  static String getListShareUrl(String listId) {
    return '$webScheme://$webDomain/list/$listId';
  }

  /// Generate a shareable web URL for a list invite
  static String getListInviteUrl(String listId, {String? inviteCode}) {
    final baseUrl = '$webScheme://$webDomain/invite/$listId';
    if (inviteCode != null) {
      return '$baseUrl?code=$inviteCode';
    }
    return baseUrl;
  }

  /// Generate a shareable web URL for an author profile
  static String getAuthorShareUrl(String authorId) {
    return '$webScheme://$webDomain/author/$authorId';
  }

  /// Dispose of resources
  void dispose() {
    _linkSubscription?.cancel();
    _isInitialized = false;
  }
}
