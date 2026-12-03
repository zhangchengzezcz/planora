import 'package:material_ui/material_ui.dart';

/// Pass-through backdrop container (Windows uses native DWM Mica + flat bordered panes).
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

/// Clean flat hairline-bordered surface matching Windows 11 native controls.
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final flat = MediaQuery.highContrastOf(context);
    final shape = BorderRadius.circular(radius);

    return Container(
      decoration: BoxDecoration(
        borderRadius: shape,
        color: flat
            ? colors.surface
            : (dark ? const Color(0xff232428) : Colors.white),
        border: Border.all(
          color: flat
              ? colors.outline
              : (dark
                    ? Colors.white.withValues(alpha: .12)
                    : Colors.black.withValues(alpha: .10)),
          width: 0.9,
        ),
        boxShadow: flat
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
}

/// Flat hairline-bordered capsule button matching the redesigned Windows controls.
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

    final bg = widget.active
        ? accent.withValues(alpha: dark ? .18 : .12)
        : hovered
        ? (dark ? const Color(0xff2a2c32) : const Color(0xfff1f3f6))
        : (dark ? const Color(0xff1d1e23) : Colors.white);
    final border = widget.active
        ? accent.withValues(alpha: dark ? .45 : .38)
        : (dark
              ? Colors.white.withValues(alpha: .11)
              : Colors.black.withValues(alpha: .10));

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
        child: AnimatedScale(
          scale: pressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 110),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            constraints: const BoxConstraints(minHeight: 28),
            padding: widget.padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: bg,
              border: Border.all(color: border, width: 0.9),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: widget.active
                    ? accent
                    : (dark ? Colors.white.withValues(alpha: .90) : colors.onSurface),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? pill
        : Tooltip(message: widget.tooltip!, child: pill);
  }
}

/// Crisp flat segmented control matching Mac `MacModePicker`.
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
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: dark ? const Color(0xff202126) : const Color(0xffe9ebef),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: .09)
              : Colors.black.withValues(alpha: .07),
          width: 0.8,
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
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          padding: EdgeInsets.symmetric(
                            horizontal: childBuilder != null ? 11 : 14,
                            vertical: 5.5,
                          ),
                          decoration: active
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  color: dark ? const Color(0xff383a42) : Colors.white,
                                  border: Border.all(
                                    color: dark
                                        ? Colors.white.withValues(alpha: .14)
                                        : Colors.black.withValues(alpha: .08),
                                    width: 0.8,
                                  ),
                                )
                              : const BoxDecoration(),
                          child: childBuilder != null
                              ? childBuilder!(item, active)
                              : Text(
                                  label(item),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                    color: active ? colors.onSurface : colors.onSurfaceVariant,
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
