import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/planner.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/models/tag.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/transactions/planner.dart';

const household = Household(id: 1, name: "Home");

final recipe = Recipe(
  id: 9,
  name: "Soup",
  items: const [RecipeItem(id: 6, name: "Leek")],
  tags: {const Tag(id: 2, name: "Dinner")},
);

/// Writes a transaction and reads it back, as the offline queue does.
T requeue<T extends Transaction>(T t) =>
    Transaction.fromJson(jsonDecode(jsonEncode(t.toJson()))) as T;

void main() {
  test("A queued planner add keeps what is sent to the server", () {
    for (final plan in [
      RecipePlan(recipe: recipe),
      RecipePlan(
        recipe: recipe,
        cookingDate: DateTime.utc(2026, 1, 2),
        yields: 2,
      ),
    ]) {
      final restored = requeue(TransactionPlannerAddRecipe(
        household: household,
        recipePlan: plan,
      ));

      expect(restored.recipePlan.toJson(), plan.toJson());
    }
  });

  test("A planner add queued without a recipe id is discarded", () {
    for (final cookingDate in [null, DateTime.utc(2026, 1, 2)]) {
      final untagged = Recipe(id: 9, name: "Soup");
      final json = TransactionPlannerAddRecipe(
        household: household,
        recipePlan: RecipePlan(recipe: untagged, cookingDate: cookingDate),
      ).toJson();
      // as written by older versions
      json['recipePlan']['recipe'] = untagged.toJson();

      expect(
        Transaction.fromJson(jsonDecode(jsonEncode(json))),
        isA<ErrorTransaction>(),
      );
    }
  });

  test("A queued planner removal keeps the recipe and the day", () {
    for (final cookingDate in [null, DateTime.utc(2026, 1, 2)]) {
      final restored = requeue(TransactionPlannerRemoveRecipe(
        household: household,
        recipe: recipe,
        cookingDate: cookingDate,
      ));

      expect(restored.recipe.id, recipe.id);
      expect(restored.cookingDate, cookingDate);
    }
  });
}
