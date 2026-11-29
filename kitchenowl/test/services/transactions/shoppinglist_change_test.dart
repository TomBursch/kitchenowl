import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/storage/mem_storage.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';

const household = Household(id: 1);

const milk = ShoppinglistItem(id: 1, name: "Milk");
const eggs = ShoppinglistItem(id: 2, name: "Eggs", description: "6");

const groceries = ShoppingList(
  id: 1,
  name: "Groceries",
  items: [milk, eggs],
  recentItems: [ItemWithDescription(id: 3, name: "Bread")],
);
const hardware = ShoppingList(
  id: 2,
  name: "Hardware",
  items: [ShoppinglistItem(id: 4, name: "Milk")],
);

// Const, so a change that modifies its input throws.
const lists = [groceries, hardware];

List<String> itemNames(List<ShoppingList> lists) =>
    lists.first.items.map((e) => e.name).toList();

List<String> recentNames(List<ShoppingList> lists) =>
    lists.first.recentItems.map((e) => e.name).toList();

final Map<String, ShoppingListChange> changes = {
  "add": TransactionShoppingListAddItem(
    household: household,
    shoppinglist: groceries,
    item: const ItemWithDescription(id: 3, name: "Bread"),
  ),
  "add an item already on the list": TransactionShoppingListAddItem(
    household: household,
    shoppinglist: groceries,
    item: const ItemWithDescription(id: 1, name: "Milk", description: "2 L"),
  ),
  "add an item already on the list by name": TransactionShoppingListAddItem(
    household: household,
    shoppinglist: groceries,
    item: const ItemWithDescription(name: "Eggs", description: "12"),
  ),
  "tick off": TransactionShoppingListRemoveItem(
    household: household,
    shoppinglist: groceries,
    item: milk,
  ),
  "tick off several": TransactionShoppingListRemoveItems(
    household: household,
    shoppinglist: groceries,
    items: [milk, eggs],
  ),
  "edit a description": TransactionShoppingListUpdateItem(
    household: household,
    shoppinglist: groceries,
    item: eggs,
    description: "12",
  ),
  "add with a description": TransactionShoppingListUpdateItem(
    household: household,
    shoppinglist: groceries,
    item: const Item(id: 5, name: "Butter"),
    description: "unsalted",
  ),
  "add recipe items": TransactionShoppingListAddRecipeItems(
    household: household,
    shoppinglist: groceries,
    items: const [
      RecipeItem(id: 1, name: "Milk", description: "100 ml"),
      RecipeItem(id: 6, name: "Flour", description: "500 g"),
    ],
  ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final cacheDir = await Directory.systemTemp.createTemp('kitchenowl_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cacheDir.path,
    );
  });

  group("applying a change twice gives the same result as once:", () {
    for (final MapEntry(key: name, value: change) in changes.entries) {
      test(name, () {
        final once = change.applyTo(lists);
        expect(change.applyTo(once), once);
        expect(once.last, hardware, reason: "only its own list changes");
      });
    }
  });

  test("adding an item already on the list sets its description", () {
    final result = changes["add an item already on the list"]!.applyTo(lists);
    expect(itemNames(result), ["Milk", "Eggs"]);
    expect(result.first.items.first.description, "2 L");
    expect(result.first.items.first.id, 1);
  });

  test("adding an item already on the list by name leaves it as it is", () {
    final change = changes["add an item already on the list by name"]!;
    expect(change.applyTo(lists).first, groceries);
  });

  test("ticking off an item moves it to the top of recently bought", () {
    final result = changes["tick off"]!.applyTo(lists);
    expect(itemNames(result), ["Eggs"]);
    expect(recentNames(result), ["Milk", "Bread"]);
  });

  test("ticking off several items lists each once in recently bought", () {
    final change = changes["tick off several"]!;
    final result = change.applyTo(change.applyTo(lists));
    expect(itemNames(result), isEmpty);
    expect(recentNames(result), ["Milk", "Eggs", "Bread"]);
  });

  test("editing an item that was ticked off meanwhile puts it back", () {
    // The server does the same.
    final withoutEggs = changes["tick off several"]!.applyTo(lists);
    final result = changes["edit a description"]!.applyTo(withoutEggs);
    expect(itemNames(result), ["Eggs"]);
    expect(result.first.items.single.description, "12");
  });

  test("editing a description keeps the rest of the item", () {
    final added = DateTime(2026, 1, 2);
    final edit = TransactionShoppingListUpdateItem(
      household: household,
      shoppinglist: groceries,
      item: eggs,
      description: "12",
    );
    final result = edit.applyTo([
      groceries.copyWith(items: [
        ShoppinglistItem(
            id: 2, name: "Eggs", createdAt: added, createdById: 7),
      ]),
    ]);
    expect(result.first.items.single.description, "12");
    expect(result.first.items.single.createdAt, added);
    expect(result.first.items.single.createdById, 7);
  });

  test("rebasing a fetched list applies shopping list changes and caches it",
      () async {
    final get = TransactionShoppingListGet(household: household);
    final result = await get.rebase(lists, [
      changes["tick off"]!,
      ErrorTransaction<bool>(DateTime.now(), "SomethingElse"),
      changes["add"]!,
    ]);

    expect(itemNames(result), ["Eggs", "Bread"]);
    expect(await MemStorage.getInstance().readShoppingLists(household), result);
  });

  test("runLocal applies a change to the cached lists", () async {
    await MemStorage.getInstance().writeShoppingLists(household, lists);

    expect(await changes["tick off"]!.runLocal(), isTrue);
    final cached = await MemStorage.getInstance().readShoppingLists(household);
    expect(itemNames(cached!), ["Eggs"]);
  });

  group("superseding queued changes:", () {
    List<String> namesIn(Transaction? change) =>
        (change as ShoppingListChange).itemNames.toList();

    test("ticking an item off replaces any older change to it", () {
      final tickOff = changes["tick off"]!;
      expect(tickOff.supersede(changes["add an item already on the list"]!),
          isNull);
      expect(tickOff.supersede(changes["tick off"]!), isNull);
      expect(tickOff.supersede(changes["add recipe items"]!), isNotNull);
      expect(namesIn(tickOff.supersede(changes["add recipe items"]!)),
          ["Flour"]);
    });

    test("putting an item back replaces an older removal of it", () {
      final tickOffBoth = changes["tick off several"]!;
      expect(changes["add recipe items"]!.supersede(changes["tick off"]!),
          isNull);
      expect(
          namesIn(changes["add an item already on the list by name"]!
              .supersede(tickOffBoth)),
          ["Milk"]);
    });

    test("setting a description replaces older changes that add the item",
        () {
      final setMilk = changes["add an item already on the list"]!;
      expect(namesIn(setMilk.supersede(changes["add recipe items"]!)),
          ["Flour"]);
      final editEggs = changes["edit a description"]!;
      expect(editEggs.supersede(editEggs), isNull);
    });

    test("changes that don't set a description leave other additions", () {
      final addByName = changes["add an item already on the list by name"]!;
      final editEggs = changes["edit a description"]!;
      expect(addByName.supersede(editEggs), same(editEggs));
      final recipe = changes["add recipe items"]!;
      final setMilk = changes["add an item already on the list"]!;
      expect(recipe.supersede(setMilk), same(setMilk));
    });

    test("a narrowed change keeps its timestamp", () {
      final narrowed =
          changes["tick off"]!.supersede(changes["add recipe items"]!)!;
      expect(narrowed.timestamp, changes["add recipe items"]!.timestamp);
    });

    test("only changes to the same list replace each other", () {
      final tickOffElsewhere = TransactionShoppingListRemoveItem(
        household: household,
        shoppinglist: hardware,
        item: milk,
      );
      final addMilk = changes["add an item already on the list"]!;
      expect(tickOffElsewhere.supersede(addMilk), same(addMilk));
    });
  });
}
