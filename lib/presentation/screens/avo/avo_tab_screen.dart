import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/constants/app_brand.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/services/avo_assistant_service.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/tip_service.dart';
import 'package:shoply/presentation/providers/app_flags_provider.dart';
import 'package:shoply/presentation/providers/avo_screen_context_provider.dart';
import 'package:shoply/presentation/providers/subscription_provider.dart';
import 'package:shoply/presentation/screens/avo/avo_chat.dart';
import 'package:shoply/presentation/screens/avo/avo_hand_over.dart';
import 'package:shoply/presentation/screens/avo/avo_initial_question.dart';
import 'package:shoply/presentation/screens/avo/avo_photo_source.dart';
import 'package:shoply/presentation/screens/avo/avo_suggestions.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_composer.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_context_chip.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_large_title.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_list_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_photo_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_record_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_status_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_suggestion_views.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_turn_view.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/confirm_dialog.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/tips/tip_slot.dart';
import 'package:shoply/routes/route_paths.dart';

// D2 X-Avo layout (Kap. 3.1).
const double _titleGap = 11; // D2: toolbar ends at 98, the title at 109
const double _bottomFade = 40; // Kap. 2.11: soft edge behind the composer
const double _historyStart = 18; // D2: the history starts 18 under the title
const double _roundGap = AvoSpacing.xxl; // D2: 24 between two rounds
const double _contextChipGap = AvoSpacing.s; // D2: 8 above the composer
const double _bandMargin = AvoSpacing.s; // pinned status band, from the edges
const double _bandRadius = AvoSizes.hitTarget / 2; // one line: a capsule

/// How close to the end still counts as "at the end" (rounding).
const double _endTolerance = 1;

/// Lines the composer shows before it scrolls (as in `AvoComposer`,
/// Kap. 2.11; at most two from AX3).
const int _composerMaxLines = 5;

/// Height of the composer at rest showing [text] (the question, or the
/// placeholder while it is empty), computed, never measured. The Avo field
/// is the same glass capsule as the add-item field with a button at each
/// end (camera, voice: 108 pt of buttons and insets, like
/// `AddItemAccessory` with dictation), so its height comes from
/// [AddItemAccessory.restingHeight].
double _composerHeight(BuildContext context, String text) =>
    AddItemAccessory.restingHeight(
      context,
      width: MediaQuery.sizeOf(context).width - 2 * AvoSpacing.screen,
      text: text,
      hasDictate: true,
      maxLines: _composerMaxLines,
    );

/// Root of the Avo tab (`/avo`, Kap. 3): the large title with the one Avo
/// figure, the conversation (or the empty chat with suggestions), the
/// context capsule and the glass composer above the tab bar.
///
/// [prompt] comes from the URL (`?prompt=`, `?q=`, deep links): it only
/// fills the composer and never sends, so no other app or web page can make
/// Avo act. [ask] is an in-app hand-over (`openAvoWithQuestion`): sent once.
class AvoTabScreen extends ConsumerStatefulWidget {
  const AvoTabScreen({super.key, this.prompt, this.ask});

  final String? prompt;
  final AvoAsk? ask;

  @override
  ConsumerState<AvoTabScreen> createState() => _AvoTabScreenState();
}

