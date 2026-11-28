import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:share_plus/share_plus.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';

// Kap. 2.3: every word fades in over 120 ms (only opacity, so also under
// Reduce Motion).
const Duration _wordFade = Duration(milliseconds: 120); // D2
const double _bodyLeading = 23 / 17; // D2 Body 17/23 for Avo's text
const double _bulletIndent = AvoSpacing.l; // Kap. 2.3: 16 pt
const double _paragraphGap = AvoSpacing.s;

/// One block of Avo's text: a paragraph or a bullet.
@immutable
class AvoTextBlock {
  const AvoTextBlock(this.chars, {this.bullet = false});

  /// The visible characters with their index in the source text, so the
  /// fade can follow the stream through the markup.
  final List<(int, String)> chars;
  final bool bullet;

  String get text => chars.map((c) => c.$2).join();
}

/// Splits Avo's answer into paragraphs and bullets. Bullets start with
/// "- ", "* " or "• "; headings lose their "#", bold loses its "**" (Kap.
/// 2.3: no headings, no bold in Avo's text). Blank lines end a paragraph,
/// single line breaks stay.
List<AvoTextBlock> parseAvoText(String source) =>
    parseAvoTextFrom(source, 0).blocks;

/// Parses [source] from [start] (a line start where no paragraph is open,
/// e.g. a previous [AvoTextParse.stableEnd]). Indices stay those of
/// [source], so the blocks match a full [parseAvoText].
@visibleForTesting
AvoTextParse parseAvoTextFrom(String source, int start) {
  final blocks = <AvoTextBlock>[];
  var paragraph = <(int, String)>[];
  var stableEnd = start;
  var stableCount = 0;

  void flush() {
    while (paragraph.isNotEmpty && paragraph.last.$2.trim().isEmpty) {
      paragraph.removeLast();
    }
    if (paragraph.isNotEmpty) blocks.add(AvoTextBlock(paragraph));
    paragraph = <(int, String)>[];
  }

  var offset = start;
  for (final line in source.substring(start).split('\n')) {
    final lineStart = offset;
    offset += line.length + 1;
    // No paragraph open here: whatever follows, the blocks so far are
    // final, so a stream can resume parsing at this line.
    if (paragraph.isEmpty) {
      stableEnd = lineStart;
      stableCount = blocks.length;
    }
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty) {
      flush();
      continue;
    }
    final lead = line.length - trimmed.length;
    var skip = 0;
    var bullet = false;
    final marker = RegExp(r'^([-*•])\s+').firstMatch(trimmed);
    final heading = RegExp(r'^#{1,6}\s+').firstMatch(trimmed);
    if (marker != null) {
      bullet = true;
      skip = marker.end;
    } else if (heading != null) {
      skip = heading.end;
    }
    final chars = <(int, String)>[];
    var i = lead + skip;
    while (i < line.length) {
      if (line.startsWith('**', i)) {
        i += 2;
        continue;
      }
      chars.add((lineStart + i, line[i]));
      i++;
    }
    if (bullet) {
      flush();
      blocks.add(AvoTextBlock(chars, bullet: true));
    } else {
      if (paragraph.isNotEmpty) paragraph.add((lineStart - 1, '\n'));
      paragraph.addAll(chars);
    }
  }
  flush();
  return AvoTextParse(blocks, stableEnd: stableEnd, stableCount: stableCount);
}

/// The result of [parseAvoTextFrom].
@immutable
class AvoTextParse {
  const AvoTextParse(
    this.blocks, {
    required this.stableEnd,
    required this.stableCount,
  });

  final List<AvoTextBlock> blocks;

  /// The last line start with no open paragraph: text appended to the
  /// source cannot change the first [stableCount] blocks.
  final int stableEnd;
  final int stableCount;
}

