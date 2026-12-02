import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/item_edit_cubit.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/transactions/item.dart';

import 'local_only_transaction_handler.dart';

class _RecordingHandler extends LocalOnlyTransactionHandler {
  final transactions = <Transaction<dynamic>>[];

  TransactionItemUpdate get update =>
      transactions.whereType<TransactionItemUpdate>().single;

  @override
  Future<T> runTransaction<T>(Transaction<T> transaction,
      {bool forceOffline = false, bool saveTransaction = true}) {
    transactions.add(transaction);
    return super.runTransaction(transaction,
        forceOffline: forceOffline, saveTransaction: saveTransaction);
  }
}

void main() {
  const item = Item(id: 1, name: 'Tea', icon: 'tea');
  const icon =
      HouseholdItemIcon(id: 7, name: 'Loose leaf', filename: 'leaf.png');
  late _RecordingHandler handler;
  late ItemEditCubit<Item> cubit;

  setUp(() {
    handler = _RecordingHandler();
    cubit =
        ItemEditCubit(item: item, household: null, transactionHandler: handler);
    addTearDown(cubit.close);
  });

  test('choosing the current bundled icon explicitly clears the household icon',
      () async {
    cubit.setIcon((icon: item.icon, customIcon: null));
    await cubit.saveItem();

    final update = handler.update;
    expect(update.item.icon, item.icon);
    expect(update.item.customIcon, isNull);
    expect(update.updateCustomIcon, isTrue);
  });

  test('choosing a household icon saves it with the bundled fallback',
      () async {
    cubit.setIcon((icon: item.icon, customIcon: icon));
    await cubit.saveItem();

    final update = handler.update;
    expect(update.item.icon, item.icon);
    expect(update.item.customIcon, icon);
    expect(update.updateCustomIcon, isTrue);
  });

  test('renaming alone leaves the household icon assignment untouched',
      () async {
    cubit.setName('Mint tea');
    await cubit.saveItem();

    final update = handler.update;
    expect(update.item.name, 'Mint tea');
    expect(update.updateCustomIcon, isFalse);
  });
}
