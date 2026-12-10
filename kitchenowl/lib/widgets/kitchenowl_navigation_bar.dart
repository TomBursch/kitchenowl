import 'package:kitchenowl/widgets/adaptive_surface.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

class KitchenOwlNavigationDestination {
  final IconData icon;
  final IconData selectedIcon;
  final Widget? iconWidget;
  final String label;
  final String? tooltip;
  final bool isAction;

  const KitchenOwlNavigationDestination({
    required this.icon,
    required this.selectedIcon,
    this.iconWidget,
    required this.label,
    this.tooltip,
    this.isAction = false,
  });
}

class KitchenOwlNavigationBar extends StatelessWidget {
  static const double floatingBarHeight = 62;
  static const double floatingBottomMargin = 8;

  final List<KitchenOwlNavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const KitchenOwlNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (!AdaptiveSurface.useGlass(context)) {
      return NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: destinations
            .map((e) => NavigationDestination(
                  icon: e.iconWidget ?? Icon(e.icon),
                  selectedIcon: Icon(e.selectedIcon),
                  label: e.label,
                  tooltip: e.tooltip,
                ))
            .toList(),
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;
    final barStyle = isDark
        ? LiquidGlassTabBar.defaultDarkStyle
        : LiquidGlassTabBar.defaultStyle;

    final tabIndices = <int>[];
    int? actionIndex;
    for (var i = 0; i < destinations.length; i++) {
      if (destinations[i].isAction && actionIndex == null) {
        actionIndex = i;
      } else {
        tabIndices.add(i);
      }
    }

    final items = tabIndices.map((idx) {
      final e = destinations[idx];
      return LiquidGlassTabBarItem(
        icon: e.iconWidget == null ? e.icon : null,
        selectedIcon: e.iconWidget == null ? e.selectedIcon : null,
        iconBuilder: e.iconWidget != null ? (_, __) => e.iconWidget! : null,
        label: e.label,
      );
    }).toList();

    final mappedSelectedIndex = tabIndices.indexOf(selectedIndex).clamp(
          0,
          items.length - 1,
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final totalWidth = (constraints.maxWidth - 32).clamp(0.0, 360.0);
        final hasAction = actionIndex != null;
        final barWidth = hasAction
            ? (totalWidth - floatingBarHeight - gap).clamp(0.0, 360.0)
            : totalWidth;
        final horizontalInset = (constraints.maxWidth - totalWidth) / 2;
        final bottomInset =
            MediaQuery.paddingOf(context).bottom + floatingBottomMargin;

        final tabBar = LiquidGlassTabBar(
          items: items,
          selectedIndex: mappedSelectedIndex,
          onChanged: (i) => onDestinationSelected(tabIndices[i]),
          onReselected: (i) => onDestinationSelected(tabIndices[i]),
          width: barWidth,
          height: floatingBarHeight,
          alignment: hasAction ? Alignment.bottomLeft : Alignment.bottomCenter,
          margin: EdgeInsets.only(
            left: hasAction ? horizontalInset : 0,
            bottom: floatingBottomMargin,
          ),
          style: barStyle,
          itemStyle: LiquidGlassTabItemStyle(
            selectedColor: colorScheme.primary,
            unselectedColor: colorScheme.onSurface.withValues(alpha: 0.7),
            iconSize: 24,
            labelFontSize: 10,
          ),
          pillStyle: LiquidGlassTabPillStyle(
            mode: LiquidGlassPillMode.impellerOnly,
            animated: true,
            color: colorScheme.primary.withValues(alpha: 0.14),
          ),
        );

        if (!hasAction) return tabBar;

        final actionDest = destinations[actionIndex];
        return Stack(
          fit: StackFit.expand,
          children: [
            tabBar,
            Positioned(
              right: horizontalInset,
              bottom: bottomInset,
              child: Tooltip(
                message: actionDest.tooltip ?? actionDest.label,
                child: LiquidGlassTabBarAction(
                  size: floatingBarHeight,
                  icon: actionDest.iconWidget == null ? actionDest.icon : null,
                  foregroundColor: colorScheme.onSurface.withValues(alpha: 0.8),
                  style: barStyle,
                  touch: const LiquidGlassTouch(
                    flex: LiquidGlassFlex.subtle(),
                  ),
                  onTap: () => onDestinationSelected(actionIndex!),
                  child: actionDest.iconWidget,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
