import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Inherited toggle controlling FlClash-inspired Liquid Glass surfaces on
/// Windows and Android without altering macOS Swift components.
class LiquidGlassScope extends InheritedWidget {
  final bool enabled;

  const LiquidGlassScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  static bool isEnabled(BuildContext context) {
    if (MediaQuery.highContrastOf(context)) return false;
    final scope = context.dependOnInheritedWidgetOfExactType<LiquidGlassScope>();
    return scope?.enabled ?? true;
  }

  @override
  bool updateShouldNotify(LiquidGlassScope oldWidget) =>
      enabled != oldWidget.enabled;
}

class _LiquidGlassShaderCache {
  static ui.FragmentProgram? _program;
  static bool _loading = false;
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  static ui.FragmentProgram? get program {
    if (_program == null && !_loading) {
      unawaited(_ensureLoaded());
    }
    return _program;
  }

  static Future<void> _ensureLoaded() async {
    if (_loading || _program != null) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _loading = true;
    for (final assetPath in const [
      'shaders/liquid_glass.frag',
      'packages/planora/shaders/liquid_glass.frag',
    ]) {
      try {
        _program = await ui.FragmentProgram.fromAsset(assetPath);
        version.value++;
        break;
      } catch (_) {
        // Fallback smoothly to next asset key or pure BackdropFilter glass.
      }
    }
    _loading = false;
  }
}

class _LiquidGlassSheenPainter extends CustomPainter {
  final double radius;
  final Color tint;
  final double highlightAlpha;

  const _LiquidGlassSheenPainter({
    required this.radius,
    required this.tint,
    required this.highlightAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final program = _LiquidGlassShaderCache.program;
    if (program == null) return;
    final shader = program.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, radius);
    shader.setFloat(3, tint.r);
    shader.setFloat(4, tint.g);
    shader.setFloat(5, tint.b);
    shader.setFloat(6, tint.a);
    shader.setFloat(7, highlightAlpha);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_LiquidGlassSheenPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      tint != oldDelegate.tint ||
      highlightAlpha != oldDelegate.highlightAlpha;
}

/// Shared backdrop-blur + refractive specular sheen surface reused across panes and pills.
class LiquidGlassSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final Color? flatColor;
  final Color? borderColor;
  final double blurSigma;
  final double highlightAlpha;

  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.flatColor,
    this.borderColor,
    this.blurSigma = 16,
    this.highlightAlpha = 0.24,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final glassOn = LiquidGlassScope.isEnabled(context);
    final shape = BorderRadius.circular(radius);

    if (!glassOn) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: shape,
          color: flatColor ??
              (MediaQuery.highContrastOf(context)
                  ? colors.surface
                  : (dark ? const Color(0xff232428) : Colors.white)),
          border: Border.all(
            color: borderColor ??
                (MediaQuery.highContrastOf(context)
                    ? colors.outline
                    : (dark
                          ? Colors.white.withValues(alpha: .12)
                          : Colors.black.withValues(alpha: .10))),
            width: 0.9,
          ),
          boxShadow: MediaQuery.highContrastOf(context)
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? .22 : .05),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );
    }

    final glassTint = tint ??
        (dark
            ? const Color(0xff22252d).withValues(alpha: .66)
            : Colors.white.withValues(alpha: .72));
    final rimColor = borderColor ??
        (dark
            ? Colors.white.withValues(alpha: .22)
            : Colors.white.withValues(alpha: .88));

    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: ValueListenableBuilder<int>(
          valueListenable: _LiquidGlassShaderCache.version,
          builder: (context, _, _) {
            return CustomPaint(
              painter: _LiquidGlassSheenPainter(
                radius: radius,
                tint: glassTint,
                highlightAlpha: highlightAlpha,
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      glassTint.withValues(alpha: (glassTint.a + 0.08).clamp(0, 1)),
                      glassTint,
                    ],
                  ),
                  border: Border.all(color: rimColor, width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .26 : .07),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(padding: padding, child: child),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Soft ambient backdrop container pairing subtle depth gradients behind Liquid Glass cards.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Lightweight scene notifier retained for widget API compatibility without offscreen captures.
class GlassCapture extends ChangeNotifier {
  final key = GlobalKey();
  final bool bottom;
  final double band;
  GlassCapture({this.bottom = false, this.band = 84});

  Future<void> load() async {}
  void request() {}
}

/// Clean translucent or hairline-bordered pane matching Windows/Android Liquid Glass preference.
class LiquidPane extends StatelessWidget {
  const LiquidPane({
    super.key,
    required this.child,
    this.capture,
    this.radius = 20,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final GlassCapture? capture;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      radius: radius,
      padding: padding,
      child: child,
    );
  }
}

/// Capsule button supporting interactive FlClash-style Liquid Glass refraction & spring press.
class LiquidPill extends StatefulWidget {
  const LiquidPill({
    super.key,
    required this.child,
    this.onTap,
    this.active = false,
    this.tooltip,
    this.capture,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool active;
  final String? tooltip;
  final GlassCapture? capture;
  final EdgeInsets padding;

  @override
  State<LiquidPill> createState() => _LiquidPillState();
}

class _LiquidPillState extends State<LiquidPill> {
  bool hovered = false;
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;
    final colors = Theme.of(context).colorScheme;
    final glassOn = LiquidGlassScope.isEnabled(context);

    final bg = glassOn
        ? (widget.active
              ? accent.withValues(alpha: dark ? .28 : .18)
              : hovered
              ? (dark
                    ? Colors.white.withValues(alpha: .16)
                    : Colors.white.withValues(alpha: .88))
              : (dark
                    ? const Color(0xff242730).withValues(alpha: .64)
                    : Colors.white.withValues(alpha: .70)))
        : (widget.active
              ? accent.withValues(alpha: dark ? .18 : .12)
              : hovered
              ? (dark ? const Color(0xff2a2c32) : const Color(0xfff1f3f6))
              : (dark ? const Color(0xff1d1e23) : Colors.white));
    final border = widget.active
        ? accent.withValues(alpha: dark ? .52 : .42)
        : (glassOn
              ? (dark
                    ? Colors.white.withValues(alpha: .22)
                    : Colors.white.withValues(alpha: .90))
              : (dark
                    ? Colors.white.withValues(alpha: .11)
                    : Colors.black.withValues(alpha: .10)));

    final capsule = AnimatedScale(
      scale: pressed ? 0.965 : (hovered && glassOn ? 1.015 : 1.0),
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutBack,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: glassOn
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: _innerCapsule(bg, border, dark, accent, colors),
              )
            : _innerCapsule(bg, border, dark, accent, colors),
      ),
    );

    final pill = MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() {
        hovered = false;
        pressed = false;
      }),
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => pressed = true),
        onTapUp: (_) => setState(() => pressed = false),
        onTapCancel: () => setState(() => pressed = false),
        behavior: HitTestBehavior.opaque,
        child: capsule,
      ),
    );
    return widget.tooltip == null
        ? pill
        : Tooltip(message: widget.tooltip!, child: pill);
  }

  Widget _innerCapsule(
    Color bg,
    Color border,
    bool dark,
    Color accent,
    ColorScheme colors,
  ) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      constraints: const BoxConstraints(minHeight: 28),
      padding: widget.padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: bg,
        border: Border.all(color: border, width: 0.95),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: widget.active
              ? accent
              : (dark ? Colors.white.withValues(alpha: .92) : colors.onSurface),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Segmented control supporting toggleable Liquid Glass lens highlights.
