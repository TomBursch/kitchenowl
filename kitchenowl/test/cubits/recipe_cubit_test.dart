import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/recipe_cubit.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/models/shoppinglist.dart';

import 'local_only_transaction_handler.dart';

const flour = RecipeItem(name: "Flour");
const salt = RecipeItem(name: "Salt");
const recipe = Recipe(
    id: 100,
    name: "foo",
    description: "The desc",
    items: [flour, salt],
    yields: 1);

RecipeCubit createSampleCubit() =>
    RecipeCubit.forTesting(LocalOnlyTransactionHandler(), null, recipe, 1);

void main() {
  test("Item selection works", () {
    final cubit = createSampleCubit();
    final allItems = recipe.mandatoryItems.map((e) => e.name).toSet();

    expect(cubit.state.selectedItems, allItems);

    cubit.itemSelected(flour);
    expect(cubit.state.selectedItems, {salt.name});

    cubit.itemSelected(flour);
    expect(cubit.state.selectedItems, allItems);

    cubit.itemSelected(flour);
    cubit.itemSelected(salt);
    expect(cubit.state.selectedItems, isEmpty);
  });

  test("Changing the yield works", () {
    final cubit = createSampleCubit();
    expect(cubit.state.selectedYields, 1);

    cubit.setSelectedYields(4);
    expect(cubit.state.selectedYields, 4);
  });

  test("Changing the target list keeps the selection", () {
    final cubit = createSampleCubit();
    cubit.itemSelected(salt);

    cubit.setTargetShoppingList(const ShoppingList(id: 2, name: "Other"));
    expect(cubit.state.targetShoppingListId, 2);
    expect(cubit.state.selectedItems, {flour.name});
  });

  test("Select all toggles between all and none", () {
    final cubit = createSampleCubit();
    final allItems = {flour.name, salt.name};
    expect(cubit.state.allSelected, isTrue);

    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, isEmpty);
    expect(cubit.state.allSelected, isFalse);

    cubit.itemSelected(salt);
    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, allItems);
  });

  test("Select all leaves optional ingredients to the user", () {
    const parsley = RecipeItem(name: "Parsley", optional: true);
    final cubit = RecipeCubit.forTesting(
        LocalOnlyTransactionHandler(),
        null,
        const Recipe(id: 102, name: "baz", items: [flour, parsley], yields: 1),
        1);
    expect(cubit.state.allSelected, isTrue);

    cubit.itemSelected(flour);
    cubit.itemSelected(parsley);
    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, {flour.name, parsley.name});

    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, isEmpty);

    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, {flour.name});
  });

  test("Select all takes the optional ingredients if there are no others", () {
    const parsley = RecipeItem(name: "Parsley", optional: true);
    final cubit = RecipeCubit.forTesting(LocalOnlyTransactionHandler(), null,
        const Recipe(id: 103, name: "qux", items: [parsley], yields: 1), 1);
    expect(cubit.state.allSelected, isFalse);

    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, {parsley.name});

    cubit.toggleSelectAll();
    expect(cubit.state.selectedItems, isEmpty);
  });
}
