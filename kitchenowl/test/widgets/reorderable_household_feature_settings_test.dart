import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('reorderable feature list has Material localizations',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        supportedLocales: const [Locale('de')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: ReorderableListView.builder(
            primary: false,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            buildDefaultDragHandles: false,
            onReorder: (oldIndex, newIndex) {},
            itemCount: 2,
            itemBuilder: (context, index) =>
                ReorderableDelayedDragStartListener(
              key: ValueKey(index),
              index: index,
              child: ListTile(title: Text('Feature $index')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('reorderable category sliver has Material localizations',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        supportedLocales: const [Locale('de')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverReorderableList(
                onReorderItem: (oldIndex, newIndex) {},
                itemCount: 2,
                itemBuilder: (context, index) =>
                    ReorderableDelayedDragStartListener(
                  key: ValueKey(index),
                  index: index,
                  child: ListTile(title: Text('Category $index')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
