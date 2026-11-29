import 'package:kitchenowl/models/model.dart';
import 'package:kitchenowl/services/transactions/planner.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';

abstract class Transaction<T> extends Model {
  static final Map<String, Transaction Function(Map<String, dynamic>, DateTime)>
      _transactionTypes = {
    "TransactionShoppingListAddItem": (m, t) =>
        TransactionShoppingListAddItem.fromJson(m, t),
    "TransactionShoppingListDeleteItem": (m, t) =>
        TransactionShoppingListRemoveItem.fromJson(m, t),
    "TransactionShoppingListDeleteItems": (m, t) =>
        TransactionShoppingListRemoveItems.fromJson(m, t),
    "TransactionShoppingListUpdateItem": (m, t) =>
        TransactionShoppingListUpdateItem.fromJson(m, t),
    "TransactionShoppingListAddRecipeItems": (m, t) =>
        TransactionShoppingListAddRecipeItems.fromJson(m, t),
    "TransactionPlannerAddRecipe": (m, t) =>
        TransactionPlannerAddRecipe.fromJson(m, t),
    "TransactionPlannerRemoveRecipe": (m, t) =>
        TransactionPlannerRemoveRecipe.fromJson(m, t),
  };

  bool get saveTransaction => false;

  final String className;
  final DateTime timestamp;

  Future<T> runLocal();
  Future<T?> runOnline();

  /// What is left of [older], an older change that the server may not have
  /// applied yet, once this change is made: [older] itself if this change
  /// doesn't affect it, a narrower copy of it, or null if nothing is left.
  ///
  /// The TransactionHandler uses this to keep the offline queue free of
  /// changes that newer ones replace, so they are neither re-applied to
  /// snapshots nor sent after the newer change.
  Transaction? supersede(Transaction older) => older;

  const Transaction.internal(this.timestamp, this.className);

  factory Transaction.fromJson(Map<String, dynamic> map) {
    final DateTime timestamp =
        DateTime.tryParse(map['timestamp']) ?? DateTime.now();
    if (map.containsKey('className') &&
        _transactionTypes.containsKey(map['className'])) {
      try {
        return _transactionTypes[map['className']]!(map, timestamp)
            as Transaction<T>;
      } catch (e) {
        return ErrorTransaction<T>(
            timestamp,
            map.containsKey('className') ? map['className'] : "ERROR",
            e.toString());
      }
    }

    return ErrorTransaction<T>(
        timestamp,
        map.containsKey('className') ? map['className'] : "ERROR",
        "Could not find transaction class");
  }

  @override
  List<Object> get props => [className, timestamp];

  @override
  Map<String, dynamic> toJson() => {
        "className": className,
        "timestamp": timestamp.toIso8601String(),
      };
}

/// A read whose online result is a full snapshot of the server's state.
///
/// The server may not have applied every local change yet when it produced
/// the snapshot: a change can still be on its way, or queued while offline.
/// The TransactionHandler passes those changes to [rebase] in the order they
/// were made. [rebase] re-applies the ones it understands on top of
/// [snapshot], caches the result and returns it.
abstract interface class SnapshotTransaction<T> {
  Future<T> rebase(T snapshot, List<Transaction> changes);
}

class ErrorTransaction<T> extends Transaction<T> {
  final String message;

  const ErrorTransaction(super.timestamp, super.className, [this.message = ""])
      : super.internal();

  @override
  Future<T> runLocal() {
    throw UnimplementedError();
  }

  @override
  Future<T> runOnline() {
    throw UnimplementedError();
  }
}
