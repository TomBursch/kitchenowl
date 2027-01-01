import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/shoppinglist_cubit.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/transaction_handler.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';

class _RecordingTransactionHandler extends TransactionHandler {
  _RecordingTransactionHandler() : super.internal();

  final List<Transaction<dynamic>> transactions = [];

  @override
  Future<T> runTransaction<T>(
    Transaction<T> t, {
    bool forceOffline = false,
    bool saveTransaction = true,
  }) async {
    transactions.add(t);
    return true as T;
  }
}

void main() {
  const household = Household(id: 1);
  const itemA = ShoppinglistItem(id: 50, name: 'Bananas');
  const itemB = ShoppinglistItem(id: 30, name: 'Milk');
  const itemC = ShoppinglistItem(id: 10, name: 'Eggs');
  const list = ShoppingList(
    id: 1,
    name: 'Groceries',
    items: [itemA, itemB, itemC],
  );

  test('Confirm mode records per-item tap timestamps and order', () async {
    final handler = _RecordingTransactionHandler();
    var tick = DateTime.utc(2027, 1, 1, 12, 0, 0);
    DateTime fakeNow() {
      final current = tick;
      tick = tick.add(const Duration(seconds: 30));
      return current;
    }

    final cubit = ShoppinglistCubit.forTesting(
      handler,
      household,
      ShoppinglistCubitState(
        selectedShoppinglistId: 1,
        shoppinglists: {1: list},
      ),
      now: fakeNow,
    );
    addTearDown(cubit.close);

    // Tap descending IDs: 50 -> 30 -> 10
    cubit.selectItem(itemA); // 12:00:00
    cubit.selectItem(itemB); // 12:00:30
    cubit.selectItem(itemC); // 12:01:00
    await cubit.confirmRemove();

    expect(cubit.state.selectedListItems, isEmpty);
    expect(handler.transactions, hasLength(1));

    final tx = handler.transactions.single as TransactionShoppingListRemoveItems;
    expect(tx.items.map((e) => e.id).toList(), [50, 30, 10]);
    expect(tx.itemTimestamps, {
      50: DateTime.utc(2027, 1, 1, 12, 0, 0),
      30: DateTime.utc(2027, 1, 1, 12, 0, 30),
      10: DateTime.utc(2027, 1, 1, 12, 1, 0),
    });
  });

  test('Deselecting and reselecting updates the item tap timestamp', () async {
    final handler = _RecordingTransactionHandler();
    var tick = DateTime.utc(2027, 1, 1, 12, 0, 0);
    DateTime fakeNow() {
      final current = tick;
      tick = tick.add(const Duration(seconds: 30));
      return current;
    }

    final cubit = ShoppinglistCubit.forTesting(
      handler,
      household,
      ShoppinglistCubitState(
        selectedShoppinglistId: 1,
        shoppinglists: {1: list},
      ),
      now: fakeNow,
    );
    addTearDown(cubit.close);

    cubit.selectItem(itemA); // 12:00:00
    cubit.selectItem(itemB); // 12:00:30
    cubit.selectItem(itemA); // deselect (12:01:00 not used)
    cubit.selectItem(itemA); // reselect at 12:01:00
    await cubit.confirmRemove();

    final tx = handler.transactions.single as TransactionShoppingListRemoveItems;
    expect(tx.items.map((e) => e.id).toList(), [30, 50]);
    expect(tx.itemTimestamps, {
      30: DateTime.utc(2027, 1, 1, 12, 0, 30),
      50: DateTime.utc(2027, 1, 1, 12, 1, 0),
    });
  });
}
