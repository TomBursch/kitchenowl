import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/helpers/named_bytearray.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/pages/icon_selection_page.dart';
import 'package:transparent_image/transparent_image.dart';

void main() {
  const item = Item(name: 'Dark roast', icon: 'coffee');
  const householdIcon =
      HouseholdItemIcon(id: 7, name: 'Roaster stamp', filename: 'stamp.png');

  late Future<ItemIconChoice?> result;

  Future<void> openPicker(
    WidgetTester tester, {
    Item selected = item,
    List<HouseholdItemIcon>? icons = const [],
    Future<String?> Function(NamedByteArray)? uploadImage,
    Future<HouseholdItemIcon?> Function(String, String)? addIcon,
  }) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () {
            result = Navigator.of(context).push<ItemIconChoice>(
              MaterialPageRoute(
                builder: (_) => IconSelectionPage(
                  item: selected,
                  householdIcons: Future.value(icons),
                  uploadImage: uploadImage ?? (_) async => null,
                  addIcon: addIcon ?? (_, __) async => null,
                ),
              ),
            );
          },
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('search and reuse a household icon with its bundled fallback',
      (tester) async {
    await openPicker(tester, icons: [householdIcon]);
    await tester.enterText(find.byType(TextField), 'ROASTER');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('almond'), findsNothing);
    await tester.tap(find.text(householdIcon.name));
    await tester.pumpAndSettle();
    expect(await result, (icon: 'coffee', customIcon: householdIcon));
  });

  testWidgets('an unavailable catalog still allows switching to a bundled icon',
      (tester) async {
    await openPicker(
      tester,
      selected: const Item(name: 'Apple', customIcon: householdIcon),
      icons: null,
    );
    expect(find.text('Add household icon'), findsNothing);
    await tester.tap(find.text('almond'));
    await tester.pumpAndSettle();
    expect(await result, (icon: 'almond', customIcon: null));
  });

  testWidgets('cancel preserves the choice and remove explicitly clears it',
      (tester) async {
    await openPicker(tester);
    await tester.tap(find.text('Add household icon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text(item.name), findsOneWidget);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(await result, (icon: null, customIcon: null));
  });

  testWidgets('retry after a lost response registers the same upload twice',
      (tester) async {
    var attempts = 0;
    var uploads = 0;
    final image = NamedByteArray('stamp.png', kTransparentImage);
    await openPicker(tester, uploadImage: (file) async {
      expect(file, same(image));
      return 'upload-${++uploads}.png';
    }, addIcon: (name, filename) async {
      expect(name, householdIcon.name);
      expect(filename, 'upload-1.png');
      return ++attempts == 1 ? null : householdIcon;
    });
    await tester.tap(find.text('Add household icon'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    final selector = tester.widget<ImageSelector>(find.byType(ImageSelector));
    selector.setImage(image);
    await tester.enterText(find.byType(TextFormField), '  Roaster stamp  ');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Couldn’t add the icon'), findsOneWidget);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(uploads, 1);
    expect(await result, (icon: 'coffee', customIcon: householdIcon));
  });
  testWidgets(
      'replacing an image after a failed registration uploads the replacement',
      (tester) async {
    final uploadedFiles = <String>[];
    final registeredFiles = <String>[];
    await openPicker(tester, uploadImage: (file) async {
      uploadedFiles.add(file.filename);
      return 'upload-${uploadedFiles.length}.png';
    }, addIcon: (name, filename) async {
      registeredFiles.add(filename);
      return registeredFiles.length == 1 ? null : householdIcon;
    });
    await tester.tap(find.text('Add household icon'));
    await tester.pumpAndSettle();
    for (final filename in ['first.png', 'replacement.png']) {
      tester
          .widget<ImageSelector>(find.byType(ImageSelector))
          .setImage(NamedByteArray(filename, kTransparentImage));
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
    }
    expect(uploadedFiles, ['first.png', 'replacement.png']);
    expect(registeredFiles, ['upload-1.png', 'upload-2.png']);
    expect(await result, (icon: 'coffee', customIcon: householdIcon));
  });
}
