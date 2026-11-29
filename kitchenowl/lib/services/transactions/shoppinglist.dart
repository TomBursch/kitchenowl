import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/enums/shoppinglist_sorting.dart';
import 'package:kitchenowl/helpers/item_name.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/storage/mem_storage.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/api/api_service.dart';

/// A change to a shopping list that can be applied to any copy of the lists.
///
/// The TransactionHandler re-applies changes to every snapshot of the lists
/// fetched from the server until it knows the server has them, so [applyTo]
/// must not modify its argument, and applying a change twice must give the
/// same result as applying it once.
mixin ShoppingListChange on Transaction<bool> {
  ShoppingList get shoppinglist;

  /// The names of the items this change puts on, takes off or edits.
  Iterable<String> get itemNames;

  /// Whether this change takes items off the list.
  bool get removesItems => false;

  /// Whether this change sets the description of the items it puts on the
  /// list, whatever it was before.
  bool get setsDescription => false;

  List<ShoppingList> applyTo(List<ShoppingList> shoppingLists);

  /// A copy of this change that only affects the items named [names].
  ShoppingListChange only(Set<String> names) => this;

  /// Taking an item off the list replaces any older change to it. Putting it
  /// on the list replaces an older removal, and setting its description
  /// replaces any older change that put it on the list.
  @override
  Transaction? supersede(Transaction older) {
    if (older is! ShoppingListChange ||
        older.shoppinglist.id != shoppinglist.id ||
        !(removesItems || setsDescription || older.removesItems)) {
      return older;
    }
    final olderNames = older.itemNames.toSet();
    final left = olderNames.difference(itemNames.toSet());
    if (left.length == olderNames.length) return older;

    return left.isEmpty ? null : older.only(left);
  }
}

bool _sameItem(Item a, Item b) =>
    a.id != null && b.id != null ? a.id == b.id : a.name == b.name;

/// Applies [change] to the cached lists of [household]. Returns false if
/// [shoppinglist] is not cached.
Future<bool> _applyToCache(
  Household household,
  ShoppingList shoppinglist,
  ShoppingListChange change,
) async {
  final shoppingLists =
      await MemStorage.getInstance().readShoppingLists(household) ?? [];
  if (!shoppingLists.any((e) => e.id == shoppinglist.id)) return false;
  await MemStorage.getInstance()
      .writeShoppingLists(household, change.applyTo(shoppingLists));

  return true;
}

List<ShoppingList> _updateShoppingList(
  List<ShoppingList> shoppingLists,
  ShoppingList shoppinglist,
  ShoppingList Function(ShoppingList) update,
) =>
    shoppingLists.map((e) => e.id == shoppinglist.id ? update(e) : e).toList();

List<ItemWithDescription> _recentWithout(
  ShoppingList shoppingList,
  Iterable<String> names,
) {
  final remove = names.toSet();

  return shoppingList.recentItems
      .where((e) => !remove.contains(e.name))
      .toList();
}