class LiquidSegmentedControl<T> extends StatelessWidget {
  final T value;
  final List<T> values;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final GlassCapture? capture;
  final Widget Function(T item, bool active)? childBuilder;
  final String Function(T item)? tooltipBuilder;

  const LiquidSegmentedControl({
    super.key,
    required this.value,
    required this.values,
    required this.label,
    required this.onChanged,
    this.capture,
    this.childBuilder,
    this.tooltipBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final glassOn = LiquidGlassScope.isEnabled(context);

    final track = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: glassOn
            ? (dark
                  ? const Color(0xff1e2027).withValues(alpha: .72)
                  : const Color(0xffe7ebf2).withValues(alpha: .72))
            : (dark ? const Color(0xff202126) : const Color(0xffe9ebef)),
        border: Border.all(
          color: glassOn
              ? (dark
                    ? Colors.white.withValues(alpha: .16)
                    : Colors.white.withValues(alpha: .85))
              : (dark
                    ? Colors.white.withValues(alpha: .09)
                    : Colors.black.withValues(alpha: .07)),
          width: 0.85,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in values)
                Builder(
                  builder: (context) {
                    final active = item == value;
                    final itemWidget = Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: InkWell(
                        onTap: () => onChanged(item),
                        borderRadius: BorderRadius.circular(999),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          padding: EdgeInsets.symmetric(
                            horizontal: childBuilder != null ? 11 : 14,
                            vertical: 5.5,
                          ),
                          decoration: active
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  color: glassOn
                                      ? (dark
                                            ? Colors.white.withValues(alpha: .20)
                                            : Colors.white.withValues(alpha: .94))
                                      : (dark
                                            ? const Color(0xff383a42)
                                            : Colors.white),
                                  border: Border.all(
                                    color: dark
                                        ? Colors.white.withValues(alpha: .18)
                                        : Colors.black.withValues(alpha: .08),
                                    width: 0.8,
                                  ),
                                  boxShadow: glassOn
                                      ? [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: dark ? .24 : .08,
                                            ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ]
                                      : null,
                                )
                              : const BoxDecoration(),
                          child: childBuilder != null
                              ? childBuilder!(item, active)
                              : Text(
                                  label(item),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: active
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: active
                                        ? colors.onSurface
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                        ),
                      ),
                    );
                    final tip = tooltipBuilder?.call(item);
                    return tip != null && tip.isNotEmpty
                        ? Tooltip(message: tip, child: itemWidget)
                        : itemWidget;
                  },
                ),
            ],
          ),
        ),
      ),
    );

    if (!glassOn) return track;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: track,
      ),
    );
  }
}

/// Clean deep studio canvas matching Mac Planora AI workspace (flat, no fake refraction).
class ObsidianSurface extends StatelessWidget {
  const ObsidianSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? const Color(0xff070709) : Theme.of(context).colorScheme.surface,
      child: child,
    );
  }
}

/// Clean floating dark panel for Quick Panel / Tray popup without fake glass distortion.
class SiriObsidianVeil extends StatelessWidget {
  const SiriObsidianVeil({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: const Color(0xff141519),
        border: Border.all(
          color: Colors.white.withValues(alpha: .14),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .42),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
