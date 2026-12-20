import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/widgets/sliver_expansion_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('restores persisted expansion state', (tester) async {
    SharedPreferences.setMockInitialValues({});

    Widget buildTile() => MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverExpansionTile(
                  expansionPreferenceKey: 'category-expanded',
                  title: const Text('Produce'),
                  sliver: const SliverToBoxAdapter(
                    child: Text('Apples'),
                  ),
                ),
              ],
            ),
          ),
        );

    await tester.pumpWidget(buildTile());
    await tester.pumpAndSettle();
    expect(find.text('Apples'), findsOneWidget);

    await tester.tap(find.text('Produce'));
    await tester.pumpAndSettle();
    expect(find.text('Apples'), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getBool('category-expanded'),
      isFalse,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(buildTile());
    await tester.pumpAndSettle();
    expect(find.text('Apples'), findsNothing);
  });
}
