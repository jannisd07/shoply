import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';

// D2 avatars (D2-Home, D2-Liste, X-Einkaufsmodus).
const double _ringWidth = 2; // D2 `box-shadow: 0 0 0 2px`
const double _stackOverlap = 6; // D2 `margin-left: -6px`

/// The initial fills this share of the circle's height (D2: 13 pt letter in
/// a 28 pt avatar, 11 pt in 24 pt).
const double _initialBoxFactor = 0.62; // D2

/// Presence dot ring and the one pulse it plays when it appears.
const double _presenceRing = 2; // D2 X-Einkaufsmodus
const double _pulseGrowth = 1.2; // halo grows to 2.2 × the dot
const double _pulseAlpha = 0.45;

/// A person's avatar: their photo, or the first letter of [name] on a
/// coloured circle (D2: white on the member colour, or tint on `tintSoft`).
///
/// Decorative for VoiceOver: the row or chip around it says who it is
/// ("Geteilt mit Lena"). The letter is a glyph scaled to the circle, so it
/// does not follow Dynamic Type (like iOS badges).
class Avatar extends StatelessWidget {
  /// Creates an avatar of [size] pt.
  const Avatar({
    super.key,
    required this.name,
    this.size = 28,
    this.color,
    this.image,
    this.ring = false,
    this.ringColor,
  });

  /// The person's name; its first letter is shown when there is no photo.
  final String name;

  /// Diameter in points (Konzept 00 §12.29: 20, 28, 36 or 64).
  final double size;

  /// Member colour (data, for example from the list). With it the letter is
  /// white ([AvoColors.onTint]); without it the avatar is tint on
  /// [AvoColors.tintSoft].
  final Color? color;

  /// Profile photo, cropped to the circle. Falls back to the letter when it
  /// fails to load.
  final ImageProvider? image;

  /// Draws a 2 pt ring around the circle in [ringColor], to separate
  /// overlapping avatars (D2 stacks).
  final bool ring;

  /// Colour of the [ring]: the surface behind the avatar. Defaults to
  /// [AvoColors.surface]; pass [AvoColors.background] on the grouped screen
  /// background (D2-Liste header).
  final Color? ringColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = color ?? colors.tintSoft;
    final letter = Avatar.initialOf(name);
    final face = _Glyph(
      text: letter,
      size: size,
      color: color == null ? colors.tint : colors.onTint,
    );
    final photo = image;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: fill,
            shape: CircleBorder(
              side: ring
                  ? BorderSide(
                      color: ringColor ?? colors.surface,
                      width: _ringWidth,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    )
                  : BorderSide.none,
            ),
          ),
          child: photo == null
              ? face
              : ClipOval(
                  child: Image(
                    image: photo,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (context, error, stack) => face,
                  ),
                ),
        ),
      ),
    );
  }

  /// The upper-case first character of [name] ("lena" gives "L"), or an
  /// empty string for an empty name.
  static String initialOf(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.characters.first.toUpperCase();
  }
}

/// A letter or a short text ("+2") scaled to fit a circle of [size].
class _Glyph extends StatelessWidget {
  const _Glyph({required this.text, required this.size, required this.color});

