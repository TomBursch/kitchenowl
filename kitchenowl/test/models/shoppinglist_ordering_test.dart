import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/shoppinglist.dart';

void main() {
  test("ShoppingList reads the ordering", () {
    final list = ShoppingList.fromJson({"id": 1, "name": "A", "ordering": 3});

    expect(list.ordering, 3);
  });

  test("ShoppingList ordering is 0 if the server does not send it", () {
    final list = ShoppingList.fromJson({"id": 1, "name": "A"});

    expect(list.ordering, 0);
  });

  test("ShoppingList keeps the ordering when de-/serialized", () {
    const list = ShoppingList(id: 1, name: "A", ordering: 3);

    final actual = ShoppingList.fromJson(list.toJsonWithId());

    expect(actual.ordering, 3);
    expect(actual, equals(list));
  });
}
