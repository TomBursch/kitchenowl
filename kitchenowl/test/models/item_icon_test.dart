import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/nullable.dart';
import 'package:kitchenowl/models/shoppinglist.dart';

void main() {
  const householdIcon =
      HouseholdItemIcon(id: 21, name: 'Fruit', filename: 'fruit.png');
  const item =
      Item(id: 7, name: 'Apple', icon: 'apple', customIcon: householdIcon);

  test(
      'household icon and bundled fallback survive offline shopping-list storage',
      () {
    final list = ShoppingList(
      name: 'Home',
      items: [ShoppinglistItem.fromItem(item: item, description: '3 kg')],
      recentItems: [ItemWithDescription.fromItem(item: item)],
    );
    final restored = ShoppingList.fromJson(list.toJsonWithId());
    expect(restored.items.single.customIcon, householdIcon);
    expect(restored.items.single.icon, 'apple');
    expect(restored.items.single.description, '3 kg');
    expect(restored.recentItems.single.customIcon, householdIcon);
    final recipeItem = RecipeItem.fromItem(item: item);
    expect(RecipeItem.fromJson(recipeItem.toJsonWithId()).toItem(), item);
    final legacy = item.toJsonWithId()..remove('custom_icon');
    expect(Item.fromJson(legacy).customIcon, isNull);
  });

  test('updates distinguish leaving the household icon alone from clearing it',
      () {
    final rename = item.copyWith(name: 'Red apple');
    expect(rename.customIcon, householdIcon);
    expect(rename.toUpdateJson(updateCustomIcon: false),
        isNot(contains('custom_icon_id')));
    expect(item.toUpdateJson(updateCustomIcon: true)['custom_icon_id'],
        householdIcon.id);
    final cleared = item.copyWith(customIcon: const Nullable.empty());
    expect(cleared.toUpdateJson(updateCustomIcon: true),
        containsPair('custom_icon_id', null));
    expect(cleared.icon, item.icon);
  });
}