  final String text;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Center(
      child: SizedBox(
        width: size * 0.8,
        height: size * _initialBoxFactor,
        child: FittedBox(
          child: Text(
            text,
            maxLines: 1,
            style: context.text(
              AvoTextStyle.caption1,
              weight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// Overlapping avatars of the people a list is shared with (D2: 24 pt,
/// 6 pt overlap, 2 pt ring).
///
/// Shows the first [max] people; more are summed up as "+n". VoiceOver reads
/// [semanticLabel] (for example "Geteilt mit Jannis, Lena und Mia") like a
/// text: inside a row or card button it is appended to that sentence.
/// Without it the stack is decorative.
class AvatarStack extends StatelessWidget {
  /// Creates a stack for [names].
  const AvatarStack({
    super.key,
    required this.names,
    this.size = 24,
    this.max = 3,
    this.colors,
    this.ringColor,
    this.semanticLabel,
  });

  /// The people, in display order.
  final List<String> names;

  /// Diameter of each avatar.
  final double size;

  /// How many avatars are drawn before the rest becomes "+n".
  final int max;

  /// Member colours, matched to [names] by index; missing entries use tint
  /// on [AvoColors.tintSoft].
  final List<Color?>? colors;

  /// Colour of the separating rings: the surface behind the stack. Defaults
  /// to [AvoColors.surface].
  final Color? ringColor;

  /// The whole stack for VoiceOver, for example "Geteilt mit Lena". Pass a
  /// translated text; without it the stack is decorative.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final tokens = context.colors;
    final limit = max < 1 ? 1 : max;
    final shown = names.length > limit ? limit : names.length;
    final extra = names.length - shown;
    final count = shown + (extra > 0 ? 1 : 0);
    final step = size - _stackOverlap;
    final ring = ringColor ?? tokens.surface;

    final children = <Widget>[
      for (var i = 0; i < shown; i++)
        PositionedDirectional(
          start: i * step,
          top: 0,
          child: Avatar(
            name: names[i],
            size: size,
            color: (colors != null && i < colors!.length) ? colors![i] : null,
            ring: true,
            ringColor: ring,
          ),
        ),
      if (extra > 0)
        PositionedDirectional(
          start: shown * step,
          top: 0,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: tokens.surface,
              shape: CircleBorder(
                side: BorderSide(
                  color: ring,
                  width: _ringWidth,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
            ),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: tokens.fill,
                shape: const CircleBorder(),
              ),
              child: SizedBox.square(
                dimension: size,
                child: _Glyph(text: '+$extra', size: size, color: tokens.label),
              ),
            ),
          ),
        ),
    ];

    final stack = ExcludeSemantics(
      child: SizedBox(
        width: size + (count - 1) * step,
        height: size,
        child: Stack(clipBehavior: Clip.none, children: children),
      ),
    );
    final label = semanticLabel;
    if (label == null) return stack;
    // Not a container: inside a row or card button the label is appended to
    // that element's sentence, like a text would be.
    return Semantics(label: label, child: stack);
  }
}

/// The green "is shopping right now" dot (D2 X-Einkaufsmodus: 9 pt with a
/// 2 pt ring, at the bottom end of an avatar).
///
/// It pulses once when it appears (a halo grows and fades on the standard
/// spring), never again; not at all with Reduce Motion. Decorative for
/// VoiceOver: say "Lena kauft gerade ein" (`common_shopping_now`) in the
/// text next to it.
class PresenceDot extends StatefulWidget {
  /// Creates a presence dot.
  const PresenceDot({super.key, this.size = 9, this.ringColor});

  /// Diameter of the dot without its ring.
  final double size;

  /// Colour of the ring: the surface behind the dot. Defaults to
  /// [AvoColors.background] (D2 `#F2F2F7`).
  final Color? ringColor;

  @override
  State<PresenceDot> createState() => _PresenceDotState();
}

class _PresenceDotState extends State<PresenceDot>
    with SingleTickerProviderStateMixin {
  /// 0 = no halo, 1 = halo fully grown and faded out.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    value: 1,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (context.reduceMotion) return;
    _pulse.value = 0;
    _pulse.animateWith(
      SpringSimulation(AvoMotion.standard, 0, 1, 0, snapToEnd: true),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _PresencePainter(
            pulse: _pulse,
            dot: colors.presence,
            ring: widget.ringColor ?? colors.background,
          ),
        ),
      ),
    );
  }
}

class _PresencePainter extends CustomPainter {
  _PresencePainter({required this.pulse, required this.dot, required this.ring})
    : super(repaint: pulse);

  final Animation<double> pulse;
  final Color dot;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final t = pulse.value.clamp(0.0, 1.0);
    if (t < 1) {
      canvas.drawCircle(
        c,
        (r + _presenceRing) * (1 + _pulseGrowth * t),
        Paint()..color = dot.withValues(alpha: dot.a * _pulseAlpha * (1 - t)),
      );
    }
    canvas
      ..drawCircle(c, r + _presenceRing, Paint()..color = ring)
      ..drawCircle(c, r, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_PresencePainter old) =>
      old.pulse != pulse || old.dot != dot || old.ring != ring;
}
