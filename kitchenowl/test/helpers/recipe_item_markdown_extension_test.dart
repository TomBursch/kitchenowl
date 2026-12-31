import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/helpers/recipe_item_markdown_extension.dart';
import 'package:kitchenowl/models/item.dart';

void main() {
  test("An exact name wins over one that only matches without punctuation", () {
    const items = [
      RecipeItem(id: 1, name: "Beans (canned)"),
      RecipeItem(id: 2, name: "Beans canned"),
    ];

    expect(findReferencedItem(items, "beans canned"), items[1]);
    expect(findReferencedItem([items[0]], "beans canned"), items[0]);
    expect(findReferencedItem(items, "beans"), isNull);
  });
}