class TransactionShoppingListGet extends Transaction<List<ShoppingList>>
    implements SnapshotTransaction<List<ShoppingList>> {
  final Household household;
  final ShoppinglistSorting sorting;

  TransactionShoppingListGet({
    DateTime? timestamp,
    required this.household,
    this.sorting = ShoppinglistSorting.alphabetical,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListGet",
        );

  @override
  Future<List<ShoppingList>> runLocal() async {
    return await MemStorage.getInstance().readShoppingLists(household) ?? [];
  }

  @override
  Future<List<ShoppingList>?> runOnline() async {
    // Cached by [rebase], once pending changes are re-applied on top.
    return ApiService.getInstance().getShoppingLists(
      household,
      sorting: sorting,
      recentItemlimit: App.settings.recentItemsCount + 3,
    );
  }

  @override
  Future<List<ShoppingList>> rebase(
    List<ShoppingList> snapshot,
    List<Transaction> changes,
  ) async {
    final shoppingLists = changes
        .whereType<ShoppingListChange>()
        .fold(snapshot, (lists, change) => change.applyTo(lists));
    await MemStorage.getInstance().writeShoppingLists(household, shoppingLists);

    return shoppingLists;
  }
}

class TransactionShoppingListSearchItem extends Transaction<List<Item>> {
  final Household household;
  final String query;

  TransactionShoppingListSearchItem({
    required this.household,
    required this.query,
    DateTime? timestamp,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListSearchItem",
        );

  @override
  Future<List<Item>> runLocal() async {
    final normalizedQuery = normalizeItemName(query);
    final shoppingLists =
        await MemStorage.getInstance().readShoppingLists(household);
    return (shoppingLists
            ?.map((shoppingList) =>
                shoppingList.recentItems
                    .map((e) => Item.fromItem(item: e))
                    .toList() +
                shoppingList.items)
            .fold<List<Item>>(
          [],
          (p, e) => p + e,
        ) ??
        [])
      ..retainWhere((e) => normalizeItemName(e.name).contains(normalizedQuery));
  }

  @override
  Future<List<Item>?> runOnline() async {
    return await ApiService.getInstance().searchItem(household, query);
  }
}

class TransactionShoppingListAddItem extends Transaction<bool>
    with ShoppingListChange {
  final Household household;
  final ShoppingList shoppinglist;
  final Item item;

  TransactionShoppingListAddItem({
    required this.household,
    required this.shoppinglist,
    required this.item,
    DateTime? timestamp,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListAddItem",
        );

  factory TransactionShoppingListAddItem.fromJson(
    Map<String, dynamic> map,
    DateTime timestamp,
  ) =>
      TransactionShoppingListAddItem(
        household: Household.fromJson(map['household']),
        shoppinglist: ShoppingList.fromJson(map['shoppinglist']),
        item: ItemWithDescription.fromJson(map['item']),
        timestamp: timestamp,
      );

  @override
  bool get saveTransaction => true;

  @override
  Map<String, dynamic> toJson() => super.toJson()
    ..addAll({
      "household": household.toJsonWithId(),
      "shoppinglist": shoppinglist.toJsonWithId(),
      "item": item.toJsonWithId(),
    });

  @override
  Iterable<String> get itemNames => [item.name];

  @override
  bool get setsDescription => item.id != null;

  @override
  List<ShoppingList> applyTo(List<ShoppingList> shoppingLists) =>
      _updateShoppingList(shoppingLists, shoppinglist, (list) {
        final added = ShoppinglistItem.fromItem(item: item);
        final items = List.of(list.items);
        final i = items.indexWhere((e) => e.name == item.name);
        if (i < 0) {
          items.add(added);
        } else if (item.id != null) {
          // Like the server: adding by id sets the description, adding by
          // name leaves an item that is already on the list as it is.
          items[i] = items[i].copyWith(description: added.description);
        }

        return list.copyWith(
          items: items,
          recentItems: _recentWithout(list, [item.name]),
        );
      });

  @override
  Future<bool> runLocal() => _applyToCache(household, shoppinglist, this);

  @override
  Future<bool?> runOnline() {
    if (item.id != null) {
      return ApiService.getInstance().putItem(
        shoppinglist,
        item,
      );
    } else {
      return ApiService.getInstance().addItemByName(
        shoppinglist,
        item.name,
        (item is ItemWithDescription
            ? (item as ItemWithDescription).description
            : ""),
      );
    }
  }
}

class TransactionShoppingListRemoveItem extends Transaction<bool>
    with ShoppingListChange {
  final Household household;
  final ShoppingList shoppinglist;
  final ShoppinglistItem item;

  TransactionShoppingListRemoveItem({
    DateTime? timestamp,
    required this.household,
    required this.item,
    required this.shoppinglist,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListDeleteItem",
        );

  factory TransactionShoppingListRemoveItem.fromJson(
    Map<String, dynamic> map,
    DateTime timestamp,
  ) =>
      TransactionShoppingListRemoveItem(
        household: Household.fromJson(map['household']),
        shoppinglist: ShoppingList.fromJson(map['shoppinglist']),
        item: ShoppinglistItem.fromJson(map['item']),
        timestamp: timestamp,
      );

  @override
  bool get saveTransaction => true;

  @override
  Map<String, dynamic> toJson() => super.toJson()
    ..addAll({
      'household': household.toJsonWithId(),
      "shoppinglist": shoppinglist.toJsonWithId(),
      "item": item.toJsonWithId(),
    });

  @override
  Iterable<String> get itemNames => [item.name];

  @override
  bool get removesItems => true;

  @override
  List<ShoppingList> applyTo(List<ShoppingList> shoppingLists) =>
      _updateShoppingList(
        shoppingLists,
        shoppinglist,
        (list) => list.copyWith(
          items: list.items.where((e) => e.name != item.name).toList(),
          recentItems: [
            item,
            ..._recentWithout(list, [item.name])
          ],
        ),
      );

  @override
  Future<bool> runLocal() => _applyToCache(household, shoppinglist, this);

  @override
  Future<bool?> runOnline() {
    runLocal();

    return ApiService.getInstance().removeItem(shoppinglist, item, timestamp);
  }
}

class TransactionShoppingListRemoveItems extends Transaction<bool>
    with ShoppingListChange {
  final Household household;
  final ShoppingList shoppinglist;
  final List<ShoppinglistItem> items;

  TransactionShoppingListRemoveItems({
    DateTime? timestamp,
    required this.household,
    required this.items,
    required this.shoppinglist,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListDeleteItems",
        );

  factory TransactionShoppingListRemoveItems.fromJson(
    Map<String, dynamic> map,
    DateTime timestamp,
  ) =>
      TransactionShoppingListRemoveItems(
        household: Household.fromJson(map['household']),
        shoppinglist: ShoppingList.fromJson(map['shoppinglist']),
        items: List.from(map['items'])
            .map((e) => ShoppinglistItem.fromJson(e))
            .toList(),
        timestamp: timestamp,
      );

  @override
  bool get saveTransaction => true;

  @override
  Map<String, dynamic> toJson() => super.toJson()
    ..addAll({
      'household': household.toJsonWithId(),
      "shoppinglist": shoppinglist.toJsonWithId(),
      "items": items.map((e) => e.toJsonWithId()).toList(),
    });

  @override
  Iterable<String> get itemNames => items.map((e) => e.name);

  @override
  bool get removesItems => true;

  @override
  ShoppingListChange only(Set<String> names) =>
      TransactionShoppingListRemoveItems(
        household: household,
        shoppinglist: shoppinglist,
        items: items.where((e) => names.contains(e.name)).toList(),
        timestamp: timestamp,
      );

  @override
  List<ShoppingList> applyTo(List<ShoppingList> shoppingLists) {
    final names = items.map((e) => e.name).toSet();

    return _updateShoppingList(
      shoppingLists,
      shoppinglist,
      (list) => list.copyWith(
        items: list.items.where((e) => !names.contains(e.name)).toList(),
        recentItems: [...items, ..._recentWithout(list, names)],
      ),
    );
  }

  @override
  Future<bool> runLocal() => _applyToCache(household, shoppinglist, this);

  @override
  Future<bool?> runOnline() {
    runLocal();

    return ApiService.getInstance().removeItems(shoppinglist, items, timestamp);
  }
}

class TransactionShoppingListUpdateItem extends Transaction<bool>
    with ShoppingListChange {
  final Household household;
  final ShoppingList shoppinglist;
  final Item item;
  final String description;

  TransactionShoppingListUpdateItem({
    required this.household,
    required this.shoppinglist,
    required this.item,
    required this.description,
    DateTime? timestamp,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListUpdateItem",
        );

  factory TransactionShoppingListUpdateItem.fromJson(
    Map<String, dynamic> map,
    DateTime timestamp,
  ) =>
      TransactionShoppingListUpdateItem(
        household: Household.fromJson(map['household']),
        shoppinglist: ShoppingList.fromJson(map['shoppinglist']),
        item: Item.fromJson(map['item']),
        description: map['description'],
        timestamp: timestamp,
      );

  @override
  bool get saveTransaction => true;

  @override
  Map<String, dynamic> toJson() => super.toJson()
    ..addAll({
      'household': household.toJsonWithId(),
      "shoppinglist": shoppinglist.toJsonWithId(),
      "item": item.toJsonWithId(),
      "description": description,
    });

  @override
  Iterable<String> get itemNames => [item.name];

  @override
  bool get setsDescription => item.id != null;

  /// Like the server, puts the item on the list if it isn't (for example
  /// because it was ticked off while being edited) and sets its description.
  @override
  List<ShoppingList> applyTo(List<ShoppingList> shoppingLists) =>
      _updateShoppingList(shoppingLists, shoppinglist, (list) {
        final items = List.of(list.items);
        final i = items.indexWhere((e) => _sameItem(e, item));
        if (i >= 0) {
          items[i] = items[i].copyWith(description: description);
        } else {
          items.add(
            ShoppinglistItem.fromItem(item: item, description: description),
          );
        }

        return list.copyWith(
          items: items,
          recentItems: _recentWithout(list, [item.name]),
        );
      });

  @override
  Future<bool> runLocal() => _applyToCache(household, shoppinglist, this);

  @override
  Future<bool?> runOnline() async {
    return ApiService.getInstance().putItem(
      shoppinglist,
      ItemWithDescription.fromItem(item: item, description: description),
    );
  }
}

class TransactionShoppingListAddRecipeItems extends Transaction<bool>
    with ShoppingListChange {
  final Household household;
  final ShoppingList shoppinglist;
  final List<RecipeItem> items;

  TransactionShoppingListAddRecipeItems({
    required this.household,
    required this.shoppinglist,
    required this.items,
    DateTime? timestamp,
  }) : super.internal(
          timestamp ?? DateTime.now(),
          "TransactionShoppingListAddRecipeItems",
        );

  factory TransactionShoppingListAddRecipeItems.fromJson(
    Map<String, dynamic> map,
    DateTime timestamp,
  ) {
    final List<RecipeItem> items =
        List.from(map['items'].map((e) => RecipeItem.fromJson(e)));

    return TransactionShoppingListAddRecipeItems(
      household: Household.fromJson(map['household']),
      shoppinglist: ShoppingList.fromJson(map['shoppinglist']),
      items: items,
      timestamp: timestamp,
    );
  }

  @override
  bool get saveTransaction => true;

  @override
  Map<String, dynamic> toJson() => super.toJson()
    ..addAll({
      "household": household.toJsonWithId(),
      "shoppinglist": shoppinglist.toJsonWithId(),
      "items": items.map((e) => e.toJsonWithId()).toList(),
    });

  @override
  Iterable<String> get itemNames => items.map((e) => e.name);

  @override
  ShoppingListChange only(Set<String> names) =>
      TransactionShoppingListAddRecipeItems(
        household: household,
        shoppinglist: shoppinglist,
        items: items.where((e) => names.contains(e.name)).toList(),
        timestamp: timestamp,
      );

  @override
  List<ShoppingList> applyTo(List<ShoppingList> shoppingLists) =>
      _updateShoppingList(shoppingLists, shoppinglist, (list) {
        final listItems = List.of(list.items);
        for (final item in items) {
          final i = listItems.indexWhere((e) => e.id == item.id);
          if (i >= 0) {
            listItems[i] = item.toShoppingListItem();
          } else {
            listItems.add(item.toShoppingListItem());
          }
        }

        return list.copyWith(
          items: listItems,
          recentItems: _recentWithout(list, items.map((e) => e.name)),
        );
      });

  @override
  Future<bool> runLocal() => _applyToCache(household, shoppinglist, this);

  @override
  Future<bool?> runOnline() {
    return ApiService.getInstance().addRecipeItems(shoppinglist, items);
  }
}
