import 'package:kitchenowl/widgets/adaptive_surface.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

/// Adaptive alert dialog that renders a [LiquidGlassAlertDialog] on Apple
/// platforms and falls back to Material's [AlertDialog] on other platforms.
class KitchenOwlAlertDialog extends StatelessWidget {
  final Widget? icon;
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final ShapeBorder? shape;
  final bool scrollable;
  final MainAxisAlignment? actionsAlignment;

  const KitchenOwlAlertDialog({
    super.key,
    this.icon,
    this.title,
    this.content,
    this.actions,
    this.shape,
    this.scrollable = false,
    this.actionsAlignment,
  });

  @override
  Widget build(BuildContext context) {
    if (!AdaptiveSurface.useGlass(context)) {
      return AlertDialog(
        icon: icon,
        title: title,
        content: content,
        actions: actions,
        shape: shape,
        scrollable: scrollable,
        actionsAlignment: actionsAlignment,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        type: MaterialType.transparency,
        child: LiquidGlassAlertDialog(
          icon: icon,
          iconColor: colorScheme.onSurface,
          title: title,
          titleTextStyle: theme.textTheme.headlineSmall?.copyWith(
            color: colorScheme.onSurface,
          ),
          content: content != null
              ? IconTheme.merge(
                  data: IconThemeData(color: colorScheme.onSurface),
                  child: content!,
                )
              : null,
          contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
          actions: actions,
          actionsAlignment: actionsAlignment ?? MainAxisAlignment.end,
          scrollable: scrollable,
          style: AdaptiveSurface.modalGlassStyleFor(
            context,
            base: LiquidGlassDialog.defaultStyle,
          ),
        ),
      ),
    );
  }
}
