import 'package:material_ui/material_ui.dart';

class ChoiceScroll extends StatefulWidget {
  final List<Widget> children;
  final bool collapsable;
  final IconData? icon;
  final void Function()? onCollapse;
  final List<Widget>? actions;

  const ChoiceScroll({
    super.key,
    required this.children,
    this.collapsable = false,
    this.icon,
    this.onCollapse,
    this.actions,
  });

  @override
  State<ChoiceScroll> createState() => _ChoiceScrollState();
}

class _ChoiceScrollState extends State<ChoiceScroll>
    with SingleTickerProviderStateMixin {
  late bool collapsed;
  late final AnimationController _controller;
  late final CurvedAnimation _animation;

  @override
  void initState() {
    super.initState();
    collapsed = widget.collapsable;
    _controller = AnimationController(
      duration: const Duration(milliseconds: 150),
      value: collapsed ? 0.0 : 1.0,
      vsync: this,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );
    _controller.addStatusListener(_onAnimationStatusChanged);
  }

  void _onAnimationStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onAnimationStatusChanged);
    _animation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.collapsable) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: Row(
          children: [
            const SizedBox(width: 12),
            if (widget.actions != null) ...widget.actions!,
            ...widget.children,
            const SizedBox(width: 12),
          ],
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 12),
        if (widget.actions != null) ...widget.actions!,
        IconButton(
          onPressed: () {
            setState(() {
              collapsed = !collapsed;
              if (collapsed) {
                _controller.reverse();
                widget.onCollapse?.call();
              } else {
                _controller.forward();
              }
            });
          },
          icon: Icon(
            collapsed
                ? (widget.icon ?? Icons.keyboard_arrow_right_rounded)
                : Icons.keyboard_arrow_left_rounded,
          ),
        ),
        if (!collapsed || !_controller.isDismissed)
          Flexible(
            child: SizeTransition(
              axis: Axis.horizontal,
              axisAlignment: -1.0,
              sizeFactor: _animation,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                primary: false,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...widget.children,
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
