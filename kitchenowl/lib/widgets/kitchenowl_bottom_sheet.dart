import 'package:kitchenowl/widgets/adaptive_surface.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

/// Displays a modal bottom sheet using [LiquidGlassSheet] on Apple platforms
/// and falls back to Material's [showModalBottomSheet] on other platforms.
Future<T?> showKitchenOwlBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useSafeArea = false,
  Color? barrierColor,
  BoxConstraints? constraints,
  LiquidGlassSheetAnchor anchor = LiquidGlassSheetAnchor.attached,
}) {
  if (!AdaptiveSurface.useGlass(context)) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      showDragHandle: showDragHandle,
      isScrollControlled: isScrollControlled,
      useRootNavigator: useRootNavigator,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      useSafeArea: useSafeArea,
      barrierColor: barrierColor,
      constraints: constraints,
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    clipBehavior: Clip.none,
    showDragHandle: false,
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    barrierColor: barrierColor,
    constraints: constraints,
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: LiquidGlassSheet(
          anchor: anchor,
          grabber: showDragHandle,
          grabberColor: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
          padding: EdgeInsets.zero,
          foregroundColor: colorScheme.onSurface,
          style: AdaptiveSurface.modalGlassStyleFor(
            ctx,
            base: LiquidGlassSheet.defaultStyle,
          ),
          child: builder(ctx),
        ),
      );
    },
  );
}
