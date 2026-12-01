import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/widgets/recipe_timer_chip.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

/// Parses the duration of a recipe timer, e.g. `20`, `20 min`, `1 h 30 min`,
/// `90 s`, `1:30` (m:ss) or `1:30:00` (h:mm:ss).
///
/// A number without a unit counts as minutes. Units are recognized by their
/// first letters so that common abbreviations work in most languages
/// (`h`/`hours`/`Std`/`ч`, `m`/`min`/`мин`, `s`/`sec`/`сек`).
/// Returns `null` if [input] is not a duration.
Duration? parseTimerDuration(String input) {
  final text = input.trim().toLowerCase();
  if (text.isEmpty) return null;

  final clock = RegExp(r'^(\d{1,3}):(\d{2})(?::(\d{2}))?$').firstMatch(text);
  if (clock != null) {
    final parts = [clock[1]!, clock[2]!, if (clock[3] != null) clock[3]!]
        .map(int.parse)
        .toList();
    final duration = parts.length == 3
        ? Duration(hours: parts[0], minutes: parts[1], seconds: parts[2])
        : Duration(minutes: parts[0], seconds: parts[1]);

    return _validTimerDuration(duration);
  }

  final token = RegExp(r'\s*(\d+(?:[.,]\d+)?)\s*([^\d\s.,]*)\.?\s*');
  double seconds = 0;
  int pos = 0;
  while (pos < text.length) {
    final match = token.matchAsPrefix(text, pos);
    if (match == null || match.end == pos) return null;
    final secondsPerUnit = _secondsPerUnit(match[2]!);
    if (secondsPerUnit == null) return null;
    seconds += double.parse(match[1]!.replaceAll(',', '.')) * secondsPerUnit;
    pos = match.end;
  }

  return _validTimerDuration(Duration(seconds: seconds.round()));
}

int? _secondsPerUnit(String unit) {
  if (unit.isEmpty) return 60;
  // Hours first: the German abbreviation "Std" starts like seconds
  if (['h', 'ч', 'std', 'stund', 'uur', 'godz', 'ore', 'ora']
      .any(unit.startsWith)) return 3600;
  if (unit.startsWith('m') || unit.startsWith('м')) return 60;
  if (unit.startsWith('s') || unit.startsWith('с')) return 1;

  return null;
}

Duration? _validTimerDuration(Duration duration) =>
    duration > Duration.zero && duration <= const Duration(hours: 99)
        ? duration
        : null;

/// Inline syntax for timers: `~{20 min}` or, with a label, `~pasta{8 min}`.
///
/// It has to be placed before the GitHub inline syntaxes, otherwise the tilde
/// is consumed by the strikethrough syntax.
class RecipeTimerMarkdownSyntax extends md.InlineSyntax {
  final Recipe recipe;

  // How often each timer occurred so far in the document being parsed
  final Map<String, int> _occurrences = {};
  md.Document? _document;

  RecipeTimerMarkdownSyntax(this.recipe) : super(_pattern);

  static const String _pattern = r'~([^\s~{}]*){([^}\n]+)}';

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final duration = parseTimerDuration(match[2]!);
    if (duration == null) {
      parser.advanceBy(1);

      return false;
    }

    final node = md.Element.text('recipeTimer', match[2]!.trim());
    node.attributes['seconds'] = duration.inSeconds.toString();
    // Identifies the timer so a running one is found again after a rebuild.
    // match.start is relative to the current paragraph, so identical timers
    // in different steps are told apart by counting them in the document.
    if (!identical(parser.document, _document)) {
      _document = parser.document;
      _occurrences.clear();
    }
    final occurrence = _occurrences.update(
      match[0]!,
      (count) => count + 1,
      ifAbsent: () => 0,
    );
    node.attributes['key'] = '${recipe.id}/${match[0]}/$occurrence';
    final label = match[1]!.replaceAll('_', ' ').trim();
    if (label.isNotEmpty) node.attributes['label'] = label;
    parser.addNode(node);

    return true;
  }
}

class RecipeTimerMarkdownBuilder extends MarkdownElementBuilder {
  final Recipe recipe;

  RecipeTimerMarkdownBuilder({required this.recipe});

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final seconds = int.tryParse(element.attributes['seconds'] ?? '');
    if (seconds == null) return null;

    return RichText(
      text: TextSpan(children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: RecipeTimerChip(
            timerKey: element.attributes['key'] ?? element.textContent,
            duration: Duration(seconds: seconds),
            text: element.textContent,
            label: element.attributes['label'],
            recipeName: recipe.name,
          ),
        ),
      ]),
    );
  }
}
