import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/transaction_handler.dart';

final _start = DateTime.now();
int _ticks = 0;

/// Distinct timestamps, since transactions compare equal by class and time.
DateTime nextTimestamp() => _start.add(Duration(milliseconds: _ticks++));

/// Adds or removes one item; the server answers when the test says so.
class FakeChange extends Transaction<bool> {
  final String item;
  final bool add;
  final Completer<bool> response = Completer();
  // A list, since transactions are immutable.
  final List<void> sends = [];

  FakeChange.remove(this.item, {DateTime? timestamp})
      : add = false,
        super.internal(timestamp ?? nextTimestamp(), "FakeChange");
  FakeChange.add(this.item)
      : add = true,
        super.internal(nextTimestamp(), "FakeChange");

  @override
  bool get saveTransaction => true;

  List<String> applyTo(List<String> items) => add
      ? (items.contains(item) ? items : [...items, item])
      : items.where((e) => e != item).toList();

  @override
  Transaction? supersede(Transaction older) =>
      older is FakeChange && older.item == item && (!add || !older.add)
          ? null
          : older;

  @override
  Future<bool> runLocal() async => true;

  @override
  Future<bool?> runOnline() {
    sends.add(null);

    return response.future;
  }
}

/// Fetches the whole list; the server answers when the test says so.
class FakeListGet extends Transaction<List<String>>
    implements SnapshotTransaction<List<String>> {
  final Completer<List<String>> response = Completer();

  FakeListGet() : super.internal(nextTimestamp(), "FakeListGet");

  @override
  Future<List<String>> runLocal() async => [];

  @override
  Future<List<String>?> runOnline() => response.future;

  @override
  Future<List<String>> rebase(
    List<String> snapshot,
    List<Transaction> changes,
  ) async =>
      changes.whereType<FakeChange>().fold<List<String>>(
          snapshot, (items, change) => change.applyTo(items));
}

class TestTransactionHandler extends TransactionHandler {
  List<Transaction> queue;
  bool failWrites = false;

  TestTransactionHandler([List<Transaction>? queue])
      : queue = queue ?? [],
        super.internal();

  @override
  bool get isForcedOffline => false;

  @override
  Future<List<Transaction>> readQueuedTransactions() async => List.of(queue);

  @override
  Future<void> writeQueuedTransactions(List<Transaction> transactions) async {
    if (failWrites) throw Exception("disk full");
    queue = List.of(transactions);
  }
}

