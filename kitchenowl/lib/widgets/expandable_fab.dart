import 'package:kitchenowl/widgets/kitchenowl_fab.dart';
import 'package:kitchenowl/widgets/adaptive_surface.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:math' as math;

@immutable
class ExpandableFab extends StatefulWidget {
  const ExpandableFab({
    super.key,
    this.initialOpen,
    required this.distance,
    required this.children,
    required this.openIcon,
    this.tooltip,
  });

  final bool? initialOpen;
  final double distance;
  final List<Widget> children;
  final Widget openIcon;
  final String? tooltip;

  @override
  ExpandableFabState createState() => ExpandableFabState();
}

class ExpandableFabState extends State<ExpandableFab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _expandAnimation;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _open = widget.initialOpen ?? false;
    _controller = AnimationController(
      value: _open ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      curve: Curves.fastOutSlowIn,
      reverseCurve: Curves.easeOutQuad,
      parent: _controller,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void reset() {
    setState(() {
      _open = false;
    });
    _controller.reset();
  }

  void _toggle() {
    setState(() {
      _open = !_open;
    });
    if (_open) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _open ? 60 + widget.distance : 56,
      width: _open ? 60 + widget.distance : 56,
      child: Stack(
        alignment: Alignment.bottomRight,
        clipBehavior: Clip.none,
        children: [
          _buildTapToCloseFab(),
          ..._buildExpandingActionButtons(),
          _buildTapToOpenFab(),
        ],
      ),
    );
  }

  List<Widget> _buildExpandingActionButtons() {
    final children = <Widget>[];
    final count = widget.children.length;
    final step = 90.0 / (count - 1);
    for (var i = 0, angleInDegrees = 0.0;
        i < count;
        i++, angleInDegrees += step) {
      children.add(
        _ExpandingActionButton(
          directionInDegrees: angleInDegrees,
          maxDistance: widget.distance,
          progress: _expandAnimation,
          child: widget.children[i],
        ),
      );
    }

    return children;
  }

  Widget _buildTapToCloseFab() {
    final closeIcon = Icon(
      Icons.close,
      color: Theme.of(context).hintColor.withAlpha(80),
    );
    return AnimatedBuilder(
      animation: _expandAnimation,
      builder: (context, child) {
        if (_expandAnimation.value == 0) return const SizedBox.shrink();
        return Transform.scale(
          scale: _expandAnimation.value,
          child: child,
        );
      },
      child: SizedBox(
        width: 56.0,
        height: 56.0,
        child: Center(
          child: AdaptiveSurface.circular(
            tinted: false,
            elevation: 4.0,
            child: IconButton(
              onPressed: _toggle,
              padding: EdgeInsets.zero,
              icon: closeIcon,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTapToOpenFab() {
    return IgnorePointer(
      ignoring: _open,
      child: AnimatedBuilder(
        animation: _expandAnimation,
        builder: (context, child) {
          final scale = 1.0 - _expandAnimation.value;
          if (scale == 0) return const SizedBox.shrink();
          return Transform.scale(
            scale: scale,
            child: child,
          );
        },
        child: KitchenOwlFab.action(
          heroTag: null,
          tooltip: widget.tooltip ?? "",
          onPressed: _toggle,
          child: widget.openIcon,
        ),
      ),
    );
  }
}

@immutable
class _ExpandingActionButton extends StatelessWidget {
  const _ExpandingActionButton({
    required this.directionInDegrees,
    required this.maxDistance,
    required this.progress,
    required this.child,
  });

  final double directionInDegrees;
  final double maxDistance;
  final Animation<double> progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      builder: (BuildContext context, Widget? child) {
        if (progress.value == 0) return const SizedBox.shrink();

        final offset = Offset.fromDirection(
          directionInDegrees * (math.pi / 180.0),
          progress.value * maxDistance,
        );

        return Positioned(
          right: 4.0 + offset.dx,
          bottom: 4.0 + offset.dy,
          child: Transform.scale(
            scale: progress.value,
            child: Transform.rotate(
              angle: (1.0 - progress.value) * math.pi / 2,
              child: child!,
            ),
          ),
        );
      },
      child: child,
    );
  }
}
