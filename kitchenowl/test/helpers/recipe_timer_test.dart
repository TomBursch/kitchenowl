import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/helpers/recipe_timer_markdown_extension.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/widgets/recipe_timer_chip.dart';
import 'package:markdown/markdown.dart' as md;

void main() {
  group('parseTimerDuration', () {
    final cases = <String, Duration?>{
      '20': const Duration(minutes: 20),
      '20 min': const Duration(minutes: 20),
      '20min': const Duration(minutes: 20),
      '20 Minuten': const Duration(minutes: 20),
      '20 мин.': const Duration(minutes: 20),
      '1 h 30 min': const Duration(hours: 1, minutes: 30),
      '1h30': const Duration(hours: 1, minutes: 30),
      '1,5 h': const Duration(minutes: 90),
      '2 Std': const Duration(hours: 2),
      '2 часа': const Duration(hours: 2),
      '90 s': const Duration(seconds: 90),
      '45 сек': const Duration(seconds: 45),
      '1:30': const Duration(minutes: 1, seconds: 30),
      '1:30:00': const Duration(hours: 1, minutes: 30),
      '': null,
      '0': null,
      'soon': null,
      '20 potatoes': null,
      'about 20 min': null,
      '200 h': null,
    };
    cases.forEach((input, expected) {
      test('"$input"', () => expect(parseTimerDuration(input), expected));
    });
  });

  group('RecipeTimerMarkdownSyntax', () {
    final recipe = Recipe(id: 7, name: 'Pasta');

    List<md.Node> parse(String text) => md.Document(
          extensionSet: md.ExtensionSet(
            md.ExtensionSet.gitHubWeb.blockSyntaxes,
            [
              RecipeTimerMarkdownSyntax(recipe),
              ...md.ExtensionSet.gitHubWeb.inlineSyntaxes,
            ],
          ),
          encodeHtml: false,
        ).parseInline(text);

    List<md.Element> timers(List<md.Node> nodes) => nodes
        .whereType<md.Element>()
        .where((e) => e.tag == 'recipeTimer')
        .toList();

    test('timer', () {
      final nodes = parse('Boil for ~{8 min} and drain');
      final timer = timers(nodes).single;
      expect(timer.textContent, '8 min');
      expect(timer.attributes['seconds'], '480');
      expect(timer.attributes['label'], isNull);
      expect(nodes.first.textContent, 'Boil for ');
      expect(nodes.last.textContent, ' and drain');
    });

    test('timer with label', () {
      final timer = timers(parse('~soft_eggs{6:30}')).single;
      expect(timer.attributes['seconds'], '390');
      expect(timer.attributes['label'], 'soft eggs');
    });

    test('several timers have distinct keys', () {
      final found = timers(parse('~{5 min} then ~{5 min}'));
      expect(found.length, 2);
      expect(found[0].attributes['key'], isNot(found[1].attributes['key']));
    });

    test('identical timers in different steps have distinct keys', () {
      final syntax = RecipeTimerMarkdownSyntax(recipe);
      List<String> keys() {
        final keys = <String>[];
        void walk(md.Node node) {
          if (node is! md.Element) return;
          if (node.tag == 'recipeTimer') keys.add(node.attributes['key']!);
          node.children?.forEach(walk);
        }

        md.Document(
          extensionSet: md.ExtensionSet(
            md.ExtensionSet.gitHubWeb.blockSyntaxes,
            [syntax, ...md.ExtensionSet.gitHubWeb.inlineSyntaxes],
          ),
          encodeHtml: false,
        ).parse('1. ~{5 min} boil\n2. ~{5 min} rest\n').forEach(walk);

        return keys;
      }

      final first = keys();
      expect(first.length, 2);
      expect(first[0], isNot(first[1]));
      // A rebuild parses again and has to find the same timers
      expect(keys(), first);
    });

    test('invalid duration stays text', () {
      final nodes = parse('wait ~{a while}');
      expect(timers(nodes), isEmpty);
      expect(nodes.map((e) => e.textContent).join(), 'wait ~{a while}');
    });

    test('strikethrough still works', () {
      final nodes = parse('~~old~~ and ~{1 h}');
      expect(nodes.whereType<md.Element>().first.tag, 'del');
      expect(timers(nodes).length, 1);
    });
  });

  test('formatTimerDuration', () {
    expect(formatTimerDuration(const Duration(seconds: 5)), '00:05');
    expect(formatTimerDuration(const Duration(milliseconds: 4100)), '00:05');
    expect(formatTimerDuration(const Duration(minutes: 20)), '20:00');
    expect(
      formatTimerDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });
}