/// Opens the long-press menu of a message (Kap. 2.2/2.3, P3-16). A message
/// that fits on the screen lifts as a preview with the menu beside it; a
/// longer one opens the menu at the finger, so the menu never lands off
/// screen.
void showAvoMessageMenu(
  BuildContext anchor, {
  required Offset finger,
  required List<AvoMenuEntry> items,
  required Widget preview,
}) {
  final rect = _globalRect(anchor);
  final padding = MediaQuery.paddingOf(anchor);
  final screen = MediaQuery.sizeOf(anchor);
  final fits =
      rect != null &&
      rect.top >= padding.top &&
      rect.bottom <= screen.height - padding.bottom &&
      rect.height <= screen.height * _previewMaxShare;
  unawaited(
    showAvoMenu(
      anchor,
      items: items,
      preview: fits ? preview : null,
      anchorRect: fits
          ? rect
          : Rect.fromCenter(center: finger, width: 1, height: 1),
    ),
  );
}

/// A message taller than this share of the screen opens its menu at the
/// finger without a preview (room is left for the menu).
const double _previewMaxShare = 0.45;

Rect? _globalRect(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Avo's answer: no bubble, full content width, 17/23 in the label colour
/// (Kap. 2.3). New words fade in while [text] grows. VoiceOver reads it with
/// "Avo:" in front. A long press offers "Kopieren" and "Teilen".
class AvoMessageText extends StatefulWidget {
  const AvoMessageText({super.key, required this.text});

  final ValueListenable<String> text;

  @override
  State<AvoMessageText> createState() => _AvoMessageTextState();
}

class _AvoMessageTextState extends State<AvoMessageText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade;

  /// Source characters before this index are fully visible.
  int _settled = 0;

  /// Characters from [_settled] up to here are fading in.
  int _length = 0;

  /// Parse cache: blocks that later text cannot change, and the source up
  /// to where they end. Only the rest is parsed again per chunk (P2-6).
  List<AvoTextBlock> _stable = const [];
  String _stablePrefix = '';
  List<AvoTextBlock> _blocks = const [];
  String _parsed = '';

  /// What VoiceOver reads. Updated when a fade ends (the stream paused or
  /// finished), not per chunk, so VoiceOver isn't re-fed the whole answer.
  String _label = '';

  /// Finished blocks, built once (they never rebuild during a fade).
  final Map<AvoTextBlock, Widget> _staticBlocks = {};
  TextStyle? _staticStyle;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(vsync: this, duration: _wordFade, value: 1)
      ..addStatusListener(_onFade);
    _settled = _length = widget.text.value.length;
    _label = _labelOf(_parse(widget.text.value));
    widget.text.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant AvoMessageText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      oldWidget.text.removeListener(_onText);
      widget.text.addListener(_onText);
      _settled = _length = widget.text.value.length;
      _fade.value = 1;
      _label = _labelOf(_parse(widget.text.value));
    }
  }

  List<AvoTextBlock> _parse(String source) {
    if (source == _parsed) return _blocks;
    if (!source.startsWith(_stablePrefix)) {
      _stable = const [];
      _stablePrefix = '';
    }
    final tail = parseAvoTextFrom(source, _stablePrefix.length);
    _blocks = [..._stable, ...tail.blocks];
    _stable = [..._stable, ...tail.blocks.take(tail.stableCount)];
    _stablePrefix = source.substring(0, tail.stableEnd);
    _parsed = source;
    return _blocks;
  }

  static String _labelOf(List<AvoTextBlock> blocks) =>
      blocks.map((b) => b.text).join('\n');

  void _onText() {
    final length = widget.text.value.length;
    setState(() {
      if (length < _length) {
        // Replaced (a tool started): show the new text as it is.
        _settled = _length = length;
        _fade.value = 1;
        _label = _labelOf(_parse(widget.text.value));
        return;
      }
      // The previous words are done; the new ones start their fade.
      _settled = _length;
      _length = length;
      _fade.forward(from: 0);
    });
  }

  void _onFade(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    setState(() {
      _settled = _length;
      _label = _labelOf(_parse(widget.text.value));
    });
  }

  @override
  void dispose() {
    widget.text.removeListener(_onText);
    _fade.dispose();
    super.dispose();
  }

  void _menu(BuildContext anchor, Offset finger, Widget preview) {
    final text = widget.text.value;
    showAvoMessageMenu(
      anchor,
      finger: finger,
      preview: preview,
      items: [
        AvoMenuItem(
          label: anchor.tr('avo_copy'),
          onSelected: () => Clipboard.setData(ClipboardData(text: text)),
        ),
        AvoMenuItem(
          label: anchor.tr('share'),
          onSelected: () => _share(anchor, text),
        ),
      ],
    );
  }

  void _share(BuildContext anchor, String text) {
    // iPad needs the rect the share popover points at.
    final origin = anchor.mounted ? _globalRect(anchor) : null;
    unawaited(Share.share(text, sharePositionOrigin: origin));
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.text.value;
    if (source.trim().isEmpty) return const SizedBox.shrink();
    final blocks = _parse(source);
    final base = context.text(AvoTextStyle.body).copyWith(height: _bodyLeading);
    final label = context.colors.label;
    if (_staticStyle != base) {
      _staticStyle = base;
      _staticBlocks.clear();
    }
    // Drop blocks that are gone (a replaced answer).
    if (_staticBlocks.length > blocks.length) {
      final live = blocks.toSet();
      _staticBlocks.removeWhere((b, _) => !live.contains(b));
    }

    Widget spansOf(AvoTextBlock b, double alpha) {
      final spans = <TextSpan>[];
      final buffer = StringBuffer();
      bool? fading;
      void push() {
        if (buffer.isEmpty) return;
        spans.add(
          TextSpan(
            text: buffer.toString(),
            style: fading == true
                ? TextStyle(color: label.withValues(alpha: alpha))
                : null,
          ),
        );
        buffer.clear();
      }

      for (final (index, char) in b.chars) {
        final f = index >= _settled;
        if (fading != null && f != fading) push();
        fading = f;
        buffer.write(char);
      }
      push();
      return Text.rich(TextSpan(style: base, children: spans));
    }

    // Only blocks with fading words follow the fade; finished ones are
    // built once and stay put while the next words fade in.
    Widget block(AvoTextBlock b) {
      final fading = b.chars.isNotEmpty && b.chars.last.$1 >= _settled;
      if (!fading) {
        return _staticBlocks[b] ??= spansOf(b, 1);
      }
      _staticBlocks.remove(b);
      return AnimatedBuilder(
        animation: _fade,
        builder: (context, _) => spansOf(b, _fade.value),
      );
    }

    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (i > 0) children.add(const SizedBox(height: _paragraphGap));
      if (b.bullet) {
        children.add(
          Padding(
            padding: const EdgeInsetsDirectional.only(start: AvoSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _bulletIndent,
                  child: Text('•', style: base),
                ),
                Expanded(child: block(b)),
              ],
            ),
          ),
        );
      } else {
        children.add(block(b));
      }
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );

    return Builder(
      builder: (anchor) => GestureDetector(
        // VoiceOver gets "Kopieren" and "Teilen" as custom actions instead.
        excludeFromSemantics: true,
        // At the finger (P1-3): a long answer is taller than the screen.
        onLongPressStart: (details) => _menu(
          anchor,
          details.globalPosition,
          // The lifted text sits on the chat background, as in the chat.
          ColoredBox(color: context.colors.background, child: column),
        ),
        child: Semantics(
          container: true,
          customSemanticsActions: {
            CustomSemanticsAction(label: context.tr('avo_copy')): () =>
                Clipboard.setData(ClipboardData(text: widget.text.value)),
            CustomSemanticsAction(label: context.tr('share')): () =>
                _share(anchor, widget.text.value),
          },
          label: '${context.tr('avo_a11y_prefix')} $_label',
          child: ExcludeSemantics(child: column),
        ),
      ),
    );
  }
}
