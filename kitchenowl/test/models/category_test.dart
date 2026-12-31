// ignore_for_file: prefer_const_constructors
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/category.dart';

void main() {
  test("Category should be equal", () {
    // Given
    final c1 = Category(id: 1, name: "Name", ordering: 1);
    final c2 = Category(id: 1, name: "Name", ordering: 1);
    // Then
    expect(c1 == c2, equals(true));
  });
  test("Category should not be equal", () {
    // Given
    final c1 = Category(id: 1, name: "Name", ordering: 1);
    final c2 = Category(id: 1, name: "Name", ordering: 3);
    // Then
    expect(c1 == c2, equals(false));
  });
  test("Category should de-/serialize", () {
    // Given
    final c = Category(id: 1, name: "Name", ordering: 1);
    // When
    final actual = Category.fromJson(c.toJsonWithId());
    // Then
    expect(actual, equals(c));
  });
  test("Subcategory should de-/serialize", () {
    // Given
    final c = Category(
      id: 2,
      name: "Drinks > Tea",
      shortName: "Tea",
      ordering: 1,
      parentId: 1,
    );
    // When
    final actual = Category.fromJson(c.toJsonWithId());
    // Then
    expect(actual, equals(c));
  });
  test("Category without short name should use name", () {
    // What servers without subcategories send
    final actual = Category.fromJson({"id": 1, "name": "Tea", "ordering": 0});
    // Then
    expect(actual.shortName, equals("Tea"));
    expect(actual.parentId, equals(null));
  });
  test("Categories should be ordered as tree", () {
    // Given
    final drinks = Category(id: 1, name: "Drinks");
    final food = Category(id: 2, name: "Food");
    final tea = Category(id: 3, name: "Drinks > Tea", parentId: 1);
    final orphan = Category(id: 4, name: "Orphan", parentId: 9);
    final categories = [tea, food, orphan, drinks];
    // Then
    expect(categories.topLevel, equals([food, orphan, drinks]));
    expect(categories.subcategoriesOf(drinks), equals([tea]));
    expect(categories.asTree, equals([food, orphan, drinks, tea]));
    expect(tea.isSubcategoryOf(drinks), equals(true));
    expect(tea.isSubcategoryOf(food), equals(false));
    expect(food.isSubcategoryOf(null), equals(false));
  });
}
