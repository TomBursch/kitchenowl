import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/recipe_scraper_cubit.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';

RecipeScraperLoadedState createState(Map<String, RecipeItem?> items) =>
    RecipeScraperLoadedState(recipe: const Recipe(name: "Cake"), items: items);

void main() {
  test("Amounts of an ingredient that is listed more than once are kept", () {
    final recipe = createState({
      "200 g butter": const RecipeItem(name: "Butter", description: "200 g"),
      "2 eggs": const RecipeItem(name: "Eggs", description: "2"),
      "Butter for the tin": const RecipeItem(name: "Butter"),
      "50 g butter": const RecipeItem(name: "butter", description: "50 g"),
    }).getRecipe();

    expect(recipe.items, const [
      RecipeItem(name: "Butter", description: "200 g, 50 g"),
      RecipeItem(name: "Eggs", description: "2"),
    ]);
  });

  test("An ingredient is only optional if it is optional everywhere", () {
    const nuts = RecipeItem(name: "Nuts", optional: true);
    const salt = RecipeItem(name: "Salt");

    final recipe = createState({
      "nuts": nuts,
      "nuts to serve": nuts,
      "salt": salt,
      "salt to serve": salt.copyWith(optional: true),
    }).getRecipe();

    expect(recipe.items, const [nuts, salt]);
  });

  test("Ingredients without an item are skipped", () {
    expect(createState({"For the dough:": null}).getRecipe().items, isEmpty);
  });
}
