import 'dart:convert';

import 'package:kitchenowl/enums/shoppinglist_sorting.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/api/api_service.dart';

extension ShoppinglistApi on ApiService {
  static const baseRoute = '/shoppinglist';
  String route({Household? household, ShoppingList? shoppinglist}) =>
      "${household != null ? householdPath(household) : ""}$baseRoute${shoppinglist?.id != null ? "/${shoppinglist!.id}" : ""}";

  Future<List<ShoppingList>?> getShoppingLists(
    Household household, {
    ShoppinglistSorting sorting = ShoppinglistSorting.alphabetical,
    int recentItemlimit = 9,
  }) async {
    recentItemlimit = recentItemlimit > 120 ? 120 : recentItemlimit;
    final res = await get(
      route(household: household),
      queryParameters: {
        'orderby': sorting.index.toString(),
        'recent_limit': recentItemlimit.toString(),
      },
    );
    if (res.statusCode != 200) return null;

    final body = List.from(jsonDecode(res.body));

    return body.map((e) => ShoppingList.fromJson(e)).toList();
  }

  Future<bool> addShoppingList(
    Household household,
    ShoppingList shoppingList,
  ) async {
    final res = await post(
      route(household: household),
      jsonEncode(shoppingList.toJson()),
    );

    return res.statusCode == 200;
  }

  /// Updates the shopping list. Locations are only sent with
  /// [updateLocations] as older servers do not support them.
  Future<bool> updateShoppingList(
    ShoppingList shoppingList, {
    bool updateLocations = false,
  }) async {
    final res = await post(
      route(shoppinglist: shoppingList),
      jsonEncode(updateLocations
          ? shoppingList.toJsonWithLocations()
          : shoppingList.toJson()),
    );

    return res.statusCode == 200;
  }

  /// Sets the manual order of all shopping lists of the household.
  /// [shoppingLists] must contain every list of the household.
  Future<bool> reorderShoppingLists(
    Household household,
    List<ShoppingList> shoppingLists,
  ) async {
    final res = await post(
      '${route(household: household)}/reorder',
      jsonEncode({'ids': shoppingLists.map((e) => e.id).nonNulls.toList()}),
    );

    return res.statusCode == 200;
  }

  /// Makes [shoppingList] the default list of its household.
  Future<bool> setDefaultShoppingList(
    ShoppingList shoppingList,
  ) async {
    final res = await post(
      '${route(shoppinglist: shoppingList)}/default',
      jsonEncode({}),
    );

    return res.statusCode == 200;
  }

  Future<bool> deleteShoppingList(
    ShoppingList shoppingList,
  ) async {
    final res = await delete(route(shoppinglist: shoppingList));

    return res.statusCode == 200;
  }

  Future<bool> putItem(
    ShoppingList shoppinglist,
    Item item,
  ) async {
    final Map<String, dynamic> data = {};
    if (item is ItemWithDescription) {
      data['description'] = item.description;
    }
    final res = await put(
      '${route(shoppinglist: shoppinglist)}/item/${item.id}',
      jsonEncode(data),
    );

    return res.statusCode == 200;
  }

  Future<bool> addItemByName(
    ShoppingList shoppinglist,
    String name, [
    String? description,
  ]) async {
    final data = {'name': name};
    if (description != null) data['description'] = description;
    final res = await post(
      '${route(shoppinglist: shoppinglist)}/add-item-by-name',
      jsonEncode(data),
    );

    return res.statusCode == 200;
  }

  Future<bool> addRecipeItems(
    ShoppingList shoppinglist,
    List<RecipeItem> items,
  ) async {
    final res = await post(
      '${route(shoppinglist: shoppinglist)}/recipeitems',
      jsonEncode({'items': items.map((e) => e.toJsonWithId()).toList()}),
    );

    return res.statusCode == 200;
  }

  Future<bool> removeItem(
    ShoppingList shoppinglist,
    ShoppinglistItem item, [
    DateTime? time,
  ]) async {
    final res = await delete(
      '${route(shoppinglist: shoppinglist)}/item',
      body: jsonEncode({
        'item_id': item.id,
        if (time != null) 'removed_at': time.toUtc().millisecondsSinceEpoch,
      }),
    );

    return res.statusCode == 200;
  }

  Future<bool> removeItems(
    ShoppingList shoppinglist,
    List<ShoppinglistItem> items, [
    DateTime? time,
  ]) async {
    final res = await delete(
      '${route(shoppinglist: shoppinglist)}/items',
      body: jsonEncode({
        "items": items
            .map(
              (item) => {
                'item_id': item.id,
                if (time != null)
                  'removed_at': time.toUtc().millisecondsSinceEpoch,
              },
            )
            .toList(),
      }),
    );

    return res.statusCode == 200;
  }

  void onShoppinglistAdd(dynamic Function(dynamic) handler) {
    socket.on("shoppinglist:add", handler);
  }

  void offShoppinglistAdd(dynamic Function(dynamic) handler) {
    socket.off("shoppinglist:add", handler);
  }

  void onShoppinglistUpdate(dynamic Function(dynamic) handler) {
    socket.on("shoppinglist:update", handler);
  }

  void offShoppinglistUpdate(dynamic Function(dynamic) handler) {
    socket.off("shoppinglist:update", handler);
  }

  void onShoppinglistDelete(dynamic Function(dynamic) handler) {
    socket.on("shoppinglist:delete", handler);
  }

  void offShoppinglistDelete(dynamic Function(dynamic) handler) {
    socket.off("shoppinglist:delete", handler);
  }

  void onShoppinglistItemAdd(dynamic Function(dynamic) handler) {
    socket.on("shoppinglist_item:add", handler);
  }

  void offShoppinglistItemAdd(dynamic Function(dynamic) handler) {
    socket.off("shoppinglist_item:add", handler);
  }

  void onShoppinglistItemRemove(dynamic Function(dynamic) handler) {
    socket.on("shoppinglist_item:remove", handler);
  }

  void offShoppinglistItemRemove(dynamic Function(dynamic) handler) {
    socket.off("shoppinglist_item:remove", handler);
  }
}
