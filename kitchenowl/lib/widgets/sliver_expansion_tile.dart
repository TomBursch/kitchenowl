import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/services/storage/storage.dart';
import 'package:sliver_tools/sliver_tools.dart';

class SliverExpansionTile extends StatefulWidget {
  final Duration animationDuration;
  final Widget title;
  final Widget sliver;
  final bool startCollapsed;
  final CrossAxisAlignment titleCrossAxisAlignment;
  final String? expansionPreferenceKey;

  const SliverExpansionTile({
    super.key,
    this.animationDuration = const Duration(milliseconds: 150),
    required this.title,
    required this.sliver,
    this.startCollapsed = false,
    this.titleCrossAxisAlignment = CrossAxisAlignment.end,
    this.expansionPreferenceKey,
  });

  @override
  State<SliverExpansionTile> createState() => _SliverExpansionTileState();
}

class _SliverExpansionTileState extends State<SliverExpansionTile> {
  late bool isExpanded;
  bool _hasUserChangedExpansion = false;

  @override
  void initState() {
    super.initState();
    isExpanded = !widget.startCollapsed;
    _restoreExpansion();
  }

  Future<void> _restoreExpansion() async {
    final key = widget.expansionPreferenceKey;
    if (key == null) return;

    final savedExpansion =
        await PreferenceStorage.getInstance().readBool(key: key);
    if (!mounted || _hasUserChangedExpansion || savedExpansion == null) return;

    setState(() {
      isExpanded = savedExpansion;
    });
  }

  Future<void> _toggleExpansion() async {
    final expanded = !isExpanded;
    setState(() {
      isExpanded = expanded;
      _hasUserChangedExpansion = true;
    });

    final key = widget.expansionPreferenceKey;
    if (key != null) {
      await PreferenceStorage.getInstance()
          .writeBool(key: key, value: expanded);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: AnimatedPadding(
            padding: EdgeInsets.only(bottom: isExpanded ? 8 : 4),
            duration: widget.animationDuration,
            child: InkWell(
              onTap: _toggleExpansion,
              child: Row(
                crossAxisAlignment: widget.titleCrossAxisAlignment,
                children: [
                  Expanded(
                    child: widget.title,
                  ),
                  IconButton(
                    onPressed: _toggleExpansion,
                    icon: AnimatedRotation(
                      duration: widget.animationDuration,
                      turns: isExpanded ? 0 : .25,
                      child: const Icon(Icons.expand_more_rounded),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ),
        SliverAnimatedSwitcher(
          duration: widget.animationDuration,
          child: !isExpanded
              ? const SliverToBoxAdapter(child: SizedBox())
              : widget.sliver,
        ),
      ],
    );
  }
}
