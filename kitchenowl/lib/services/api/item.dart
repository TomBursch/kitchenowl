import 'dart:convert';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/services/api/api_service.dart';

extension ItemApi on ApiService {
  static const baseRoute = '/item';

  Future<List<HouseholdItemIcon>?> getHouseholdItemIcons(
    Household household,
  ) async {
    final res = await get('${householdPath(household)}/item-icons');
    if (res.statusCode != 200) return null;
    try {
      final icons = jsonDecode(res.body);
      if (icons is List) {
        return icons.map((icon) => HouseholdItemIcon.fromJson(icon)).toList();
      }
    } on FormatException {
      // Some older servers serve the web client for unknown routes.
    }
    return null;
  }

  Future<HouseholdItemIcon?> addHouseholdItemIcon(
    Household household,
    String name,
    String filename,
  ) async {
    final res = await post(
      '${householdPath(household)}/item-icons',
      jsonEncode({'name': name, 'filename': filename}),
    );
    if (res.statusCode != 200 && res.statusCode != 201) return null;
    return HouseholdItemIcon.fromJson(jsonDecode(res.body));
  }

  Future<List<Item>?> getAllItems(
    Household household,
  ) async {
    final res = await get('${householdPath(household)}$baseRoute');
    if (res.statusCode != 200) return null;

    final body = List.from(jsonDecode(res.body));

    return body.map((e) => Item.fromJson(e)).toList();
  }

  Future<Item?> getItem(Item item) async {
    final res = await get('$baseRoute/${item.id}');
    if (res.statusCode != 200) return null;

    final body = jsonDecode(res.body);

    return Item.fromJson(body);
  }

  Future<List<Recipe>?> getItemRecipes(Item item) async {
    final res = await get('$baseRoute/${item.id}/recipes');
    if (res.statusCode != 200) return null;

    final body = List.from(jsonDecode(res.body));

    return body.map((e) => Recipe.fromJson(e)).toList();
  }

  Future<List<ItemWithDescription>?> searchItem(
    Household household,
    String query,
  ) async {
    final res = await get(
      '${householdPath(household)}$baseRoute/search',
      queryParameters: {
        "query": query,
      },
    );
    if (res.statusCode != 200) return null;

    final body = List.from(jsonDecode(res.body));

    return body.map((e) => ItemWithDescription.fromJson(e)).toList();
  }

  Future<bool> deleteItem(Item item) async {
    final res = await delete('$baseRoute/${item.id}');

    return res.statusCode == 200;
  }

  Future<bool> updateItem(Item item, {bool updateCustomIcon = false}) async {
    final res = await post(
      '$baseRoute/${item.id}',
      jsonEncode(item.toUpdateJson(updateCustomIcon: updateCustomIcon)),
    );

    return res.statusCode == 200;
  }

  Future<bool> addItem(Household household, Item item) async {
    final res = await post(
        '${householdPath(household)}$baseRoute',
        jsonEncode(
            item.toUpdateJson(updateCustomIcon: item.customIcon != null)));

    return res.statusCode == 200;
  }

  Future<bool> mergeItems(Item item, Item other) async {
    final res = await post(
      '$baseRoute/${item.id}',
      jsonEncode({
        "merge_item_id": other.id,
      }),
    );

    return res.statusCode == 200;
  }
}
