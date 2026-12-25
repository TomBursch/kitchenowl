import 'package:kitchenowl/models/model.dart';
import 'package:kitchenowl/models/recipe.dart';

class RecipePlan extends Model {
  final Recipe recipe;
  final DateTime? cookingDate;
  final int? yields;

  RecipePlan({
    required this.recipe,
    this.cookingDate,
    this.yields,
  });

  factory RecipePlan.fromJson(Map<String, dynamic> map) {
    DateTime? cookingDate;
    if (map["cooking_date"] != null) {
      final date =
          DateTime.fromMillisecondsSinceEpoch(map["cooking_date"], isUtc: true);
      cookingDate = DateTime.utc(date.year, date.month, date.day);
    }
    return RecipePlan(
      recipe: Recipe.fromJson(map['recipe']),
      cookingDate: cookingDate,
      yields: map['yields'],
    );
  }

  Recipe get recipeWithYields {
    if (yields == null || yields! <= 0) return recipe;
    return recipe.withYields(yields!);
  }

  @override
  List<Object?> get props => [recipe, cookingDate, yields];

  @override
  Map<String, dynamic> toJson() => {
        "recipe_id": recipe.id,
        if (cookingDate != null)
          "cooking_date": cookingDate?.millisecondsSinceEpoch,
        if (yields != null) "yields": yields,
      };

  @override
  Map<String, dynamic> toJsonWithId() => toJson()
    ..addAll({
      "recipe": recipe.toJsonWithId(),
    });

  bool get isWithoutPlannedDay =>
      cookingDate == null ||
      (cookingDate != null && cookingDate!.millisecondsSinceEpoch < 0);
}