class _AvoTabScreenState extends ConsumerState<AvoTabScreen>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _collapsed = ValueNotifier<bool>(false);

  /// Created in [initState]: dispose must never be the first access (it
  /// would create a ticker on a deactivated element).
  late final AnimationController _scrollSpring;

  final _prefill = AvoInitialQuestion();
  int? _lastAsk;

  AvoChat? _chat;
  int _turnCount = -1;

  /// The one status row (offline, AI off, weak connection): it moves between
  /// the conversation (below the large title) and the pinned band under the
  /// head without losing its state, so it is announced once.
  final _statusKey = GlobalKey(debugLabel: 'avo-status');
  String? _announcedStatus;

  /// The composer, to place the card's photo menu at its camera button.
  final _composerKey = GlobalKey(debugLabel: 'avo-composer');

  /// The large title, measured for the moment it has passed under the head.
  final _largeTitleKey = GlobalKey(debugLabel: 'avo-large-title');

  /// The camera is off in Settings (Kap. 7.4): the status row says so
  /// until a photo or a question goes out.
  bool _cameraDenied = false;
  bool _visible = false;

  /// [StatusRow] heights by text, width and text settings (P3-13).
  final _statusHeights = _StatusHeights();
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => _chat?.expireIfStale(),
  );

  @override
  void initState() {
    super.initState();
    _scrollSpring = AnimationController.unbounded(vsync: this)
      ..addListener(_onSpring);
    _scroll.addListener(_onScroll);
    _lifecycle;
    _handOver(widget.ask);
    _prefillWith(widget.prompt);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The tab root stays mounted: TickerMode is off while another tab shows,
    // and the route is not current while something is pushed on top.
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (visible && !_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(avoChatProvider).expireIfStale();
      });
    }
    _visible = visible;
  }

  @override
  void didUpdateWidget(covariant AvoTabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ask?.id != oldWidget.ask?.id) _handOver(widget.ask);
    if (widget.prompt != oldWidget.prompt) _prefillWith(widget.prompt);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _chat?.onTurnFinished = null;
    _chat?.onChangeMade = null;
    _chat?.onAvoTurnedOff = null;
    _scroll.removeListener(_onScroll);
    _scrollSpring.dispose();
    _scroll.dispose();
    _collapsed.dispose();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ hand-overs

  /// An in-app [AvoAsk]: sent once, after the first frame (with the AI
  /// switched off it only fills the composer).
  void _handOver(AvoAsk? ask) {
    if (ask == null || ask.id == _lastAsk) return;
    _lastAsk = ask.id;
    final q = ask.question.trim();
    if (q.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(aiRemoteEnabledProvider)) {
        _prefillWith(q);
        return;
      }
      _send(q, clearField: false);
    });
  }

  /// A URL's `?prompt=` / `?q=`: fills the composer, never sends.
  void _prefillWith(String? prompt) {
    final p = _prefill.take(prompt);
    if (p == null) return;
    final text = p.length > avoMaxQuestionLength
        ? p.substring(0, avoMaxQuestionLength)
        : p;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  // --------------------------------------------------------------- actions

  /// Free with a known Pro limit: only then may the Pro row show (and use
  /// up the week's one showing).
  bool get _proHintAllowed =>
      !ref.read(isSubscribedProvider) &&
      ref.read(avoProQuestionLimitProvider) != null;

  /// [typed]: the person wrote it in the composer (counts for Teil A's tip
  /// T8); suggestions, chips and in-app hand-overs do not.
  void _send(String text, {bool clearField = true, bool typed = false}) {
    final chat = ref.read(avoChatProvider)..attach(ref);
    final turn = chat.send(
      text,
      offline: ref.read(isOfflineProvider),
      proHintAllowed: _proHintAllowed,
    );
    if (turn == null) return;
    if (clearField) _controller.clear();
    if (_cameraDenied) setState(() => _cameraDenied = false);
    if (typed) ref.read(tipServiceProvider).note(TipEvent.avoTextMessage);
  }

  // ---------------------------------------------------------------- photos

  /// "Neues Foto" on a photo Avo could not read: the photo pull-down at the
  /// composer's camera button (the composer's own button opens
  /// [_photoItems] itself).
  void _photoMenuFromCard() {
    final box = _composerKey.currentContext?.findRenderObject() as RenderBox?;
    Rect? anchor;
    if (box != null && box.hasSize) {
      final origin = box.localToGlobal(Offset.zero);
      anchor = Rect.fromLTWH(
        origin.dx + AvoSpacing.screen,
        origin.dy + box.size.height - AvoSizes.accessoryHeight,
        AvoSizes.hitTarget,
        AvoSizes.accessoryHeight,
      );
    }
    showAvoMenu(context, anchorRect: anchor, items: _photoItems());
  }

  /// "Foto aufnehmen / Foto auswählen" (Kap. 2.11, 7.1).
  List<AvoMenuEntry> _photoItems() => [
    AvoMenuItem(
      label: context.tr('avo_photo_take'),
      icon: AvoIcons.camera,
      onSelected: () => unawaited(_takePhoto()),
    ),
    AvoMenuItem(
      label: context.tr('avo_photo_choose'),
      icon: AvoIcons.photo,
      onSelected: () => unawaited(_choosePhoto()),
    ),
  ];

  /// The camera: once per install the app's own explanation first (dialog
  /// 11.3, before the system asks for the first time), then the system
  /// camera. A camera the person turned off shows "Kamera ist aus".
  Future<void> _takePhoto() async {
    final source = ref.read(avoPhotoSourceProvider);
    if (!await source.cameraExplained()) {
      if (!mounted) return;
      final go = await showAvoConfirm(
        context,
        title: context.tr('avo_camera_title'),
        message: context.tr('avo_camera_body'),
        confirmLabel: context.tr('avo_continue'),
        cancelLabel: context.tr('avo_not_now'),
        destructive: false,
      );
      if (!go || !mounted) return;
      await source.markCameraExplained();
    }
    _usePick(await source.take());
  }

  Future<void> _choosePhoto() async =>
      _usePick(await ref.read(avoPhotoSourceProvider).choose());

  void _usePick(AvoPick pick) {
    if (!mounted) return;
    switch (pick.outcome) {
      case AvoPickOutcome.photo:
        _sendPhoto(pick.photo!);
      case AvoPickOutcome.denied:
        setState(() => _cameraDenied = true);
      case AvoPickOutcome.cancelled:
        break;
    }
  }

  /// The photo goes out with what is in the composer as its note.
  void _sendPhoto(Uint8List photo) {
    final chat = ref.read(avoChatProvider)..attach(ref);
    final turn = chat.sendPhoto(
      photo,
      text: _controller.text,
      offline: ref.read(isOfflineProvider),
      // Free; the chat checks Pro's limit of the photo's own task
      // (meal_photo / list_import) before it uses the week's Pro row.
      proHintAllowed: !ref.read(isSubscribedProvider),
    );
    if (turn == null) return;
    _controller.clear();
    setState(() => _cameraDenied = false);
  }

  /// Kap. 3.2: a change made while the tab is not visible also shows as a
  /// toast on the current screen, without Avo's name, with "Widerrufen".
  void _changeMade(AvoWidgetPayload p) {
    if (!mounted || _visible) return;
    final chat = ref.read(avoChatProvider);
    final change = chat.changeOf(p);
    final record = chat.recordOf(p);
    final String message;
    final bool undoable;
    if (change != null) {
      message = avoChangeToast(context, change);
      undoable = change.undo != null;
    } else if (record != null) {
      final head = avoRecordHead(context, record);
      message = '${head.title}: ${head.subtitle}';
      undoable = record.undo != null;
    } else {
      return;
    }
    AvoToast.show(
      context,
      message: message,
      actionLabel: undoable ? context.tr('avo_undo') : null,
      onAction: undoable ? () => chat.undo(p) : null,
    );
  }

  /// Avo switched itself off (Kap. 5.7): the global toast with
  /// "Widerrufen"; the tab goes away with the module.
  void _avoTurnedOff(AvoModuleRecord record) {
    if (!mounted) return;
    // The tab goes away with the module; the container outlives it.
    final container = ProviderScope.containerOf(context, listen: false);
    AvoToast.show(
      context,
      message: context.tr('avo_avo_off_toast'),
      actionLabel: context.tr('avo_undo'),
      onAction: () => container
          .read(appModulesProvider.notifier)
          .setEnabled(AppModule.avo, true),
    );
  }

  void _newConversation() {
    final chat = ref.read(avoChatProvider);
    if (chat.isEmpty) return;
    chat.newConversation();
    _controller.clear();
    AvoToast.show(
      context,
      message: context.tr('avo_new_conversation_toast'),
      actionLabel: context.tr('avo_undo'),
      onAction: chat.undoNewConversation,
    );
  }

  void _edit(String question) {
    _controller.value = TextEditingValue(
      text: question,
      selection: TextSelection.collapsed(offset: question.length),
    );
    _focus.requestFocus();
  }

  /// The in-app privacy page, like Avo's settings (never the browser).
  void _openPrivacy() =>
      unawaited(context.push(RoutePaths.settingsLegalDocument('privacy')));

  void _removeContext() {
    ref.read(avoScreenContextProvider.notifier).state = null;
  }

  // ---------------------------------------------------------------- status

  /// The status row is in the conversation but scrolled out of sight (and
  /// maybe never built): say its new text once, politely (Kap. 2.12).
  void _announceIfHidden(String? text, {required bool visible}) {
    if (text == _announcedStatus) return;
    _announcedStatus = text;
    if (text == null || visible) return;
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final view = View.maybeOf(context);
      if (view == null) return;
      SemanticsService.sendAnnouncement(view, text, Directionality.of(context));
    });
  }

  // ------------------------------------------------------------- scrolling

  void _onScroll() {
    if (!_scroll.hasClients) return;
    // Like iOS (S6 P2): the small title comes only once the whole large
    // title row (figure included) has passed under the head, and the large
    // one is then hidden, so the two are never seen together.
    final box = _largeTitleKey.currentContext?.findRenderObject();
    final titleHeight = box is RenderBox && box.hasSize
        ? box.size.height
        : context.typography.lineHeightOf(AvoTextStyle.largeTitle);
    final collapsed = _scroll.offset > _titleGap + titleHeight;
    if (collapsed == _collapsed.value) return;
    _collapsed.value = collapsed;
    // The status row may move between the conversation and the band.
    setState(() {});
  }

  /// The keyboard moved (each frame while it opens or closes): a
  /// conversation read to its end stays anchored there, like Messages, so
  /// the end of a long answer never ends up under the keyboard. Checked
  /// before the new layout, so "at the end" means where the person was.
  void _onKeyboardMoved() {
    if (!_scroll.hasClients || (_chat?.turns.isEmpty ?? true)) return;
    final p = _scroll.position;
    final atEnd =
        _scrollSpring.isAnimating ||
        p.pixels >= p.maxScrollExtent - _endTolerance;
    if (!atEnd) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_scrollSpring.isAnimating) _scrollSpring.stop();
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _onSpring() {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    _scroll.jumpTo(_scrollSpring.value.clamp(0.0, max));
  }

  /// A new round: its bubble glides under the collapsed head (the last round
  /// is at least a screen tall, so the end of the list puts it there). Later
  /// growth of the answer never scrolls by itself.
  void _scrollToNewest({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (!animate || context.reduceMotion) {
        _scroll.jumpTo(target);
        return;
      }
      _scrollSpring.value = _scroll.offset;
      _scrollSpring.animateWith(
        SpringSimulation(AvoMotion.standard, _scroll.offset, target, 0),
      );
    });
  }

  // ------------------------------------------------------------- VoiceOver

  /// Announces an answer once it is complete, politely and not while the
  /// person types (Kap. 3.6).
  void _announce(AvoTurn turn) {
    if (!mounted || _focus.hasFocus) return;
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    final view = View.maybeOf(context);
    if (view == null) return;
    final text = turn.refused
        ? context.tr('avo_err_refused')
        : turn.phase == AvoTurnPhase.failed
        ? context.tr('avo_err_title')
        : turn.isPhoto
        ? _photoResult(turn)
        : turn.text.value.trim();
    if (text.isEmpty) return;
    final undo = turn.payloads.any(
      (p) => p.listChange?.undo != null || p.record?.undo != null,
    );
    SemanticsService.sendAnnouncement(
      view,
      [
        '${context.tr('avo_a11y_prefix')} $text',
        if (undo) context.tr('avo_a11y_undo_available'),
      ].join(' '),
      Directionality.of(context),
    );
  }

  /// What a photo round found, for its announcement (Kap. 3.6).
  String _photoResult(AvoTurn turn) {
    for (final p in turn.payloads.reversed) {
      switch (p.card) {
        case AvoEstimateCard(:final name, :final kcal):
          return '$name, ${context.tr('avo_est_about', params: {'kcal': '$kcal'})}';
        case AvoListImportCard(:final items):
          return items.length == 1
              ? context.tr('avo_import_found_one')
              : context.tr(
                  'avo_import_found',
                  params: {'n': '${items.length}'},
                );
        case AvoPhotoChoiceCard():
          return context.tr('avo_photo_question');
        case final AvoPhotoErrorCard card:
          return avoPhotoErrorAnnouncement(context, card);
        default:
          break;
      }
    }
    return '';
  }

  // ----------------------------------------------------------------- build

  ShoppingListModel? _contextList(
    AvoScreenContext? screen,
    List<ShoppingListModel> lists,
  ) {
    final id = screen?.listId;
    if (id != null) {
      final match = lists.where((l) => l.id == id).firstOrNull;
      if (match != null) return match;
    }
    if (lists.isEmpty) return null;
    return lists.reduce((a, b) => b.updatedAt.isAfter(a.updatedAt) ? b : a);
  }

  List<String> _openNames(String? listId) {
    if (listId == null || !ref.exists(itemsNotifierProvider(listId))) {
      return const [];
    }
    final items = ref.read(itemsNotifierProvider(listId)).valueOrNull;
    return [
      for (final i in items ?? const [])
        if (!i.isChecked) i.name,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(avoChatProvider);
    // Everything that runs later works with this long-lived ref, never with
    // the ref of a round that may scroll away.
    chat.attach(ref);
    if (!identical(chat, _chat)) {
      _chat?.onTurnFinished = null;
      _chat?.onChangeMade = null;
      _chat?.onAvoTurnedOff = null;
      _chat = chat;
      chat
        ..onTurnFinished = _announce
        ..onChangeMade = _changeMade
        ..onAvoTurnedOff = _avoTurnedOff;
      _turnCount = -1;
    }
    final offline = ref.watch(isOfflineProvider);
    final aiOn = ref.watch(aiRemoteEnabledProvider);
    final screenContext = ref.watch(avoScreenContextProvider);
    final lists = ref.watch(avoListsProvider);
    final colors = context.colors;

    // A new round scrolls into place; opening the tab starts at the newest.
    final turns = chat.turns;
    if (_turnCount != turns.length) {
      final grew = _turnCount >= 0 && turns.length > _turnCount;
      if (turns.isNotEmpty && (grew || _turnCount < 0)) {
        _scrollToNewest(animate: grew);
      }
      _turnCount = turns.length;
    }

    final contextList = _contextList(screenContext, lists);
    final contextName = screenContext?.listName?.trim();
    final showChip =
        aiOn &&
        screenContext != null &&
        (screenContext.screen == 'list' ||
            screenContext.screen == 'shopping') &&
        contextName != null &&
        contextName.isNotEmpty &&
        screenContext != chat.askedContext;
    final canAsk = aiOn && !offline;

    final status = !aiOn
        ? StatusRow(
            kind: StatusKind.sectionError,
            text: context.tr('avo_unavailable'),
          )
        : offline
        ? StatusRow(kind: StatusKind.offline, text: context.tr('avo_offline'))
        : _cameraDenied
        ? StatusRow(
            kind: StatusKind.permission,
            text: context.tr('avo_camera_denied'),
            actionLabel: context.tr('avo_settings_action'),
            onAction: () => ref.read(avoPhotoSourceProvider).openSettings(),
          )
        : chat.slowConnection
        ? StatusRow(
            kind: StatusKind.pending,
            text: context.tr('avo_slow_connection'),
          )
        : null;
    final cameraRow = aiOn && !offline && _cameraDenied;
    // Only size and padding here: the keyboard inset is read by the small
    // widgets that need it (bottom space, last round, bottom edge, dock),
    // so the screen does not rebuild on every keyboard frame (P2-4).
    final size = MediaQuery.sizeOf(context);
    // The status row sits in the conversation below the large title (as
    // StatusRow wants it). Once the title has collapsed into the head it
    // pins under the head on glass, so it stays in sight, but only while it
    // is small: never at accessibility sizes or above a quarter of the
    // screen, where it would hide the conversation. Its heights are measured
    // up front (and cached), so nothing jumps and nothing is covered.
    final statusText = status?.text;
    final statusSpace = statusText == null
        ? 0.0
        : _statusHeights.of(context, statusText, size.width) +
              2 * AvoSpacing.xs;
    final bandHeight = statusText == null
        ? 0.0
        : _statusHeights.of(context, statusText, size.width - 2 * _bandMargin);
    final bandSpace = bandHeight + 2 * AvoSpacing.xs;
    final mayPin =
        statusText != null &&
        !cameraRow &&
        !context.isAccessibilityText &&
        bandSpace <= size.height / 4;
    final pinned = mayPin && _collapsed.value;
    _announceIfHidden(statusText, visible: pinned || !_collapsed.value);

    final toolbarTop = GlassToolbar.topOffset(context);
    // The fading inline title sits in the 44 pt button row; once its line
    // is taller (large text) the toolbar lays the title out itself.
    final titleInRow =
        context.typography.lineHeightOf(AvoTextStyle.headline) <=
        AvoSizes.toolbarButton;
    final top = toolbarTop + AvoSizes.toolbarButton + _titleGap;
    // The newest round glides below the band, not under it.
    final turnTop =
        toolbarTop +
        AvoSizes.toolbarButton +
        AvoSpacing.s +
        (mayPin ? bandSpace : 0);

    final pose = chat.isWorking
        ? AvoPose.thinking
        : chat.celebrating
        ? AvoPose.celebrating
        : AvoPose.waving;
    final fade = context.reduceMotion ? Duration.zero : AvoMotion.fadeReduced;

    final followUpTarget = contextName ?? contextList?.name;
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // VoiceOver reads the title from the head ([_TitleForVoiceOver]), so
        // it comes before "Neues Gespräch" (Kap. 3.6).
        ExcludeSemantics(
          child: AnimatedOpacity(
            opacity: _collapsed.value ? 0 : 1,
            duration: fade,
            curve: Curves.easeInOut,
            child: AvoLargeTitle(key: _largeTitleKey, pose: pose),
          ),
        ),
        if (status == null)
          const SizedBox.shrink()
        else if (pinned)
          // Holds its place while it is pinned, so nothing moves.
          SizedBox(height: statusSpace)
        else
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: statusSpace),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AvoSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  KeyedSubtree(key: _statusKey, child: status),
                  // Kap. 7.4: "Stattdessen Foto auswählen" under the row.
                  if (cameraRow)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AvoSpacing.screen,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AppButton.plain(
                          label: context.tr('avo_photo_choose_instead'),
                          onPressed: () => unawaited(_choosePhoto()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: _historyStart),
      ],
    );

    // The rounds are built lazily, one at a time; follow-ups only for the
    // round on screen. Keyed by the round, so a round keeps its state
    // whatever comes or goes around it (P2-12).
    final roundIndex = <String, int>{
      for (var i = 0; i < turns.length; i++) _roundKey(turns[i]): i,
    };
    final Widget rounds = turns.isEmpty
        ? SliverToBoxAdapter(
            child: AvoEmptyChat(
              suggestions: avoEmptySuggestions(
                context: screenContext,
                list: contextList,
                openItemNames: screenContext?.screen == 'shopping'
                    ? _openNames(screenContext?.listId)
                    : const [],
              ),
              enabled: canAsk,
              onSend: _send,
              onPrivacy: _openPrivacy,
            ),
          )
        : SliverList.builder(
            itemCount: turns.length,
            findChildIndexCallback: (key) =>
                key is ValueKey<String> ? roundIndex[key.value] : null,
            itemBuilder: (context, i) {
              final turn = turns[i];
              return _RoundFrame(
                key: ValueKey(_roundKey(turn)),
                gap: i > 0 ? _roundGap : 0,
                last: i == turns.length - 1,
                turnTop: turnTop,
                showChip: showChip,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AvoSpacing.screen,
                  ),
                  child: AvoTurnView(
                    key: ValueKey(turn.id),
                    chat: chat,
                    turn: turn,
                    offline: offline,
                    aiEnabled: aiOn,
                    followUps: chat.isLatestDone(turn)
                        ? avoFollowUps(
                            turn.payloads,
                            targetList: followUpTarget,
                          )
                        : const [],
                    onSend: _send,
                    onEdit: _edit,
                    onNewPhoto: _photoMenuFromCard,
                  ),
                ),
              );
            },
          );

    return ColoredBox(
      color: colors.background,
      child: Stack(
        children: [
          Positioned.fill(
            // VoiceOver (Kap. 3.6): title, "Neues Gespräch", status row,
            // conversation, then the composer, whatever scrolls under what.
            child: Semantics(
              container: true,
              sortKey: const OrdinalSortKey(2),
              // A finger on the list stops the glide to the newest round at
              // once (interruptible, apple-design §3).
              child: NotificationListener<UserScrollNotification>(
                onNotification: (_) {
                  if (_scrollSpring.isAnimating) _scrollSpring.stop();
                  return false;
                },
                child: CustomScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.only(top: top),
                      sliver: SliverToBoxAdapter(child: head),
                    ),
                    rounds,
                    SliverToBoxAdapter(
                      child: _BottomSpace(
                        showChip: showChip,
                        onKeyboardMoved: _onKeyboardMoved,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // The device's scroll edge (solid down to the middle of the
          // toolbar on every status bar height, P1-1).
          const Positioned(top: 0, left: 0, right: 0, child: ScrollEdgeFade()),
          if (status != null && pinned)
            Positioned(
              top: toolbarTop + AvoSizes.toolbarButton + AvoSpacing.xs,
              left: _bandMargin,
              right: _bandMargin,
              // On the floating layer the band is glass, so the
              // conversation scrolls on under it (P2-9).
              child: Semantics(
                container: true,
                sortKey: const OrdinalSortKey(1.5),
                child: GlassSurface(
                  shape: GlassShape.rounded,
                  radius: _bandRadius,
                  child: KeyedSubtree(key: _statusKey, child: status),
                ),
              ),
            ),
          Positioned(
            top: toolbarTop,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _collapsed,
              builder: (context, collapsed, _) => Semantics(
                container: true,
                sortKey: const OrdinalSortKey(1),
                child: Stack(
                  children: [
                    GlassToolbar(
                      // Large text: the title no longer fits the button row;
                      // the toolbar gives it its own line (no fade there).
                      title: titleInRow || !collapsed ? null : AppBrand.name,
                      trailing: [
                        GlassIconButton(
                          icon: const AvoIcon(AvoIcons.plusBubble),
                          semanticLabel: context.tr('avo_new_conversation'),
                          onPressed: turns.isEmpty ? null : _newConversation,
                        ),
                      ],
                    ),
                    if (titleInRow)
                      Positioned.fill(child: _InlineTitle(shown: collapsed)),
                  ],
                ),
              ),
            ),
          ),
          const _BottomEdgeFade(),
          _TitleForVoiceOver(scroll: _scroll, collapsed: _collapsed, top: top),
          AccessoryDock(
            // The undo toast rests 8 pt above the composer (and its chip),
            // never on it (its tap guard would swallow a tap into the
            // field). The field grows with the text size and wrapped text,
            // so its top follows every edit; only the clearance rebuilds.
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, composer) => AvoToastClearance(
                top: (context) =>
                    AccessoryDock.bottomOffset(context) +
                    _composerHeight(
                      context,
                      value.text.isEmpty
                          ? context.tr('avo_input_placeholder')
                          : value.text,
                    ) +
                    (showChip ? AvoSizes.hitTarget + _contextChipGap : 0.0),
                child: composer!,
              ),
              child: Semantics(
                container: true,
                sortKey: const OrdinalSortKey(3),
                child: AvoComposer(
                  key: _composerKey,
                  controller: _controller,
                  focusNode: _focus,
                  enabled: aiOn,
                  photoMenuItems: _photoItems(),
                  responding: chat.isWorking,
                  onStop: chat.stop,
                  onSend: (text) => _send(text, typed: true),
                  above: showChip
                      ? AvoContextChip(
                          name: contextName,
                          onRemove: _removeContext,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _roundKey(AvoTurn turn) => 'avo-turn-${turn.id}';
}

/// Space the conversation keeps free at the bottom: composer, context
/// capsule and a gap above the tab bar or the keyboard.
double _bottomSpace(BuildContext context, {required bool showChip}) {
  final chip = showChip ? AvoSizes.hitTarget + _contextChipGap : 0.0;
  return AccessoryDock.bottomOffset(context) +
      AvoSizes.accessoryHeight +
      chip +
      AvoSpacing.l;
}

/// The end of the conversation: room for the composer. The only part of
/// the list that reads the keyboard inset; it reports each change, so the
/// screen can keep a conversation anchored at its end (P2-4, P2-5).
class _BottomSpace extends StatefulWidget {
  const _BottomSpace({required this.showChip, required this.onKeyboardMoved});

  final bool showChip;
  final VoidCallback onKeyboardMoved;

  @override
  State<_BottomSpace> createState() => _BottomSpaceState();
}

class _BottomSpaceState extends State<_BottomSpace> {
  double? _keyboard;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (_keyboard != null && keyboard != _keyboard) widget.onKeyboardMoved();
    _keyboard = keyboard;
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _bottomSpace(context, showChip: widget.showChip));
}

/// One round in the list, the same wrapper for every round, so the newest
/// one keeps its state when a newer round arrives. The last round is at
/// least as tall as the space between the head (or the band) and the
/// composer, so a new round can glide up under the head; that space follows
/// the keyboard, which only this widget reads.
class _RoundFrame extends StatelessWidget {
  const _RoundFrame({
    super.key,
    required this.gap,
    required this.last,
    required this.turnTop,
    required this.showChip,
    required this.child,
  });

  final double gap;
  final bool last;
  final double turnTop;
  final bool showChip;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final minHeight = last
        ? (MediaQuery.sizeOf(context).height -
                  turnTop -
                  _bottomSpace(context, showChip: showChip))
              .clamp(0.0, double.infinity)
        : 0.0;
    return Padding(
      padding: EdgeInsets.only(top: gap),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Align(alignment: Alignment.topCenter, child: child),
      ),
    );
  }
}

/// Finds the small title in the head (tests).
@visibleForTesting
const avoInlineTitleKey = ValueKey('avo-inline-title');

/// The small title "Avo" in the head, faded in once the large title has
/// passed under the head and out before it comes back (Reduce Motion: at
/// once). Not built at all while hidden, so it is never found or read
/// twice. Kept clear of the trailing button on both sides, so it stays
/// centred on the screen.
class _InlineTitle extends StatefulWidget {
  const _InlineTitle({required this.shown});

  final bool shown;

  @override
  State<_InlineTitle> createState() => _InlineTitleState();
}

class _InlineTitleState extends State<_InlineTitle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _opacity;

  @override
  void initState() {
    super.initState();
    _opacity = AnimationController(
      vsync: this,
      value: widget.shown ? 1 : 0,
      duration: AvoMotion.fadeReduced,
    );
  }

  @override
  void didUpdateWidget(covariant _InlineTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown == oldWidget.shown) return;
    final target = widget.shown ? 1.0 : 0.0;
    if (context.reduceMotion) {
      _opacity.value = target;
    } else {
      _opacity.animateTo(target, curve: Curves.easeInOut);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const side = AvoSpacing.screen + AvoSizes.toolbarButton + AvoSpacing.s;
    return AnimatedBuilder(
      animation: _opacity,
      builder: (context, _) {
        if (!widget.shown && _opacity.value == 0) {
          return const SizedBox.shrink();
        }
        return IgnorePointer(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: side),
            child: Center(
              child: Opacity(
                opacity: _opacity.value,
                // Fading out it is no longer read (the large title is).
                child: ExcludeSemantics(
                  key: avoInlineTitleKey,
                  excluding: !widget.shown,
                  child: Semantics(
                    header: true,
                    child: Text(
                      AppBrand.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.text(AvoTextStyle.headline),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// [StatusRow] heights, measured once per text, width and text settings
/// instead of on every build (P3-13). Holds the few current entries.
class _StatusHeights {
  final _cache =
      <(String, double, TextStyle, TextScaler, bool, TextDirection), double>{};

  double of(BuildContext context, String text, double width) {
    final key = (
      text,
      width,
      context.text(AvoTextStyle.subhead),
      MediaQuery.textScalerOf(context),
      MediaQuery.boldTextOf(context),
      Directionality.of(context),
    );
    final known = _cache[key];
    if (known != null) return known;
    if (_cache.length >= _maxEntries) _cache.clear();
    return _cache[key] = _statusRowHeight(context, text, width);
  }

  static const _maxEntries = 8;
}

// Mirrors StatusRow (Teil A): 16 pt symbol at subhead 15, 8 pt gap, 12 pt
// above and below the text, at least 44 pt, 16 pt side margins.
const double _statusSymbol = 16;
const double _statusSubheadAtLarge = 15;
const double _statusGap = AvoSpacing.s;
const double _statusVertical = AvoSpacing.m;

/// The height a [StatusRow] with [text] takes at [screenWidth], measured
/// with the same text resolution as `Text` (Dynamic Type, Bold Text).
double _statusRowHeight(BuildContext context, String text, double screenWidth) {
  final typography = context.typography;
  final symbol =
      _statusSymbol *
      typography.sizeOf(AvoTextStyle.subhead) /
      _statusSubheadAtLarge;
  final style = context.text(AvoTextStyle.subhead);
  final painter =
      TextPainter(
        text: TextSpan(
          text: text,
          style: MediaQuery.boldTextOf(context)
              ? style.merge(const TextStyle(fontWeight: FontWeight.bold))
              : style,
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(
        maxWidth: math.max(
          0,
          screenWidth - 2 * AvoSpacing.screen - symbol - _statusGap,
        ),
      );
  final height = painter.height + 2 * _statusVertical;
  painter.dispose();
  return math.max(AvoSizes.hitTarget, height);
}

/// The large title "Avo" for VoiceOver, placed over the scrolling title so
/// it is read first (Kap. 3.6). Once the title has collapsed into the
/// toolbar, the toolbar's title takes over.
class _TitleForVoiceOver extends StatelessWidget {
  const _TitleForVoiceOver({
    required this.scroll,
    required this.collapsed,
    required this.top,
  });

  final ScrollController scroll;
  final ValueListenable<bool> collapsed;
  final double top;

  @override
  Widget build(BuildContext context) {
    final height = context.typography.lineHeightOf(AvoTextStyle.largeTitle);
    return ListenableBuilder(
      listenable: Listenable.merge([scroll, collapsed]),
      builder: (context, _) {
        if (collapsed.value) return const SizedBox.shrink();
        final offset = scroll.hasClients ? scroll.offset : 0.0;
        return Positioned(
          top: top - offset,
          left: AvoSpacing.screen,
          right: AvoSpacing.screen,
          height: height,
          child: IgnorePointer(
            child: Semantics(
              container: true,
              header: true,
              label: AppBrand.name,
              sortKey: const OrdinalSortKey(0),
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }
}

/// Kap. 2.11, 12.1: a short soft edge behind the composer, from clear to
/// the background over [_bottomFade] points, solid from the top of the
/// placeholder line ("Frag Avo …", #6C6C70 on glass) down, so dark content
/// never sits right behind it, while the top of the glass and the space
/// above it still show the conversation scrolling on under it (F5 P1-2). With
/// Reduce Transparency the glass is opaque by itself. Follows the composer
/// up with the keyboard; a direct child of the screen's [Stack].
class _BottomEdgeFade extends StatelessWidget {
  const _BottomEdgeFade();

  @override
  Widget build(BuildContext context) {
    final base = context.colors.background;
    // The composer's resting height, as [AvoComposerField] lays it out: one
    // body line with its D2 inset, at least the accessory height.
    final typography = context.typography;
    final inset =
        AvoSizes.accessoryHeight -
        AvoTypography.forFactor(1).lineHeightOf(AvoTextStyle.body);
    final field = math.max(
      AvoSizes.accessoryHeight,
      typography.lineHeightOf(AvoTextStyle.body) + inset,
    );
    final line = typography.lineHeightOf(AvoTextStyle.body);
    final height =
        AccessoryDock.bottomOffset(context) + (field + line) / 2 + _bottomFade;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [base.withValues(alpha: 0), base, base],
                stops: [0, _bottomFade / height, 1],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What VoiceOver says for a photo Avo could not use: the text its card
/// shows ([avoPhotoErrorTitle]), so the specific reason, not a general
/// "Das hat nicht geklappt." The general error also says its second line.
@visibleForTesting
String avoPhotoErrorAnnouncement(BuildContext context, AvoPhotoErrorCard card) {
  final words = avoPhotoErrorTitle(context, card);
  final subtitle = words.subtitle;
  return subtitle == null ? words.title : '${words.title} $subtitle';
}
