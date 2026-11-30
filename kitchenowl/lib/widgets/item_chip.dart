import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/widgets/item_icon.dart';
import 'package:kitchenowl/models/item.dart';

class ItemChip extends StatelessWidget {
  final Item item;
  final String? description;

  const ItemChip({
    super.key,
    required this.item,
    this.description,
  });

  @override
  Widget build(BuildContext context) {
    final icon = buildItemIcon(item);
    return Chip(
      avatar: icon,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
      labelPadding:
          icon != null ? const EdgeInsets.only(left: 1, right: 4) : null,
      label: Text(item.name +
          (description != null
              ? description!.isNotEmpty
                  ? " (${_limitString(description!)})"
                  : ""
              : item is ItemWithDescription &&
                      (item as ItemWithDescription).description.isNotEmpty
                  ? " (${_limitString((item as ItemWithDescription).description)})"
                  : "")),
    );
  }

  String _limitString(String s) {
    return s.length > 15 ? "${s.substring(0, math.min(15, s.length))}..." : s;
  }
}
