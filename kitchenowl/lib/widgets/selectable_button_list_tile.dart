import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/styles/dynamic.dart';

class SelectableButtonListTile extends StatefulWidget {
  final String title;
  final IconData? icon;
  final String? description;
  final bool selected;
  final bool raised;
  final void Function()? onPressed;
  final void Function()? onLongPressed;
  final Widget? extraOption;
  final ListStyle listStyle;

  const SelectableButtonListTile({
    super.key,
    required this.title,
    this.icon,
    this.description,
    required this.selected,
    this.onPressed,
    this.onLongPressed,
    this.raised = true,
    this.extraOption,
    this.listStyle = ListStyle.cards,
  });

  @override
  State<SelectableButtonListTile> createState() =>
      _SelectableButtonListTileState();
}

class _SelectableButtonListTileState extends State<SelectableButtonListTile> {
  bool mouseHover = false;

  @override
  Widget build(BuildContext context) {
    final isSmall = widget.listStyle == ListStyle.small;
    final titleTextStyle = isSmall
        ? Theme.of(context).textTheme.bodySmall!
        : Theme.of(context).textTheme.bodyMedium!;
    final descriptionTextStyle = isSmall
        ? Theme.of(context).textTheme.labelSmall!
        : Theme.of(context).textTheme.bodySmall!;
    final Widget listItem = MouseRegion(
      onEnter: (event) {
        setState(() {
          mouseHover = true;
        });
      },
      onExit: (event) {
        setState(() {
          mouseHover = false;
        });
      },
      child: ListTile(
        dense: isSmall,
        visualDensity: isSmall ? VisualDensity.compact : null,
        minVerticalPadding: isSmall ? 0 : null,
        minLeadingWidth: isSmall ? 28 : null,
        horizontalTitleGap: isSmall ? 8 : null,
        leading: widget.selected
            ? Icon(Icons.check_rounded, size: isSmall ? 18 : null)
            : widget.icon != null
                ? Icon(widget.icon,
                    size: isSmall ? 18 : null,
                    color: !widget.raised
                        ? Theme.of(context).iconTheme.color!.withAlpha(85)
                        : Theme.of(context).iconTheme.color!.withAlpha(170))
                : null,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: titleTextStyle.copyWith(
            color: titleTextStyle.color!.withAlpha(widget.raised ? 170 : 85),
          ),
        ),
        selected: widget.selected,
        subtitle: (widget.description?.isNotEmpty ?? false)
            ? Text(
                widget.description!,
                maxLines: isSmall ? 1 : 3,
                overflow: TextOverflow.ellipsis,
                style: descriptionTextStyle.copyWith(
                  color: descriptionTextStyle.color!
                      .withAlpha(widget.raised ? 170 : 85),
                ),
              )
            : null,
        onTap: widget.onPressed,
        onLongPress: widget.onLongPressed,
        contentPadding: const EdgeInsets.only(left: 16, right: 8),
        trailing: (widget.extraOption != null && mouseHover)
            ? widget.extraOption
            : (widget.onLongPressed != null && mouseHover)
                ? IconButton(
                    onPressed: widget.onLongPressed,
                    color: widget.selected
                        ? Theme.of(context).colorScheme.onPrimary
                        : null,
                    icon: const Icon(Icons.more_horiz_rounded),
                  )
                : null,
      ),
    );

    return (widget.listStyle == ListStyle.cards)
        ? Card(
            margin: const EdgeInsets.symmetric(vertical: 4),
            elevation: !widget.raised ? 0 : null,
            color: !widget.raised
                ? ElevationOverlay.applySurfaceTint(
                    Theme.of(context).colorScheme.surface,
                    Theme.of(context).colorScheme.surfaceTint,
                    1.5,
                  )
                : null,
            child: listItem,
          )
        : listItem;
  }
}
