import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shoply/core/utils/diet_checker.dart';
import 'package:shoply/core/utils/item_input_parser.dart';
import 'package:shoply/data/models/custom_category.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/repositories/item_batch.dart';
import 'package:shoply/data/services/category_order_service.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/item_write_queue.dart';
import 'package:shoply/data/services/native/app_badge_channel.dart';
import 'package:shoply/data/services/notification_service.dart';
import 'package:shoply/data/services/tip_service.dart';
import 'package:shoply/data/services/unread_service.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_category_section.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_composer.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_menu.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_parts.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_drag_controller.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_item_tile.dart';
import 'package:shoply/presentation/screens/onboarding/onboarding_steps.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/article_image.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/confirm_dialog.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/row_highlight.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';
import 'package:shoply/presentation/widgets/design/pro_hint_counter.dart';
import 'package:shoply/presentation/widgets/tips/list_tips.dart';
import 'package:shoply/presentation/widgets/tips/tip_slot.dart';

/// A row just checked off stays in its aisle this long before it moves to
/// "Erledigt"; tapping it again in that time takes it back (Konzept 11
/// §1.1: "Nach 0,6 s wandert die Zeile").
const Duration _linger = Duration(milliseconds: 600);

/// How long "Widerrufen" is offered: the toast's 4 s, 10 s with VoiceOver
/// (Konzept 00 §12.28).
const Duration _undoWindow = Duration(seconds: 4);
const Duration _undoWindowVoiceOver = Duration(seconds: 10);

/// Space between the toolbar and the large title (D2: content starts at
/// 106 = toolbar top 54 + 44 + 8).
const double _titleTop = AvoSpacing.s; // D2

/// Text inset above and below one line of the add field (D2 Bottom
/// Accessory: (52 - 22) / 2), to reserve room for a taller field.
const double _accessoryTextInset = 15; // D2

/// SharedPreferences key prefix for "Erledigt" expanded, per list.
const String _doneExpandedKey = 'list_done_expanded_';

/// After an add the list jumps at most this often towards a row that is not
/// built yet (its aisle is off screen): a guess, then one retry.
const int _revealJumps = 2;

/// One list (D2-Liste, Konzept 11 §1, §2, §11.1): glass toolbar with back,
/// "Teilen" + "Mehr" and the tinted cart for shopping mode; large title,
/// members, progress and Teil B's market chip; the aisles of open items;
/// "Erledigt" collapsed at the end; the add field above the tab bar.
///
/// - Checking off shows "Abgehakt: Milch · Widerrufen"; deleting (full swipe
///   or menu) hides the row at once ([ItemsNotifier.deleteItemLater]) and
///   removes it on the server only when its toast is gone, so "Widerrufen"
///   brings back the very same row (same id, every field), also after
///   leaving the list.
/// - Without a connection checking off, adding and deleting stay as they
///   are and are sent later; a waiting change the server refuses later
///   shows "Hat nicht geklappt".
/// - The add field reads "2 Milch", "500 g Mehl" and "Milch, Eier, Butter"
///   locally: one item goes through the items provider, several in one
///   batch with "Widerrufen"; a start chip or a completion is one item as
///   the chip names it. After one item (Return, plus, a chip) its row (new,
///   or the one the add joined) lights up once as soon as the list shows it
///   and VoiceOver hears "Milch hinzugefügt"; the list moves only when the
///   row is not between the toolbar and the add field, never under a
///   finger.
/// - `?focus=add` (deep link `list:<id>:add`) focuses the add field.
/// - `?arrival=` after the onboarding (Konzept 17 §3.12): `new` focuses the
///   add field with tip T1, `joined` shows tip T5, `existing` a one-time
///   status; the tip sits in "Für heute" ([ListTipSection]).
/// - Sets the Avo context to this list while it is the current screen.
/// - Opening still marks the list read and clears its badge and delivered
///   notifications.
class ListDetailScreen extends ConsumerStatefulWidget {
  const ListDetailScreen({
    super.key,
    required this.listId,
    required this.listName,
    this.focusAdd = false,
    this.arrival,
  });

  final String listId;

  /// Name from the route until the lists are loaded.
  final String listName;

  /// Focus the add field on open (also read from `?focus=add`).
  final bool focusAdd;

  /// `?arrival=` when the onboarding opened this list.
  final OnboardingArrival? arrival;

  @override
  ConsumerState<ListDetailScreen> createState() => _ListDetailScreenState();
}

/// What the list shows, derived from the items once per change.
class _ListView {
  const _ListView({
    required this.items,
    required this.aisles,
    required this.done,
    required this.openCount,
  });

  /// Visible items.
  final List<ShoppingItemModel> items;

  /// Aisles of open rows (and rows just checked, still lingering).
  final List<ListCategoryGroup> aisles;

  /// Checked rows, newest first.
  final List<ShoppingItemModel> done;
  final int openCount;
}

