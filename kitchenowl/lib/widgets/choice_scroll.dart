import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Width of the faded area at an edge with more content beyond it
const double _fadeWidth = 48;

/// Width of the tappable '<' / '>' marker inside the faded area
const double _markerWidth = 32;

class ChoiceScroll extends StatefulWidget {
  final List<Widget> children;
  final bool collapsable;
  final IconData? icon;
  final void Function()? onCollapse;
  final List<Widget>? actions;

  /// Index of the selected entry of [children]. The row scrolls to keep it in
  /// view when the selection, its position or the width of the row changes.
  final int? selectedIndex;

  const ChoiceScroll({
    super.key,
    required this.children,
    this.collapsable = false,
    this.icon,
    this.onCollapse,
    this.actions,
    this.selectedIndex,
  });

  @override
  State<ChoiceScroll> createState() => _ChoiceScrollState();
}

class _ChoiceScrollState extends State<ChoiceScroll>
    with SingleTickerProviderStateMixin {
  late bool collapsed;
  late final AnimationController _controller;
  late final CurvedAnimation _animation;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _rowKey = GlobalKey();
  // Whether content is hidden before the start or after the end of the row
  bool _hiddenBefore = false;
  bool _hiddenAfter = false;
  // Index, offset, width and viewport of the selected child last revealed
  (int, double, double, double)? _revealed;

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
    _scrollController.addListener(_updateEdges);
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
    _scrollController.dispose();
    super.dispose();
  }

  /// Needs a finished layout: called after a frame or on new scroll metrics
  void _onLayout() {
    if (!mounted || !_scrollController.hasClients) return;
    _revealSelected();
    _updateEdges();
  }

  void _updateEdges() {
    final position = _scrollController.position;
    if (!position.hasContentDimensions) return;
    final before = position.pixels > position.minScrollExtent + 0.5;
    final after = position.pixels < position.maxScrollExtent - 0.5;
    if (before == _hiddenBefore && after == _hiddenAfter) return;
    setState(() {
      _hiddenBefore = before;
      _hiddenAfter = after;
    });
  }

  /// Scrolls only this row (not the page around it) to the selected child,
  /// keeping it clear of the faded edges. Does nothing as long as the selection
  /// stays in place, so the user can scroll away from it.
  void _revealSelected() {
    final index = widget.selectedIndex;
    final row = _rowKey.currentContext?.findRenderObject();
    final position = _scrollController.position;
    if (index == null || row is! RenderFlex || !position.hasContentDimensions) {
      return;
    }

    // The row starts with the spacing (not if collapsable) and the actions
    var skip = index +
        (widget.collapsable ? 0 : 1 + (widget.actions?.length ?? 0));
    var child = row.firstChild;
    while (child != null && skip > 0) {
      child = row.childAfter(child);
      skip--;
    }
    if (child == null) return;

    final current = (
      index,
      (child.parentData! as BoxParentData).offset.dx,
      child.size.width,
      position.viewportDimension,
    );
    if (current == _revealed) return;
    final first = _revealed == null;
    _revealed = current;

    final viewport = RenderAbstractViewport.of(child);
    final highest =
        viewport.getOffsetToReveal(child, 0).offset - _fadeWidth;
    final lowest = viewport.getOffsetToReveal(child, 1).offset + _fadeWidth;
    var target = position.pixels;
    if (target < lowest) target = lowest;
    // Applied last: the start of a very wide child wins over its end
    if (target > highest) target = highest;
    target = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 0.5) return;

    if (first) {
      position.jumpTo(target);
    } else {
      _scrollTo(target);
    }
  }

  void _scrollTo(double offset) {
    _scrollController.animateTo(
      offset,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  /// Scrolls most of a page towards the start (-1) or the end (1)
  void _scrollPage(int direction) {
    final position = _scrollController.position;
    _scrollTo(
      (position.pixels + direction * position.viewportDimension * 0.75).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  /// Horizontal scroll view fading out the edges with more content
  Widget _buildScrollView(BuildContext context, Widget row) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLayout());

    final rtl = Directionality.of(context) == TextDirection.rtl;
    final fadeLeft = rtl ? _hiddenAfter : _hiddenBefore;
    final fadeRight = rtl ? _hiddenBefore : _hiddenAfter;

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _onLayout();
        return false;
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final fade = bounds.width > 2 * _fadeWidth
                  ? _fadeWidth / bounds.width
                  : 0.5;
              return LinearGradient(
                colors: [
                  fadeLeft ? Colors.transparent : Colors.black,
                  Colors.black,
                  Colors.black,
                  fadeRight ? Colors.transparent : Colors.black,
                ],
                stops: [0, fade, 1 - fade, 1],
              ).createShader(bounds);
            },
            child: ScrollConfiguration(
              // also allow dragging the row with a mouse
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: PointerDeviceKind.values.toSet(),
              ),
              child: SingleChildScrollView(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                primary: false,
                child: row,
              ),
            ),
          ),
          if (fadeLeft)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: _ScrollMarker(
                icon: Icons.chevron_left_rounded,
                onTap: () => _scrollPage(rtl ? 1 : -1),
              ),
            ),
          if (fadeRight)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: _ScrollMarker(
                icon: Icons.chevron_right_rounded,
                onTap: () => _scrollPage(rtl ? -1 : 1),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.collapsable) {
      return _buildScrollView(
        context,
        Row(
          key: _rowKey,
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
              child: _buildScrollView(
                context,
                Row(
                  key: _rowKey,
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

class _ScrollMarker extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ScrollMarker({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(width: _markerWidth, child: Icon(icon)),
      ),
    );
  }
}
