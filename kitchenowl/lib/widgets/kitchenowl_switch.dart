import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:kitchenowl/widgets/adaptive_surface.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

class KitchenOwlSwitch extends StatelessWidget {
  final bool value;
  final Function(bool)? onChanged;

  const KitchenOwlSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    if (AdaptiveSurface.useGlass(context)) {
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      final glassSwitch = LiquidGlassSwitch(
        value: value,
        onChanged: onChanged ?? (_) {},
        activeColor: theme.colorScheme.secondary,
        inactiveColor:
            isDark ? const Color(0xFF39393D) : const Color(0xFFE9E9EA),
      );
      if (onChanged == null) {
        return IgnorePointer(
          child: Opacity(opacity: 0.4, child: glassSwitch),
        );
      }
      return glassSwitch;
    }

    if (!kIsWeb && Platform.isAndroid) {
      return Switch(
        value: value,
        onChanged: onChanged,
      );
    }

    return Transform.scale(
      scale: 0.9,
      child: CupertinoSwitch(
        value: value,
        activeTrackColor: Theme.of(context).colorScheme.secondary,
        onChanged: onChanged,
      ),
    );
  }
}
