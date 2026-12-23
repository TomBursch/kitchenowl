import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/shoppinglist.dart';

void main() {
  test("The flagged list is the default, regardless of its position", () {
    const first = ShoppingList(id: 1, name: "A");
    const flagged = ShoppingList(id: 3, name: "B", isDefault: true);
    const last = ShoppingList(id: 2, name: "C");

    expect(ShoppingList.defaultOf([first, flagged, last]), flagged);
    expect(ShoppingList.defaultOf([flagged, first, last]), flagged);
    expect(ShoppingList.defaultOf([first, last, flagged]), flagged);
  });

  test("Without a flagged list the lowest id is the default", () {
    const a = ShoppingList(id: 5, name: "A");
    const b = ShoppingList(id: 2, name: "B");
    const c = ShoppingList(id: 9, name: "C");

    expect(ShoppingList.defaultOf([a, b, c]), b);
  });

  test("There is no default without lists", () {
    expect(ShoppingList.defaultOf(const []), isNull);
  });

  test("ShoppingList is not the default if the server does not say so", () {
    final list = ShoppingList.fromJson({"id": 1, "name": "A"});

    expect(list.isDefault, isFalse);
  });
}
