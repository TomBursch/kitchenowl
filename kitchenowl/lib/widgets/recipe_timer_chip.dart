import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/services/cooking_timer_service.dart';
import 'package:material_ui/material_ui.dart';

String formatTimerDuration(Duration duration) {
  final seconds = (duration.inMilliseconds / 1000).ceil();
  String two(int n) => n.toString().padLeft(2, '0');
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;

  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// A timer inside a recipe description. Tap to start it, tap again to cancel.
class RecipeTimerChip extends StatelessWidget {
  final String timerKey;
  final Duration duration;

  /// The duration as written in the recipe
  final String text;
  final String? label;
  final String recipeName;

  const RecipeTimerChip({
    super.key,
    required this.timerKey,
    required this.duration,
    required this.text,
    required this.recipeName,
    this.label,
  });

  String get _name => label != null ? '$recipeName: $label' : recipeName;

  @override
  Widget build(BuildContext context) {
    final service = CookingTimerService.getInstance();

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final timer = service[timerKey];
        final colors = Theme.of(context).colorScheme;
        final content = timer != null
            ? formatTimerDuration(timer.remaining(service.now))
            : text;

        return ActionChip(
          avatar: Icon(
            timer != null ? Icons.timer_rounded : Icons.timer_outlined,
            color: timer != null ? colors.onPrimaryContainer : null,
          ),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero,
          labelPadding: const EdgeInsets.only(left: 1, right: 4),
          backgroundColor: timer != null ? colors.primaryContainer : null,
          tooltip: timer != null
              ? AppLocalizations.of(context)!.timerCancel
              : AppLocalizations.of(context)!.timerStart,
          label: Text(
            label != null ? '$label ($content)' : content,
            style: timer != null
                ? TextStyle(
                    color: colors.onPrimaryContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )
                : null,
          ),
          onPressed: timer != null
              ? () => service.cancel(timerKey)
              : () => service.start(timerKey, _name, duration),
        );
      },
    );
  }
}
