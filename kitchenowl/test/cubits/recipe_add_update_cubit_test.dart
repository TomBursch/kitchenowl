import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/recipe_add_update_cubit.dart';
import 'package:kitchenowl/models/item.dart';

String detect(String description, List<String> items) => AddUpdateRecipeState(
  description: description,
  items: items.map((name) => RecipeItem(name: name)).toList(),
).descriptionWithIngredients();

void main() {
  group("Ingredients in the description", () {
    test("are marked", () {
      expect(
        detect("Mix the Flour and salt.", ["Flour", "Salt"]),
        "Mix the @flour and @salt.",
      );
    });

    test("can have more than one word", () {
      expect(
        detect("Add olive oil and oil", ["Oil", "Olive oil"]),
        "Add @olive_oil and @oil",
      );
    });

    test("can start and end with any letter", () {
      expect(
        detect("Öl erhitzen, Rosé dazu. 塩。", ["Öl", "Rosé", "塩"]),
        "@öl erhitzen, @rosé dazu. @塩。",
      );
      expect(detect("Rührei mit Öko-Ei", ["Ei"]), "Rührei mit Öko-@ei");
    });

    test("can contain special characters", () {
      expect(
        detect("Add half-and-half", ["Half-and-half"]),
        "Add @half-and-half",
      );
      expect(
        detect("Use M&M's (or 7.up)", ["M&M's", "7.up"]),
        "Use @m&m's (or @7up)",
      );
    });

    test("are not marked twice, in headings or as part of a word", () {
      const description = "# Flour\n@flour, flourless, @flour{2 cups}";
      expect(detect(description, ["Flour"]), description);
    });
  });

  test("canMatchIngredients", () {
    AddUpdateRecipeState state(List<RecipeItem> items) =>
        AddUpdateRecipeState(description: "Heat the Öl", items: items);

    expect(state(const []).canMatchIngredients(), isFalse);
    expect(
      state(const [RecipeItem(name: "Salt")]).canMatchIngredients(),
      isFalse,
    );
    expect(state(const [RecipeItem(name: "öl")]).canMatchIngredients(), isTrue);
  });
}
