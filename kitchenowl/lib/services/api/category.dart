import 'dart:convert';

import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/services/api/api_service.dart';

extension CategoryApi on ApiService {
  static const baseRoute = '/category';

  Future<List<Category>?> getCategories(Household household) async {
    final res = await get(householdPath(household) + baseRoute);
    if (res.statusCode != 200) return null;

    return List<Category>.from(jsonDecode(res.body).map(
      (e) => Category.fromJson(e),
    ));
  }

  Future<bool> addCategory(Household household, Category category) async {
    final res = await post(
      householdPath(household) + baseRoute,
      jsonEncode({
        ...category.toJson(),
        if (category.parentId != null) "parent_id": category.parentId,
      }),
    );

    return res.statusCode == 200;
  }

  /// Makes this a subcategory of [parent] or moves it to the top level
  Future<bool> setCategoryParent(Category category, Category? parent) async {
    final res = await post(
      '$baseRoute/${category.id}',
      jsonEncode({"parent_id": parent?.id}),
    );

    return res.statusCode == 200;
  }

  Future<bool> updateCategory(Category category) async {
    final res = await post(
      '$baseRoute/${category.id}',
      jsonEncode(category.toJson()),
    );

    return res.statusCode == 200;
  }

  Future<bool> mergeCategories(Category category, Category other) async {
    final res = await post(
      '$baseRoute/${category.id}',
      jsonEncode({
        "merge_category_id": other.id,
      }),
    );

    return res.statusCode == 200;
  }

  Future<bool> deleteCategory(Category category) async {
    final res = await delete('$baseRoute/${category.id}');

    return res.statusCode == 200;
  }

  /// Returns the suggested category id by item id for items that should be moved
  Future<Map<int, int>?> suggestCategories(
    Household household,
    List<Item> items,
  ) async {
    final res = await post(
      '${householdPath(household)}$baseRoute/suggest',
      jsonEncode({"items": items.map((e) => e.id).toList()}),
      timeout: const Duration(seconds: 90),
    );
    if (res.statusCode != 200) return null;

    return {
      for (final e in List.from(jsonDecode(res.body)))
        e["id"] as int: e["category_id"] as int,
    };
  }

  Future<bool> setItemCategories(
    Household household,
    Map<Item, Category> categories,
  ) async {
    final res = await post(
      '${householdPath(household)}$baseRoute/items',
      jsonEncode({
        "items": [
          for (final e in categories.entries)
            {"id": e.key.id, "category_id": e.value.id},
        ],
      }),
    );

    return res.statusCode == 200;
  }
}
