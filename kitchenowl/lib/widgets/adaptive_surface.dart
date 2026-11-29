import 'package:flutter/foundation.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

/// Adaptive surface that renders a [Material] surface on Material platforms
/// (and in high-contrast mode) or a [LiquidGlassLens] on Apple platforms
/// (iOS / macOS).
class AdaptiveSurface extends StatelessWidget {
  final Widget child;
  final double cornerRadius;
  final double? size;
  final double elevation;
  final bool showShadow;
  final bool tinted;
  final bool lite;
  final double opacity;
  final Color? color;
  final LiquidGlassStyle? style;
  final LiquidGlassTouch? touch;

  const AdaptiveSurface({
    super.key,
    required this.child,
    this.cornerRadius = 24,
    this.size,
    this.elevation = 0,
    this.showShadow = true,
    this.tinted = false,
    this.lite = false,
    this.opacity = 1.0,
    this.color,
    this.style,
    this.touch,
  });

  const AdaptiveSurface.circular({
    super.key,
    required this.child,
    this.size = 40,
    this.elevation = 0,
    this.showShadow = false,
    this.tinted = true,
    this.lite = false,
    this.opacity = 1.0,
    this.color,
    this.style,
    this.touch = const LiquidGlassTouch(flex: LiquidGlassFlex.subtle()),
  }) : cornerRadius = 100;

  static bool useGlass(BuildContext context) {
    if (kIsWeb) return false;
    final platform = Theme.of(context).platform;
    if (platform != TargetPlatform.iOS && platform != TargetPlatform.macOS) {
      return false;
    }
    return !MediaQuery.highContrastOf(context);
  }

  static LiquidGlassStyle modalGlassStyleFor(
    BuildContext context, {
    required LiquidGlassStyle base,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return base.copyWith(
      color: isDark ? const Color(0xB81C1C1F) : const Color(0xCCFFFFFF),
      blur: 6,
      saturation: isDark ? 1.2 : 1.5,
    );
  }

  static LiquidGlassStyle glassStyleFor(
    BuildContext context, {
    double cornerRadius = 24,
    bool showShadow = true,
    bool tinted = false,
    bool lite = false,
    double opacity = 1.0,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final Color surfaceColor;
    if (tinted) {
      surfaceColor = isDark
          ? Color.lerp(const Color(0xFF1C1C1F), primary, 0.24)!
              .withValues(alpha: 0.62)
          : Color.lerp(Colors.white, primary, 0.16)!.withValues(alpha: 0.72);
    } else {
      surfaceColor = isDark ? const Color(0x8C1C1C1F) : const Color(0xADFFFFFF);
    }

    return LiquidGlassStyle(
      shape: LiquidGlassShape.continuousRoundedRectangle(
        cornerRadius: cornerRadius,
      ),
      specular: const LiquidGlassLight.specular(),
      color: surfaceColor,
      saturation: isDark ? 1.2 : 1.6,
      blur: 2.5 * opacity,
      refractionIndex: 1.15,
      refractionWidth: 14,
      liteGlass: lite,
      shadow: showShadow
          ? LiquidGlassShadow(blur: 18, opacity: 0.12 * opacity)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (opacity <= 0) {
      return size != null
          ? SizedBox.square(dimension: size, child: child)
          : child;
    }

    final Widget surface;
    if (useGlass(context)) {
      final effectiveRadius =
          (size != null && cornerRadius > size! / 2) ? size! / 2 : cornerRadius;
      surface = LiquidGlassLens(
        style: style ??
            glassStyleFor(
              context,
              cornerRadius: effectiveRadius,
              showShadow: showShadow,
              tinted: tinted,
              lite: lite,
              opacity: opacity,
            ),
        opacity: opacity,
        touch: touch,
        child: child,
      );
    } else {
      final colorScheme = Theme.of(context).colorScheme;
      final isCircular = size != null && cornerRadius >= size! / 2;
      surface = Material(
        shape: isCircular
            ? const CircleBorder()
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(cornerRadius),
              ),
        clipBehavior: Clip.antiAlias,
        elevation: elevation,
        color: color ?? (tinted ? colorScheme.primary : colorScheme.surface),
        child: child,
      );
    }

    if (size != null) {
      return SizedBox.square(dimension: size, child: surface);
    }

    return surface;
  }
}
