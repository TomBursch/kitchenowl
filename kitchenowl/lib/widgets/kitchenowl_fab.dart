import 'package:animations/animations.dart';
import 'package:kitchenowl/widgets/adaptive_surface.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

class KitchenOwlFab extends StatelessWidget {
  final Widget Function(BuildContext, void Function({Object? returnValue}))?
      openBuilder;
  final Function(Object?)? onClosed;
  final VoidCallback? onPressed;
  final Widget? child;
  final IconData? icon;
  final String? tooltip;
  final Object? heroTag;

  const KitchenOwlFab({
    super.key,
    required Widget Function(BuildContext, void Function({Object? returnValue}))
        this.openBuilder,
    this.onClosed,
    this.icon = Icons.add,
    this.tooltip,
    this.heroTag,
  })  : onPressed = null,
        child = null;

  const KitchenOwlFab.action({
    super.key,
    required this.onPressed,
    required Widget this.child,
    this.tooltip,
    this.heroTag,
  })  : openBuilder = null,
        onClosed = null,
        icon = null;

  Widget _buildButton(
    BuildContext context, {
    required VoidCallback? onPressed,
    required Widget child,
  }) {
    if (!AdaptiveSurface.useGlass(context)) {
      return FloatingActionButton(
        heroTag: heroTag,
        tooltip: tooltip,
        onPressed: onPressed,
        child: child,
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    final baseStyle = AdaptiveSurface.glassStyleFor(
      context,
      cornerRadius: 28,
      tinted: true,
      showShadow: false,
    );

    return LiquidGlassFab(
      heroTag: heroTag,
      tooltip: tooltip,
      onPressed: onPressed,
      foregroundColor: colorScheme.primary,
      style: baseStyle.copyWith(
        shadow: LiquidGlassFab.defaultStyle.shadow,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: colorScheme.primary),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (openBuilder == null) {
      return _buildButton(
        context,
        onPressed: onPressed,
        child: child!,
      );
    }

    if (AdaptiveSurface.useGlass(context)) {
      return _buildButton(
        context,
        onPressed: () async {
          final result = await Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<Object?>(
              builder: (ctx) => openBuilder!(
                ctx,
                ({Object? returnValue}) => Navigator.of(ctx).pop(returnValue),
              ),
            ),
          );
          onClosed?.call(result);
        },
        child: Icon(icon),
      );
    }

    return OpenContainer(
      useRootNavigator: true,
      transitionType: ContainerTransitionType.fade,
      openBuilder: openBuilder!,
      openColor: Theme.of(context).scaffoldBackgroundColor,
      onClosed: onClosed,
      tappable: false,
      clipBehavior: Clip.none,
      closedShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(14),
        ),
      ),
      closedColor:
          Theme.of(context).floatingActionButtonTheme.backgroundColor ??
              Theme.of(context).colorScheme.secondary,
      closedBuilder: (
        BuildContext context,
        VoidCallback openContainer,
      ) {
        return FloatingActionButton(
          heroTag: heroTag,
          tooltip: tooltip,
          onPressed: openContainer,
          child: Icon(
            icon,
            color: Theme.of(context).colorScheme.onSecondary,
          ),
        );
      },
    );
  }
}