class _ListDetailScreenState extends ConsumerState<ListDetailScreen>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  // Made in initState: created lazily, an empty list would make it in
  // dispose, where the ticker can no longer look up TickerMode.
  late final ListDragController _drag;
  final _moreKey = GlobalKey(debugLabel: 'listMore');
  final _inlineTitle = ValueNotifier<bool>(false);

  late String _listName = widget.listName;
  List<CustomCategory> _customCategories = const [];
  List<String> _categoryOrder = const [];

  final Map<String, Timer> _lingering = {};

  /// Waiting changes the server refused later ([ItemsNotifier.rejectedWrites]).
  StreamSubscription<ItemWriteRejected>? _rejections;
  ItemsNotifier? _rejectionsOf;
  bool? _doneExpanded;

  // Memo of the derived view.
  _ListView? _view;
  List<ShoppingItemModel>? _viewSource;
  String? _viewLanguage;
  bool _viewDirty = true;

  bool _settled = false;
  bool _disposed = false;
  bool _focusChecked = false;

  /// When the person closed the keyboard on purpose (tap in the list, an
  /// item, the menu); the add field then stays closed after a route.
  DateTime? _dismissedAt;
  Animation<double>? _routeAnimation;
  double _titleHeight = 0;

  late final StateController<AvoScreenContext?> _avo;
  AvoScreenContext? _avoContext;

  /// The row an add just made, for [RowHighlightScope] until its
  /// [HighlightableRow] has taken it; then null again, so the row does not
  /// light up a second time when its aisle is built anew.
  final _highlightId = ValueNotifier<String?>(null);

  /// The row that carries the highlight, with its round: a new round (a new
  /// key) lets the same row light up again after the next add.
  ({String id, int round})? _highlighted;
  int _highlightRound = 0;

  /// Built rows by item id, to find a just added row ([_ListRow]).
  final Map<String, BuildContext> _builtRows = {};

  /// Counts reveals; a newer add stops the scrolling of an older one.
  int _reveal = 0;

  /// Single adds in the order they were made, and the newest one that lit
  /// its row up: answers that come back out of order never take the
  /// highlight from a newer add.
  int _adds = 0;
  int _revealedAdd = 0;

  /// Top edge of the add field (and its chips) above the screen bottom, as
  /// last laid out; the bottom of the room a revealed row may use.
  double _composerTopNow = 0;

  /// Bottom edge of the toolbar, as last built.
  double _toolbarBottom = 0;

  /// Fingers on the list right now: a reveal never moves it under them.
  int _fingersOnList = 0;

  /// [_composerTopNow] for the end of the list ([_BottomInset]), set after
  /// the frame that computed it (a sibling may not be rebuilt during build).
  final _composerTop = ValueNotifier<double>(0);
  double _composerTopNext = 0;

  /// The empty list's link "Zettel importieren", moved clear of the add
  /// field and its chips while the field has focus ([_clearEmptyStateLater]).
  final _emptyActionKey = GlobalKey(debugLabel: 'listEmptyAction');

  /// The add field with its chips as laid out, and whether the price badge
  /// reaches above them, as last built (it lies outside their box).
  final _composerKey = GlobalKey(debugLabel: 'listComposer');
  bool _composerBadge = false;

  String get _listId => widget.listId;

  ItemsNotifier get _items => ref.read(itemsNotifierProvider(_listId).notifier);

  ListDetailActions get _actions => ref.read(listDetailActionsProvider);

  @override
  void initState() {
    super.initState();
    _drag = ListDragController(_scroll, this);
    _avo = ref.read(avoScreenContextProvider.notifier);
    applyListArrival(ref, context, listId: _listId, arrival: widget.arrival);
    _scroll.addListener(_onScroll);
    _composerTop.addListener(_clearEmptyStateLater);
    unawaited(_loadCustomCategories());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null || animation.status == AnimationStatus.completed) {
        _onSettled();
      } else {
        _routeAnimation = animation;
        animation.addStatusListener(_onRouteStatus);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_focusChecked) return;
    _focusChecked = true;
    if (widget.focusAdd ||
        _routeAsksForFocus() ||
        widget.arrival == OnboardingArrival.created) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  /// `?focus=add` on the route (deep link "list with the add field").
  bool _routeAsksForFocus() {
    try {
      return GoRouterState.of(context).uri.queryParameters['focus'] == 'add';
    } catch (_) {
      // Not opened through the router (tests, a plain push).
      return false;
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _routeAnimation = null;
    _onSettled();
  }

  /// Side effects once the push has settled, so they never compete with the
  /// transition's frames.
  void _onSettled() {
    if (!mounted || _settled) return;
    _settled = true;
    unawaited(_markAsRead());
  }

  Future<void> _markAsRead() async {
    try {
      await UnreadService().markAsRead(_listId);
    } catch (e) {
      debugPrint('⚠️ [LIST_DETAIL] Mark as read failed: ${e.runtimeType}');
    }
    await AppBadge.clear();
    await _clearThisListsNotifications();
  }

  /// Removes delivered notifications about this list from the Notification
  /// Center. Scheduled reminders and other lists' notifications stay.
  Future<void> _clearThisListsNotifications() async {
    if (!(Platform.isIOS || Platform.isAndroid)) return;
    try {
      final active = await FlutterLocalNotificationsPlugin()
          .getActiveNotifications();
      for (final notification in active) {
        final id = notification.id;
        final payload = notification.payload;
        if (id != null && payload != null && payload.contains(_listId)) {
          await NotificationService.instance.cancel(id);
        }
      }
    } catch (e) {
      debugPrint(
        '⚠️ [LIST_DETAIL] Failed to clear notifications: ${e.runtimeType}',
      );
    }
  }

  Future<void> _loadCustomCategories() async {
    try {
      final service = CategoryOrderService();
      final categories = await service.getCustomCategories(_listId);
      final order = await service.getCategoryOrder(_listId);
      if (!_alive) return;
      setState(() {
        _customCategories = categories;
        _categoryOrder = order;
        _viewDirty = true;
      });
    } catch (e) {
      debugPrint(
        '⚠️ [LIST_DETAIL] Category order not loaded: ${e.runtimeType}',
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    // A held delete stays with the items notifier: its toast survives the
    // route, so "Widerrufen" keeps working after leaving the list.
    unawaited(_rejections?.cancel());
    for (final timer in _lingering.values) {
      timer.cancel();
    }
    _resetAvoContext();
    _drag.dispose();
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _controller.dispose();
    _focus.dispose();
    _inlineTitle.dispose();
    _highlightId.dispose();
    _composerTop.dispose();
    super.dispose();
  }

  bool get _alive => mounted && !_disposed;

  // ---------------------------------------------------------------- Avo

  /// Tells Avo that the person is on this list (Kap. 16, Tabelle 5.2).
  void _syncAvoContext(String name, {required bool current}) {
    if (!current) {
      _avoContext = null;
      return;
    }
    final next = AvoScreenContext(
      screen: 'list',
      listId: _listId,
      listName: name,
    );
    if (next == _avoContext) return;
    _avoContext = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_alive && _avoContext == next) _avo.state = next;
    });
  }

  /// Leaving the list clears the context, unless another screen already set
  /// its own.
  void _resetAvoContext() {
    final avo = _avo;
    final mine = AvoScreenContext(
      screen: 'list',
      listId: _listId,
      listName: _avoContext?.listName,
    );
    Future.microtask(() {
      try {
        final state = avo.state;
        if (state?.screen == mine.screen && state?.listId == mine.listId) {
          avo.state = null;
        }
      } catch (_) {
        // The provider scope is gone (app or test shut down).
      }
    });
  }

  // ---------------------------------------------------------------- scroll

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > _titleHeight;
    if (_inlineTitle.value != show) _inlineTitle.value = show;
  }

  void _dismissKeyboard() {
    if (!_focus.hasFocus) return;
    _dismissedAt = DateTime.now();
    _focus.unfocus();
  }

  /// The add field may take the focus back after a route (A-C4) unless the
  /// keyboard was closed on purpose just before.
  bool _refocusAllowed() {
    final at = _dismissedAt;
    return at == null ||
        DateTime.now().difference(at) > const Duration(seconds: 1);
  }

  Future<void> _refresh() async {
    await Future.wait([
      _items.loadItems(),
      _actions.refreshLists(ref).catchError((Object e) {
        debugPrint('⚠️ [LIST_DETAIL] Lists not refreshed: ${e.runtimeType}');
      }),
    ]);
  }

  // ---------------------------------------------------------------- view

  _ListView _derive(List<ShoppingItemModel> all, String language) {
    if (!_viewDirty &&
        identical(all, _viewSource) &&
        language == _viewLanguage &&
        _view != null) {
      return _view!;
    }
    final items = all;
    final inAisles = [
      for (final item in items)
        if (!item.isChecked || _lingering.containsKey(item.id)) item,
    ];
    final aisles = [
      for (final group in groupItemsByCategory(
        inAisles,
        customCategories: _customCategories,
        categoryOrder: _categoryOrder,
        languageCode: language,
      ))
        if (group.items.isNotEmpty) group,
    ];
    final done = [
      for (final item in items)
        if (item.isChecked && !_lingering.containsKey(item.id)) item,
    ]..sort(_newestCheckedFirst);
    final view = _ListView(
      items: items,
      aisles: aisles,
      done: done,
      openCount: items.where((i) => !i.isChecked).length,
    );
    _view = view;
    _viewSource = all;
    _viewLanguage = language;
    _viewDirty = false;
    return view;
  }

  static int _newestCheckedFirst(ShoppingItemModel a, ShoppingItemModel b) {
    final at = a.checkedAt ?? a.updatedAt;
    final bt = b.checkedAt ?? b.updatedAt;
    return bt.compareTo(at);
  }

  void _changeView(VoidCallback change) {
    if (!_alive) return;
    setState(() {
      change();
      _viewDirty = true;
    });
  }

  Duration _undoTime() => MediaQuery.accessibleNavigationOf(context)
      ? _undoWindowVoiceOver
      : _undoWindow;

  bool get _doneOpen {
    final known = _doneExpanded;
    if (known != null) return known;
    final prefs = ref.read(sharedPreferencesProvider).valueOrNull;
    return _doneExpanded = prefs?.getBool('$_doneExpandedKey$_listId') ?? false;
  }

  void _setDoneOpen(bool open) {
    setState(() => _doneExpanded = open);
    final prefs = ref.read(sharedPreferencesProvider).valueOrNull;
    unawaited(
      prefs?.setBool('$_doneExpandedKey$_listId', open).catchError((_) {
        return false;
      }),
    );
  }

  // ---------------------------------------------------------------- items

  void _toggle(ShoppingItemModel item, bool checked) {
    final wasLingering = _lingering.remove(item.id);
    wasLingering?.cancel();
    if (checked) {
      final visible = _view?.items ?? const <ShoppingItemModel>[];
      final lastOpen = !visible.any((i) => !i.isChecked && i.id != item.id);
      _changeView(() {
        _lingering[item.id] = Timer(_linger, () {
          _changeView(() => _lingering.remove(item.id));
        });
      });
      if (lastOpen) unawaited(AvoHaptics.success());
      AvoToast.show(
        context,
        message: context.tr('list_detail_checked', params: {'name': item.name}),
        actionLabel: context.tr('common_undo'),
        onAction: () => _toggle(item, false),
      );
    } else if (wasLingering != null) {
      _changeView(() {});
    }
    final notifier = _items;
    unawaited(
      notifier.toggleItemChecked(item.id, checked).catchError((Object e) {
        debugPrint('❌ [LIST_DETAIL] Check off failed: ${e.runtimeType}');
        _changeView(() => _lingering.remove(item.id)?.cancel());
        _failed();
      }),
    );
  }

  Future<void> _openItem(ShoppingItemModel item) async {
    _dismissKeyboard();
    await _actions.openItem(context, listId: _listId, item: item);
  }

  /// Hides the row at once; the delete goes out when the toast is gone
  /// (time over, swiped away, replaced by the next toast), "Widerrufen"
  /// brings the same row back. Both run on the notifier, not this screen,
  /// so they still work after leaving the list.
  void _delete(ShoppingItemModel item) {
    final notifier = _items;
    _changeView(() => _lingering.remove(item.id)?.cancel());
    final token = notifier.deleteItemLater(item.id);
    if (token == null) return;
    final failed = context.tr('list_detail_action_failed');
    final root = Navigator.of(context, rootNavigator: true).context;
    AvoToast.show(
      context,
      message: context.tr('list_detail_deleted', params: {'name': item.name}),
      actionLabel: context.tr('common_undo'),
      duration: _undoTime(),
      onAction: () => unawaited(
        notifier.undoDelete(token).then<void>((_) {}).catchError((Object e) {
          debugPrint('❌ [LIST_DETAIL] Undo delete failed: ${e.runtimeType}');
          if (root.mounted) AvoToast.show(root, message: failed);
        }),
      ),
      onDismissed: () => unawaited(notifier.releaseDelete(token)),
    );
  }

  /// Shows "Hat nicht geklappt" when a change that waited for the
  /// connection is refused by the server later; the list already shows the
  /// server's state again.
  void _listenForRejections(ItemsNotifier notifier) {
    if (identical(notifier, _rejectionsOf)) return;
    unawaited(_rejections?.cancel());
    _rejectionsOf = notifier;
    _rejections = notifier.rejectedWrites.listen((_) => _failed());
  }

  void _failed() {
    if (!_alive) return;
    AvoToast.show(context, message: context.tr('list_detail_action_failed'));
  }

  bool _dietWarningFor(String name) {
    final user = ref.read(currentUserProvider).valueOrNull;
    return user != null &&
        DietChecker.checkDietWarning(name, user.dietPreferences);
  }

  /// Return, the plus or the typed chip: "2 Milch" is one item with
  /// quantity 2 ([_addOne]); "Milch, Eier" two items in one batch with
  /// "Widerrufen" (its toast says it, no row is lit up).
  Future<void> _submit(String text) async {
    final language = Localizations.localeOf(context).languageCode;
    final parsed = parseItemInput(text, lang: language);
    if (parsed.isEmpty) return;
    if (parsed.length == 1) {
      final item = parsed.single;
      return _addOne(
        name: item.name,
        quantity: item.quantity,
        unit: item.unit,
        note: item.note,
        typed: text,
      );
    }
    _controller.clear();
    try {
      await _addBatch([
        for (final item in parsed)
          NewItem(
            name: item.name,
            quantity: item.quantity,
            unit: item.unit,
            notes: item.note,
          ),
      ]);
    } catch (e) {
      debugPrint('❌ [LIST_DETAIL] Add failed: ${e.runtimeType}');
      _addFailed(text);
    }
  }

  /// A start chip or a completion: the item as the chip names it, never
  /// parsed again ("Zwiebel, fein gehackt" stays one item).
  void _addChip(ComposerItem item) => unawaited(
    _addOne(
      name: item.name,
      quantity: item.quantity,
      unit: item.unit,
      note: item.note,
      typed: _controller.text,
    ),
  );

  /// One item, split into its parts already (so never parsed again in the
  /// background). Its row lights up and VoiceOver hears it as soon as the
  /// list shows it ([ItemsNotifier.addItem]'s `onShown`), not when the
  /// server answered; should the answer be another row (the server's own
  /// id, or the joined row was gone) the highlight moves to it quietly.
  /// [typed] is what the field held; it comes back when the add fails.
  Future<void> _addOne({
    required String name,
    required double quantity,
    String? unit,
    String? note,
    required String typed,
  }) async {
    final add = ++_adds;
    _controller.clear();
    ShoppingItemModel? shown;
    try {
      final row = await _items.addItem(
        name: name,
        quantity: quantity,
        unit: unit,
        notes: note,
        isDietWarning: _dietWarningFor(name),
        // Parsed here already; never rewrite the name in the background.
        autoParse: false,
        onShown: (row) {
          shown = row;
          _revealAdded(row, add: add);
        },
      );
      if (row == null) return;
      final first = shown;
      if (first == null) {
        // A stand-in that does not report the shown row.
        _revealAdded(row, add: add);
      } else if (row.id != first.id) {
        _revealAdded(row, add: add, announce: false);
      }
    } catch (e) {
      debugPrint('❌ [LIST_DETAIL] Add failed: ${e.runtimeType}');
      _addFailed(typed);
    }
  }

  /// "Konnte nicht hinzugefügt werden"; nothing typed is lost: [typed] comes
  /// back unless the person typed on meanwhile.
  void _addFailed(String typed) {
    if (!_alive) return;
    if (typed.isNotEmpty && _controller.text.isEmpty) {
      _controller.value = TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: typed.length),
      );
    }
    AvoToast.show(context, message: context.tr('list_detail_add_failed'));
  }

  /// Several typed items at once ("Milch, Eier") with "Widerrufen".
  Future<void> _addBatch(List<NewItem> items) async {
    final repository = ref.read(itemRepositoryProvider);
    final notifier = _items;
    // A swiped "Milch" still stands on the server until its toast is gone;
    // the batch would merge into it and go with it.
    await notifier.releaseHeldDeletes(names: [for (final i in items) i.name]);
    final result = await repository.addItems(_listId, items);
    unawaited(notifier.loadItems());
    if (!mounted || _disposed) return;
    AvoToast.show(
      context,
      message: context.tr(
        'list_detail_added_many',
        params: {'count': '${items.length}'},
      ),
      actionLabel: context.tr('common_undo'),
      onAction: () async {
        try {
          await repository.undoAddItems(result.token);
        } catch (e) {
          debugPrint('❌ [LIST_DETAIL] Undo add failed: ${e.runtimeType}');
          _failed();
        }
        unawaited(notifier.loadItems());
      },
    );
  }

  // ---------------------------------------------------------------- reveal

  /// After a single add (spec G4 §4.8): VoiceOver hears "Milch hinzugefügt"
  /// (unless not [announce]) and [row] (new, or the open row the add joined)
  /// is lit up once by its [HighlightableRow]. [_bringIntoView] makes sure
  /// it is built and stands between the toolbar and the add field with its
  /// chips; a row already there does not move the list. Focus and keyboard
  /// stay. [add] is the add's place in [_adds]: an older one never takes
  /// the highlight from a newer one.
  void _revealAdded(
    ShoppingItemModel row, {
    required int add,
    bool announce = true,
  }) {
    if (!_alive || add < _revealedAdd) return;
    _revealedAdd = add;
    if (announce) {
      _announce(
        context.tr('item_added_announcement', params: {'name': row.name}),
      );
    }
    final request = ++_reveal;
    setState(() => _highlighted = (id: row.id, round: ++_highlightRound));
    _highlightId.value = row.id;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _bringIntoView(row.id, request, jumps: 0),
    );
  }

  void _announce(String message) {
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        view,
        message,
        Directionality.of(context),
      ),
    );
  }

  /// Runs after the frame that built the highlight. A built row has taken
  /// it; [_clearOfComposer] then moves it into view if it is not. The row
  /// of an aisle off screen is not built: the list jumps near it
  /// ([_guessOffset]) and looks again on the next frame, at most
  /// [_revealJumps] times, never while the person moves the list.
  void _bringIntoView(String id, int request, {required int jumps}) {
    if (!_alive || request != _reveal) return;
    final row = _builtRows[id];
    if (row != null && row.mounted) {
      _highlightId.value = null;
      unawaited(_clearOfComposer(id));
      return;
    }
    final offset = jumps < _revealJumps && !_personMovesList
        ? _guessOffset(id)
        : null;
    if (offset == null) {
      _highlightId.value = null;
      return;
    }
    _scroll.jumpTo(offset);
    WidgetsBinding.instance
      ..addPostFrameCallback(
        (_) => _bringIntoView(id, request, jumps: jumps + 1),
      )
      ..ensureVisualUpdate();
  }

  /// A scroll offset near the row of [id], which is not built: extrapolated
  /// from the built rows (their spacing), or, with fewer than two to go by,
  /// its share of the list. Null when the row is not in the list.
  double? _guessOffset(String id) {
    final view = _view;
    if (view == null || !_scroll.hasClients) return null;
    final order = [
      for (final aisle in view.aisles)
        for (final item in aisle.items) item.id,
      if (_doneOpen)
        for (final item in view.done) item.id,
    ];
    final index = order.indexOf(id);
    if (index < 0) return null;
    int? first;
    int? last;
    var firstAt = 0.0;
    var lastAt = 0.0;
    for (var i = 0; i < order.length; i++) {
      final at = _rowOffset(order[i]);
      if (at == null) continue;
      if (first == null) {
        first = i;
        firstAt = at;
      }
      last = i;
      lastAt = at;
    }
    final position = _scroll.position;
    final double guess;
    if (first == null || last == null || last == first) {
      guess = position.maxScrollExtent * index / math.max(1, order.length - 1);
    } else {
      final pitch = (lastAt - firstAt) / (last - first);
      guess = index < first
          ? firstAt - (first - index) * pitch
          : lastAt + (index - last) * pitch;
    }
    return guess.clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  /// The scroll offset that puts the built row of [id] at the top, or null.
  double? _rowOffset(String id) {
    final row = _builtRows[id];
    if (row == null || !row.mounted) return null;
    final box = row.findRenderObject();
    if (box == null || !box.attached) return null;
    return RenderAbstractViewport.maybeOf(
      box,
    )?.getOffsetToReveal(box, 0).offset;
  }

  /// Moves the row of [id] up above the add field and its chips (large
  /// text, small screens, keyboard), or down below the toolbar, whichever it
  /// misses; its top wins. A row fully between them does not move the list.
  /// While the person holds, drags or flings the list: nothing, never
  /// against the finger (the list settling from the screen's own jump is
  /// not theirs and is replaced). Runs after a frame, so the row's place is
  /// laid out. Reduce Motion jumps.
  Future<void> _clearOfComposer(String id) {
    final row = _builtRows[id];
    return _moveClearOfComposer(
      row != null && row.mounted ? row.findRenderObject() : null,
    );
  }

  /// [_clearOfComposer] for any laid out [box] of the list. With [endWins]
  /// (the empty state's link) its end stays above the add field even where
  /// its top then goes under the toolbar, it only ever moves up, and the
  /// field's top is the laid out one: at accessibility sizes the computed
  /// one counts the chips on two lines, which would push the link under the
  /// toolbar on small screens. With the price badge the computed one stays
  /// (the badge lies outside the laid out box).
  Future<void> _moveClearOfComposer(
    RenderObject? box, {
    bool endWins = false,
  }) async {
    if (!_alive || !_scroll.hasClients || _personMovesList) return;
    final reduce = context.reduceMotion;
    final screen = context.findRenderObject();
    if (box is! RenderBox || screen is! RenderBox) return;
    if (!box.attached || !box.hasSize || !screen.hasSize) return;
    final rect = box.localToGlobal(Offset.zero, ancestor: screen) & box.size;
    final top = _toolbarBottom;
    var composerTop = screen.size.height - _composerTopNow;
    final composer = endWins && !_composerBadge
        ? _composerKey.currentContext?.findRenderObject()
        : null;
    if (composer is RenderBox && composer.attached && composer.hasSize) {
      composerTop = composer.localToGlobal(Offset.zero, ancestor: screen).dy;
    }
    final bottom = composerTop - AvoSpacing.s;
    var delta = rect.bottom > bottom ? rect.bottom - bottom : 0.0;
    if (!endWins && rect.top - delta < top) delta = rect.top - top;
    // Less than a point: already in place.
    if (delta.abs() < 1) return;
    final position = _scroll.position;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (reduce) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(
        target,
        duration: AvoMotion.standardSettle,
        curve: AvoMotion.standardCurve,
      );
    }
  }

  void _liftFinger() => _fingersOnList = math.max(0, _fingersOnList - 1);

  /// Whether the person holds the list or it moves from their drag or fling.
  bool get _personMovesList =>
      _fingersOnList > 0 ||
      (_scroll.hasClients &&
          _scroll.position.userScrollDirection != ScrollDirection.idle);

  /// Hands [top] to [_BottomInset] after this frame, only when it changed.
  void _noteComposerTop(double top) {
    if (top == _composerTopNext) return;
    _composerTopNext = top;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_alive) _composerTop.value = _composerTopNext;
    });
  }

  /// While the add field has focus, moves the empty list's empty state up
  /// until its link "Zettel importieren" stands above the field and its
  /// chips (G11). With the keyboard open a touch on the list closes it, so
  /// the person could not move it there, and at large text the header and
  /// the empty state do not fit above the keyboard. Asked for when the
  /// field's computed top changes, when the field and its chips change size
  /// (chips wrapping) and when the empty state is built; runs once that top
  /// has rested for a frame (the keyboard has stopped moving).
  void _clearEmptyStateLater() {
    if (!_alive || !_focus.hasFocus) return;
    final top = _composerTopNow;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!_alive || !_focus.hasFocus || top != _composerTopNow) return;
        unawaited(
          _moveClearOfComposer(
            _emptyActionKey.currentContext?.findRenderObject(),
            endWins: true,
          ),
        );
      })
      ..ensureVisualUpdate();
  }

  // ---------------------------------------------------------------- menu

  void _openMenu(_ListView? view) {
    _dismissKeyboard();
    final hidden = ref.read(offersHiddenForListProvider(_listId));
    showAvoMenu(
      context,
      anchorKey: _moreKey,
      items: listDetailMenuEntries(
        context,
        hasOpen: (view?.openCount ?? 0) > 0,
        hasDone: view?.items.any((i) => i.isChecked) ?? false,
        offersAvailable: ref.read(offersAvailableProvider),
        offersHidden: hidden,
        isOwner: ref.read(listDetailIsOwnerProvider(_listId)),
        onSelected: (action) => _onMenu(action, offersHidden: hidden),
      ),
    );
  }

  Future<void> _onMenu(
    ListDetailMenuAction action, {
    required bool offersHidden,
  }) async {
    final name = _currentName;
    switch (action) {
      case ListDetailMenuAction.shop:
        await _openShopping();
      case ListDetailMenuAction.checkout:
        await _checkout();
      case ListDetailMenuAction.share:
        await _share();
      case ListDetailMenuAction.info:
        await _actions.openInfo(
          context,
          listId: _listId,
          listName: name,
          ownerId: ref.read(listDetailListProvider(_listId))?.ownerId,
        );
      case ListDetailMenuAction.rename:
        await _rename();
      case ListDetailMenuAction.storeOrder:
        final changed = await _actions.openStoreOrder(
          context,
          listId: _listId,
          listName: name,
        );
        if (changed && _alive) {
          await _loadCustomCategories();
          unawaited(_items.loadItems());
        }
      case ListDetailMenuAction.offers:
        await _actions.openListOffers(context, _listId);
      case ListDetailMenuAction.toggleOffers:
        await setOffersHiddenForList(ref, _listId, !offersHidden);
      case ListDetailMenuAction.importNote:
        await _importNote();
      case ListDetailMenuAction.delete:
        await _deleteList();
      case ListDetailMenuAction.leave:
        await _leaveList();
    }
  }

  /// Shopping mode; the tips T2 and T4 count it (Konzept 17 §6.1). The
  /// shopping mode reports itself too, for entries that skip the list.
  Future<void> _openShopping() {
    ref.read(tipServiceProvider).note(TipEvent.shoppingStarted);
    return _actions.openShopping(context, _listId);
  }

  String get _currentName =>
      ref.read(listDetailListProvider(_listId))?.name ?? _listName;

  /// "Einkauf abschließen": Teil B saves the trip, shows its success moment
  /// and returns `true` (A-V9).
  Future<void> _checkout() async {
    final saved = await _actions.checkout(context, _listId);
    if (!saved || !mounted) return;
    ref.read(tipServiceProvider).note(TipEvent.tripCompleted);
    // The first finished trip is the aha moment for the Pro offer (§11.11).
    ref.read(proHintCounterProvider)?.noteAha();
  }

  Future<void> _share() async {
    _dismissKeyboard();
    await _actions.share(context, ref, listId: _listId, listName: _currentName);
  }

  Future<void> _rename() async {
    final current = _currentName;
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (_) => RenameListDialog(initialName: current),
    );
    if (name == null || name.isEmpty || name == current || !_alive) return;
    try {
      await _actions.renameList(ref, _listId, name);
      if (_alive) setState(() => _listName = name);
    } catch (e) {
      debugPrint('❌ [LIST_DETAIL] Rename failed: ${e.runtimeType}');
      _failed();
    }
  }

  Future<void> _importNote() async {
    _dismissKeyboard();
    final notifier = _items;
    try {
      await _actions.importNote(context, listId: _listId, anchorKey: _moreKey);
    } catch (e) {
      debugPrint('❌ [LIST_DETAIL] Import failed: ${e.runtimeType}');
      _failed();
    }
    // The import wrote through the repository; show its rows at once.
    unawaited(notifier.loadItems());
  }

  Future<void> _deleteList() async {
    final name = _currentName;
    final confirmed = await showAvoConfirm(
      context,
      title: context.tr('list_detail_delete_title', params: {'name': name}),
      message: context.tr('list_detail_delete_message'),
      confirmLabel: context.tr('list_detail_delete_confirm'),
    );
    if (!confirmed || !_alive) return;
    try {
      await _actions.deleteList(ref, _listId);
      if (mounted && !_disposed) _actions.openAllLists(context);
    } catch (e) {
      debugPrint('❌ [LIST_DETAIL] Delete list failed: ${e.runtimeType}');
      _failed();
    }
  }

  Future<void> _leaveList() async {
    final name = _currentName;
    final confirmed = await showAvoConfirm(
      context,
      title: context.tr('list_detail_leave_title', params: {'name': name}),
      message: context.tr('list_detail_leave_message'),
      confirmLabel: context.tr('list_detail_leave_confirm'),
    );
    if (!confirmed || !_alive) return;
    try {
      await _actions.leaveList(ref, _listId);
      if (mounted && !_disposed) _actions.openAllLists(context);
    } catch (e) {
      debugPrint('❌ [LIST_DETAIL] Leave list failed: ${e.runtimeType}');
      _failed();
    }
  }

  // ---------------------------------------------------------------- build

  Widget _row(ShoppingItemModel item, ListCategoryGroup? aisle) {
    final highlight = _highlighted;
    return _ListRow(
      key: ValueKey<String>('row-${item.id}'),
      id: item.id,
      rows: _builtRows,
      highlightRound: highlight != null && highlight.id == item.id
          ? highlight.round
          : null,
      child: ListItemTile(
        key: ValueKey<String>(item.id),
        item: item,
        listId: _listId,
        categoryId: aisle?.id ?? item.categoryId ?? item.category ?? 'other',
        categoryName: aisle?.name ?? '',
        // Done rows (and rows just checked) are not reordered.
        dragController: item.isChecked ? null : _drag,
        onToggle: (checked) => _toggle(item, checked),
        onOpen: () => _openItem(item),
        onDelete: () => _delete(item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final itemsAsync = ref.watch(itemsNotifierProvider(_listId));
    _listenForRejections(_items);
    // Only name and sharing: the whole model changes with every check
    // (counts, updated_at) and would rebuild the screen once more (G10).
    final (listName, shared) = ref.watch(
      listDetailListProvider(_listId).select((l) => (l?.name, l?.isShared)),
    );
    final name = listName ?? _listName;
    final offline = ref.watch(isOfflineProvider);
    final offers = ref.watch(offersAvailableProvider);
    final images = listImagesShown(context, ref);
    final members = shared ?? false
        ? ref.watch(listDetailMembersProvider(_listId)).valueOrNull ??
              const <String>[]
        : const <String>[];
    final language = Localizations.localeOf(context).languageCode;
    _syncAvoContext(name, current: ModalRoute.isCurrentOf(context) ?? true);
    _titleHeight = context.typography.lineHeightOf(AvoTextStyle.largeTitle);
    _toolbarBottom = GlassToolbar.topOffset(context) + AvoSizes.toolbarButton;

    final all = itemsAsync.valueOrNull;
    final view = all == null ? null : _derive(all, language);
    final total = view?.items.length ?? 0;
    final done = total - (view?.openCount ?? 0);
    final sum = offers && view != null ? listOpenPriceTotal(view.items) : null;
    final totalText = sum == null ? null : formatListTotal(sum, language);
    final background = context.isAccessibilityText
        ? colors.backgroundPlain
        : colors.background;

    final slivers = <Widget>[
      CupertinoSliverRefreshControl(onRefresh: _refresh),
      SliverPadding(
        padding: EdgeInsets.only(top: _toolbarBottom + _titleTop),
        sliver: SliverToBoxAdapter(
          child: ListDetailHeader(
            listId: _listId,
            title: name,
            total: total,
            done: done,
            members: members,
            onMembersTap: _share,
          ),
        ),
      ),
      if (offline)
        SliverPadding(
          padding: const EdgeInsets.only(top: AvoSpacing.m),
          sliver: SliverToBoxAdapter(
            child: StatusRow(
              kind: StatusKind.offline,
              text: context.tr('common_offline'),
            ),
          ),
        ),
      // "Für heute" with the one tip (Konzept 11 §1.1 item 6, 17 §6.1).
      SliverToBoxAdapter(
        child: ListTipSection(
          items: view?.items,
          shared: shared,
          arrival: widget.arrival,
        ),
      ),
      ..._content(itemsAsync, view, images),
      SliverToBoxAdapter(
        child: _BottomInset(focus: _focus, composerTop: _composerTop),
      ),
    ];

    return ColoredBox(
      color: background,
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              onPointerDown: (_) {
                _fingersOnList++;
                _dismissKeyboard();
              },
              onPointerUp: (_) => _liftFinger(),
              onPointerCancel: (_) => _liftFinger(),
              // The row an add just made lights up once (`_revealAdded`).
              child: ValueListenableBuilder<String?>(
                valueListenable: _highlightId,
                builder: (context, id, list) =>
                    RowHighlightScope(rowId: id, child: list!),
                child: CustomScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: slivers,
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ScrollEdgeFade(color: background),
          ),
          Positioned(
            top: GlassToolbar.topOffset(context),
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _inlineTitle,
              builder: (context, showTitle, _) => ListDetailToolbar(
                title: showTitle ? name : null,
                moreKey: _moreKey,
                onBack: () => _actions.back(context),
                onShare: _share,
                onMore: () => _openMenu(view),
                onShop: (view?.openCount ?? 0) > 0 ? _openShopping : null,
              ),
            ),
          ),
          AccessoryDock(
            // The undo toast rests 8 pt above the field, never on it (its
            // tap guard would then swallow a tap into the field). The field
            // grows with wrapped text, so its top follows every edit; only
            // the clearance rebuilds, not the composer.
            // While the field has focus, the suggestion chips stand above it
            // (`ListDetailComposer`: the start chips while it is empty, the
            // typed text and completions while typing): then the toast
            // rests above the chip row and the price badge on it, so neither
            // it nor its guard covers a chip.
            child: ListenableBuilder(
              listenable: Listenable.merge([_controller, _focus]),
              builder: (context, composer) => Consumer(
                builder: (context, ref, composer) {
                  final text = _controller.text;
                  final typed = text.trim();
                  final focused = _focus.hasFocus;
                  // The first chip: the typed text, else a start chip.
                  String? firstChip;
                  var badge = false;
                  if (focused && typed.isNotEmpty) {
                    firstChip = typed;
                    badge =
                        typedOfferFor(ref, listId: _listId, typed: typed) !=
                        null;
                  } else if (focused) {
                    final starts = startSuggestionsFor(
                      ref,
                      _listId,
                      defaults: defaultStartSuggestions(context),
                    );
                    firstChip = starts.isEmpty ? null : starts.first;
                  }
                  final top = _composerTopOf(
                    context,
                    // The dock's real width (its sides follow the tab bar).
                    width: AccessoryDock.widthOf(context),
                    text: text.isEmpty
                        ? context.tr('list_detail_add_placeholder')
                        : text,
                    totalText: totalText,
                    firstChip: firstChip,
                    badge: badge,
                  );
                  // A revealed row stops above it (`_clearOfComposer`),
                  // the list's end leaves room for it (`_BottomInset`).
                  _composerTopNow = top;
                  _composerBadge = badge;
                  _noteComposerTop(top);
                  return AvoToastClearance(top: (_) => top, child: composer!);
                },
                child: composer,
              ),
              // Chips coming or wrapping onto a second line: the empty
              // state's link moves clear of them (`_clearEmptyStateLater`).
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _clearEmptyStateLater();
                  return false;
                },
                child: SizeChangedLayoutNotifier(
                  key: _composerKey,
                  child: ListDetailComposer(
                    listId: _listId,
                    controller: _controller,
                    focusNode: _focus,
                    onSubmitted: _submit,
                    onAddItem: _addChip,
                    refocusAllowed: _refocusAllowed,
                    totalText: totalText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The part below the header: loading, error, empty, all done, or the
  /// aisles with "Erledigt".
  List<Widget> _content(
    AsyncValue<List<ShoppingItemModel>> itemsAsync,
    _ListView? view,
    bool images,
  ) {
    if (view == null) {
      if (itemsAsync.hasError) {
        return [
          SliverPadding(
            padding: const EdgeInsets.only(top: AvoSpacing.m),
            sliver: SliverToBoxAdapter(
              child: StatusRow(
                kind: StatusKind.sectionError,
                text: context.tr('list_detail_load_error'),
                actionLabel: context.tr('common_try_again'),
                onAction: () => unawaited(_items.loadItems()),
              ),
            ),
          ),
        ];
      }
      // First load without any local data: calm placeholders, no spinner.
      return [
        SliverPadding(
          padding: const EdgeInsets.only(top: AvoSpacing.section),
          sliver: SliverList.list(
            children: const [
              SkeletonSection(),
              SizedBox(height: AvoSpacing.section),
              SkeletonSection(),
            ],
          ),
        ),
      ];
    }

    if (view.items.isEmpty) {
      // Right after the onboarding the tip T1 already says what to type,
      // and the room belongs to the suggestion chips (Konzept 17 §3.12).
      if (widget.arrival == OnboardingArrival.created) return const [];
      // Also when it shows only now, with the keyboard already open.
      _clearEmptyStateLater();
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: const AvoIcon(AvoIcons.listBullet),
            title: context.tr('list_detail_empty_title'),
            message: context.tr('list_detail_empty_message'),
            actionLabel: context.tr('list_detail_menu_import'),
            onAction: _importNote,
            actionKey: _emptyActionKey,
          ),
        ),
      ];
    }

    final doneImages = listImagesShownFor(context, ref, view.done);
    final doneSection = ArticleImageSlotScope(
      reserve: doneImages,
      child: ListDoneSection(
        items: view.done,
        expanded: _doneOpen,
        onExpandedChanged: _setDoneOpen,
        withThumbs: doneImages,
        rowBuilder: (item) => _row(item, null),
      ),
    );

    if (view.aisles.isEmpty) {
      final count = view.done.length;
      return [
        SliverList.list(
          children: [
            EmptyState(
              pose: AvoPose.excited,
              title: context.tr('list_detail_all_done_title'),
              message: count == 1
                  ? context.tr('list_detail_all_done_message_one')
                  : context.tr(
                      'list_detail_all_done_message',
                      params: {'count': '$count'},
                    ),
              actionLabel: context.tr('list_detail_menu_checkout'),
              onAction: _checkout,
            ),
            doneSection,
          ],
        ),
      ];
    }

    final blocks = <Widget>[
      for (final aisle in view.aisles)
        ListAisleSection(
          key: ValueKey<String>('aisle-${aisle.id}'),
          group: aisle,
          listId: _listId,
          dragController: _drag,
          rowBuilder: (item) => _row(item, aisle),
        ),
      // Teil B: "4 von 11 Artikeln diese Woche bei Lidl im Angebot …" in a
      // section of its own; without content neither it nor its gap shows.
      _GapWhenFilled(
        gap: AvoSpacing.section,
        child: ListOfferSummary(listId: _listId),
      ),
      doneSection,
    ];
    return [
      SliverList.builder(
        itemCount: blocks.length,
        itemBuilder: (context, index) => blocks[index],
      ),
    ];
  }
}

/// Top edge of the add field as a distance from the screen bottom, above the
/// tab bar or the keyboard, [width] wide (the accessory's real width),
/// showing [text] (entry or placeholder) with the sum in its row or below
/// it, plus the suggestion chip row while chips show above it ([firstChip]
/// is the first one's label, null without chips) and the price [badge]
/// reaching above that row: the undo toast rests 8 pt above it, a revealed
/// row stops above it. Computed like the field's and the chips' own layout
/// (`SuggestionChipRow.restingHeight`), never measured.
double _composerTopOf(
  BuildContext context, {
  required double width,
  required String text,
  String? totalText,
  String? firstChip,
  bool badge = false,
}) =>
    AccessoryDock.bottomOffset(context) +
    AddItemAccessory.restingHeight(
      context,
      width: width,
      text: text,
      trailingText: totalText,
    ) +
    (firstChip == null
        ? 0
        : _chipGap +
              SuggestionChipRow.restingHeight(
                context,
                width: width,
                firstLabel: firstChip,
                badge: badge,
              ));

/// Gap between the add field and the chip row above it (`AddItemAccessory`
/// `above`: 8 pt).
const double _chipGap = AvoSpacing.s;

/// Room at the end of the list so the last rows clear the add field and the
/// tab bar, or the add field on the keyboard, and the suggestion chips above
/// the focused field. Reads the keyboard inset and the focus at once (one
/// chip line), and [composerTop], the add field's top as the dock computed
/// it (chips on one or two lines, the price badge, a taller field), one
/// frame later. Only this box listens, so typing does not rebuild the list.
class _BottomInset extends StatelessWidget {
  const _BottomInset({required this.focus, required this.composerTop});

  /// The add field's focus: the chips show while it has it.
  final FocusNode focus;

  /// Distance of the add field's top (with its chips) from the screen
  /// bottom.
  final ValueListenable<double> composerTop;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([focus, composerTop]),
      builder: (context, _) {
        final typography = context.typography;
        // The add field grows with the text size; reserve its real height.
        final field =
            typography.lineHeightOf(AvoTextStyle.body) +
            2 * _accessoryTextInset;
        final grow = field > AvoSizes.accessoryHeight
            ? field - AvoSizes.accessoryHeight
            : 0.0;
        final chips = focus.hasFocus
            ? _chipGap +
                  SuggestionChipRow.restingHeight(
                    context,
                    width: double.infinity,
                  )
            : 0.0;
        final resting =
            ShellInsets.bottom(context, withAccessory: true) + grow + chips;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        final typing = keyboard > 0
            ? keyboard + AvoSizes.accessoryGap + field + chips + AvoSpacing.l
            : 0.0;
        final measured = composerTop.value + AvoSpacing.l;
        return SizedBox(height: math.max(math.max(resting, typing), measured));
      },
    );
  }
}

/// One row of the list as the screen places it. Registers itself in [rows]
/// while it is built, so the screen finds a just added row without walking
/// the tree. With a [highlightRound] it lays [HighlightableRow]'s fill over
/// the row (the tile paints an opaque surface, a fill below it would not
/// show); the fill never takes a touch. A new round is a new key: the same
/// row lights up again.
class _ListRow extends StatefulWidget {
  const _ListRow({
    super.key,
    required this.id,
    required this.rows,
    required this.child,
    this.highlightRound,
  });

  final String id;
  final Map<String, BuildContext> rows;
  final int? highlightRound;
  final Widget child;

  @override
  State<_ListRow> createState() => _ListRowState();
}

class _ListRowState extends State<_ListRow> {
  @override
  void initState() {
    super.initState();
    widget.rows[widget.id] = context;
  }

  @override
  void didUpdateWidget(covariant _ListRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || !identical(oldWidget.rows, widget.rows)) {
      _forget(oldWidget);
      widget.rows[widget.id] = context;
    }
  }

  @override
  void dispose() {
    _forget(widget);
    super.dispose();
  }

  /// Removes this row from [row]'s map, unless a newer element of the same
  /// id took its place meanwhile.
  void _forget(_ListRow row) {
    if (identical(row.rows[row.id], context)) row.rows.remove(row.id);
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.highlightRound;
    // Always this Stack with the tile first: the fill coming or going keeps
    // the tile's element (its swipe and drag state).
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        if (round != null)
          Positioned.fill(
            child: IgnorePointer(
              child: HighlightableRow(
                key: ValueKey<int>(round),
                id: widget.id,
                // The screen moves the row only when it is not in view
                // (`_clearOfComposer`): ten quick adds do not jump.
                scrollIntoView: false,
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }
}

/// [gap] above [child], only while the child has a height: a slot that
/// renders nothing leaves no space (Teil B's `ListOfferSummary`).
class _GapWhenFilled extends SingleChildRenderObjectWidget {
  const _GapWhenFilled({required this.gap, required super.child});

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGapWhenFilled(gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGapWhenFilled renderObject,
  ) {
    renderObject.gap = gap;
  }
}

class _RenderGapWhenFilled extends RenderShiftedBox {
  _RenderGapWhenFilled(this._gap) : super(null);

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  double _withGap(double height) => height > 0 ? height + _gap : 0;

  BoxConstraints _childConstraints(BoxConstraints c) => c.copyWith(
    minHeight: 0,
    maxHeight: c.maxHeight.isFinite
        ? (c.maxHeight - _gap).clamp(0.0, double.infinity)
        : c.maxHeight,
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      _withGap(child?.getMinIntrinsicHeight(width) ?? 0);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _withGap(child?.getMaxIntrinsicHeight(width) ?? 0);

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final box = child;
    if (box == null) return constraints.smallest;
    final size = box.getDryLayout(_childConstraints(constraints));
    return constraints.constrain(Size(size.width, _withGap(size.height)));
  }

  @override
  void performLayout() {
    final box = child;
    if (box == null) {
      size = constraints.smallest;
      return;
    }
    box.layout(_childConstraints(constraints), parentUsesSize: true);
    final filled = box.size.height > 0;
    (box.parentData! as BoxParentData).offset = Offset(0, filled ? _gap : 0);
    size = constraints.constrain(
      Size(box.size.width, _withGap(box.size.height)),
    );
  }
}