/// Lets pending futures run.
Future<void> settle() async {
  for (int i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestTransactionHandler handler;

  setUp(() => handler = TestTransactionHandler());

  /// Sends [change] and lets the server confirm it.
  Future<void> confirm(FakeChange change) async {
    final sent = handler.runTransaction(change);
    change.response.complete(true);
    expect(await sent, isTrue);
  }

  /// Starts fetching the list; the server has not answered yet.
  Future<(FakeListGet, Future<List<String>>)> startFetch() async {
    final read = FakeListGet();
    final result = handler.runTransaction(read);
    await settle();

    return (read, result);
  }

  test("re-applies a change confirmed while the list was being fetched",
      () async {
    final (read, result) = await startFetch();
    await confirm(FakeChange.remove("milk"));

    read.response.complete(["milk", "eggs"]);
    expect(await result, ["eggs"]);
  });

  test("re-applies a change that is still on its way", () async {
    final (read, result) = await startFetch();
    final remove = FakeChange.remove("milk");
    final sent = handler.runTransaction(remove);
    await settle();

    read.response.complete(["milk", "eggs"]);
    expect(await result, ["eggs"]);

    remove.response.complete(true);
    await sent;
  });

  test("leaves out a change confirmed before the list was requested", () async {
    await confirm(FakeChange.remove("milk"));

    // Someone else added milk again after the removal.
    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs"]);
    expect(await result, ["milk", "eggs"]);
  });

  test("drops confirmed changes once no older fetch is in flight", () async {
    final (firstRead, firstResult) = await startFetch();
    await confirm(FakeChange.remove("milk"));
    firstRead.response.complete(["milk", "eggs"]);
    expect(await firstResult, ["eggs"]);

    // Milk was added again since; a new fetch should show it.
    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs"]);
    expect(await result, ["milk", "eggs"]);
  });

  test("re-applies changes waiting in the offline queue", () async {
    handler = TestTransactionHandler([FakeChange.remove("milk")]);

    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs"]);
    expect(await result, ["eggs"]);
  });

  test(
      "a change the server refuses while fetching is re-applied from the queue",
      () async {
    final (read, result) = await startFetch();
    final remove = FakeChange.remove("milk");
    final sent = handler.runTransaction(remove);
    remove.response.complete(false);
    await sent;
    expect(handler.queue, [remove]);

    read.response.complete(["milk", "eggs"]);
    expect(await result, ["eggs"]);
  });

  test("re-applies a change from another device that arrived while fetching",
      () async {
    final (read, result) = await startFetch();
    await handler.applyRemoteChange(FakeChange.remove("eggs"));

    read.response.complete(["milk", "eggs"]);
    expect(await result, ["milk"]);
  });

  test("re-applies changes in the order the server confirmed them", () async {
    final (read, result) = await startFetch();
    await confirm(FakeChange.remove("milk"));
    await confirm(FakeChange.add("milk"));

    read.response.complete(["eggs"]);
    expect(await result, ["eggs", "milk"]);
  });

  test("re-applies your own changes in the order you made them", () async {
    final (read, result) = await startFetch();
    final add = FakeChange.add("milk");
    final sent = handler.runTransaction(add);
    await settle();
    await confirm(FakeChange.remove("milk"));

    read.response.complete(["eggs"]);
    expect(await result, ["eggs"]);

    add.response.complete(true);
    await sent;
  });

  test("re-applies changes made after one that is still on its way",
      () async {
    final remove = FakeChange.remove("milk");
    final sent = handler.runTransaction(remove);
    await settle();
    // Milk is added back, and the server confirms that first.
    await confirm(FakeChange.add("milk"));

    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs"]);
    expect(await result, ["eggs", "milk"]);

    remove.response.complete(true);
    await sent;
  });

  test("drops a change that fails after a newer change replaced it",
      () async {
    final remove = FakeChange.remove("milk");
    final sent = handler.runTransaction(remove);
    await settle();
    await confirm(FakeChange.add("milk"));

    remove.response.complete(false);
    await sent;
    expect(handler.queue, isEmpty);

    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs"]);
    expect(await result, ["milk", "eggs"]);
  });

  test("queues changes in the order they were made", () async {
    final first = FakeChange.remove("milk");
    final firstSent = handler.runTransaction(first);
    await settle();
    final second = FakeChange.remove("eggs");
    final secondSent = handler.runTransaction(second);
    second.response.complete(false);
    await secondSent;

    first.response.complete(false);
    await firstSent;
    expect(handler.queue, [first, second]);
  });

  test("a change is still queued when saving the queue fails", () async {
    handler.failWrites = true;
    final remove = FakeChange.remove("milk");
    final sent = handler.runTransaction(remove);
    remove.response.complete(false);
    expect(await sent, isTrue);

    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs"]);
    expect(await result, ["eggs"]);
  });

  test("a newer change to an item replaces a queued change to it", () async {
    handler = TestTransactionHandler([FakeChange.add("bread")]);

    await confirm(FakeChange.remove("bread"));
    expect(handler.queue, isEmpty);

    final (read, result) = await startFetch();
    read.response.complete(["eggs"]);
    expect(await result, ["eggs"]);
  });

  test("keeps a change that fails while a queued change fails", () async {
    final queued = FakeChange.remove("milk");
    handler = TestTransactionHandler([queued]);

    final sendingQueue = handler.runOpenTransactions();
    await settle();
    final failing = FakeChange.remove("eggs");
    final sent = handler.runTransaction(failing);
    await settle();

    // Both fail together, e.g. when the connection drops.
    queued.response.complete(false);
    failing.response.complete(false);
    await Future.wait([sendingQueue, sent]);
    expect(handler.queue, [queued, failing]);

    final (read, result) = await startFetch();
    read.response.complete(["milk", "eggs", "bread"]);
    expect(await result, ["bread"], reason: "both are still queued");
  });

  test("sends the queue once when asked to twice at the same time", () async {
    final queued = FakeChange.remove("milk");
    handler = TestTransactionHandler([queued]);

    final first = handler.runOpenTransactions();
    final second = handler.runOpenTransactions();
    await settle();
    expect(queued.sends, hasLength(1));

    queued.response.complete(true);
    await Future.wait([first, second]);
    expect(handler.queue, isEmpty);
  });

  test("sends the queue again when asked to while sending it", () async {
    final queued = FakeChange.remove("milk");
    handler = TestTransactionHandler([queued]);

    final first = handler.runOpenTransactions();
    await settle();
    // The connection drops and comes back while milk is being sent.
    final second = handler.runOpenTransactions();
    queued.response.complete(false);
    await Future.wait([first, second]);
    expect(queued.sends, hasLength(2));
    expect(handler.queue, [queued]);
  });

  test("drops queued changes older than three days instead of sending them",
      () async {
    final old = FakeChange.remove(
      "milk",
      timestamp: DateTime.now().subtract(const Duration(days: 4)),
    );
    handler = TestTransactionHandler([old]);

    await handler.runOpenTransactions();
    expect(old.sends, isEmpty);
    expect(handler.queue, isEmpty);
  });

  test("keeps changes queued while the offline queue is being sent", () async {
    final queued = FakeChange.remove("milk");
    handler = TestTransactionHandler([queued]);

    final sendingQueue = handler.runOpenTransactions();
    await settle();

    final failing = FakeChange.remove("eggs");
    final sent = handler.runTransaction(failing);
    failing.response.complete(false);
    await sent;

    queued.response.complete(true);
    await sendingQueue;
    expect(handler.queue, [failing]);
  });
}
