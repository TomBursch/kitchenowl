import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/item_icons.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/widgets/image_provider.dart';

Widget? buildItemIcon(Item item) {
  final fallback = ItemIcons.get(item);
  final customIcon = item.customIcon;
  if (customIcon == null) return fallback == null ? null : Icon(fallback);
  return _HouseholdItemImage(filename: customIcon.filename, fallback: fallback);
}

class _HouseholdItemImage extends StatelessWidget {
  final String filename;
  final IconData? fallback;

  const _HouseholdItemImage({required this.filename, required this.fallback});

  @override
  Widget build(BuildContext context) {
    final size = IconTheme.of(context).size ?? 24.0;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    if (pixels <= 0) return const SizedBox.shrink();
    return Image(
      image: ResizeImage(
        getImageProvider(context, filename),
        width: pixels,
        height: pixels,
        policy: ResizeImagePolicy.fit,
      ),
      width: size,
      height: size,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stackTrace) =>
          fallback == null ? const SizedBox.shrink() : Icon(fallback),
    );
  }
}
