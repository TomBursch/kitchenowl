import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/widgets/choice_scroll.dart';
import 'package:material_ui/material_ui.dart';

/// A row of [count] entries of 100 px in a 300 px wide space
Widget _app({int? selected, int count = 10, bool wrapped = false}) {
  Widget row = ChoiceScroll(
    key: const PageStorageKey('row'),
    selectedIndex: selected,
    children: [
      for (int i = 0; i < count; i++)
        SizedBox(key: ValueKey(i), width: 100, height: 40),
    ],
  );
  // Moves the row to another place of the tree, which recreates its state
  if (wrapped) row = Column(children: [row]);

  return MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 300, child: row)),
    ),
  );
}

double _offset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

void _expectInView(WidgetTester tester, int index) {
  final row = tester.getRect(find.byType(ChoiceScroll));
  final entry = tester.getRect(find.byKey(ValueKey(index)));
  expect(entry.left, greaterThanOrEqualTo(row.left));
  expect(entry.right, lessThanOrEqualTo(row.right));
}

final _left = find.byIcon(Icons.chevron_left_rounded);
final _right = find.byIcon(Icons.chevron_right_rounded);

void main() {
  testWidgets('no markers if everything fits', (tester) async {
    await tester.pumpWidget(_app(selected: 1, count: 2));
    await tester.pumpAndSettle();

    expect(_left, findsNothing);
    expect(_right, findsNothing);
  });

  testWidgets('markers show the sides with more content', (tester) async {
    await tester.pumpWidget(_app(selected: 0));
    await tester.pumpAndSettle();

    expect(_left, findsNothing);
    expect(_right, findsOneWidget);

    await tester.tap(_right);
    await tester.pumpAndSettle();

    expect(_offset(tester), greaterThan(0));
    expect(_left, findsOneWidget);
  });

  testWidgets('the selected entry is in view on first build', (tester) async {
    await tester.pumpWidget(_app(selected: 7));
    await tester.pumpAndSettle();

    _expectInView(tester, 7);
    expect(_left, findsOneWidget);
    expect(_right, findsOneWidget);
  });

  testWidgets('a new selection is scrolled into view', (tester) async {
    await tester.pumpWidget(_app(selected: 0));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_app(selected: 9));
    await tester.pumpAndSettle();
    _expectInView(tester, 9);

    await tester.pumpWidget(_app(selected: 1));
    await tester.pumpAndSettle();
    _expectInView(tester, 1);
  });

  testWidgets('a rebuild does not undo scrolling away', (tester) async {
    await tester.pumpWidget(_app(selected: 7));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ChoiceScroll), const Offset(2000, 0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(selected: 7));
    await tester.pumpAndSettle();

    expect(_offset(tester), 0);
  });

  testWidgets('a recreated row keeps its offset', (tester) async {
    await tester.pumpWidget(_app(selected: 0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(selected: 7));
    await tester.pumpAndSettle();
    final offset = _offset(tester);

    await tester.pumpWidget(_app(selected: 7, wrapped: true));
    await tester.pumpAndSettle();

    expect(_offset(tester), offset);
    _expectInView(tester, 7);
  });
}
