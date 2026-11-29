import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/shoppinglist_cubit.dart';
import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/transaction_handler.dart';
import 'package:kitchenowl/services/transactions/category.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';
import 'package:shared_preferences/shared_preferences.dart';

const milk = ShoppinglistItem(id: 1, name: "Milk");
const eggs = ShoppinglistItem(id: 2, name: "Eggs");

/// Keeps a cache of the lists that changes are applied to, like the real
/// handler, and holds category fetches until the test releases them.
class CachingTransactionHandler extends TransactionHandler {
  List<ShoppingList> cache = [
    const ShoppingList(id: 10, name: "Groceries", items: [milk, eggs]),
  ];
  bool holdCategories = false;
  final List<Completer<List<Category>>> heldCategoryFetches = [];

  CachingTransactionHandler() : super.internal();

  // The cubit sorts fetched lists in place, so hand out mutable copies.
  List<ShoppingList> get _cacheCopy =>
      cache.map((l) => l.copyWith(items: List.of(l.items))).toList();

  @override
  Future<T> runTransaction<T>(Transaction<T> t,
      {bool forceOffline = false, bool saveTransaction = true}) async {
    if (t is TransactionShoppingListGet) return _cacheCopy as T;
    if (t is TransactionCategoriesGet) {
      if (!holdCategories) return <Category>[] as T;
      final fetch = Completer<List<Category>>();
      heldCategoryFetches.add(fetch);
      return await fetch.future as T;
    }
    if (t is ShoppingListChange) {
      cache = (t as ShoppingListChange).applyTo(cache);
      return true as T;
    }
    throw UnimplementedError("Unexpected transaction ${t.runtimeType}");
  }
}

Future<void> settle() async {
  for (int i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

List<String> itemNames(ShoppinglistCubit cubit) =>
    cubit.state.shoppinglists[10]?.items.map((e) => e.name).toList() ?? [];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test("an item ticked off while a refresh is finishing stays off", () async {
    final handler = CachingTransactionHandler();
    final cubit = ShoppinglistCubit.forTesting(handler, const Household(id: 1));
    addTearDown(cubit.close);
    await settle();
    expect(itemNames(cubit), containsAll(["Milk", "Eggs"]));

    // A refresh has its lists but is still waiting for the categories...
    handler.holdCategories = true;
    final refresh = cubit.refresh();
    await settle();
    expect(handler.heldCategoryFetches, hasLength(1));

    // ...when milk is ticked off.
    await cubit.remove(milk);
    expect(itemNames(cubit), ["Eggs"]);

    handler.heldCategoryFetches.single.complete([]);
    await refresh;
    expect(itemNames(cubit), ["Eggs"],
        reason: "the refresh must not show the lists it fetched before");
  });
}
