import 'package:flutter/foundation.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/services/storage/transaction_storage.dart';

/// A change made on this device, or announced by the server, that a snapshot
/// from the server might not include yet.
class _Change {
  /// Narrowed when newer changes replace part of it.
  Transaction transaction;

  /// When the change was made on this device, or arrived from the server.
  final int madeAt;

  /// When the server confirmed or announced it. Null while it is on its way
  /// or queued.
  int? confirmedAt;

  /// Whether it is queued and being sent right now.
  bool sending = false;

  _Change(this.transaction, this.madeAt);
}

/// Runs transactions online when possible and offline otherwise.
///
/// Changes are applied to the local cache straight away. When a snapshot read
/// (a [SnapshotTransaction]) comes back from the server, every change the
/// server may not have applied before building it is re-applied on top, so a
/// slow response can never undo a change made while it was on its way.
class TransactionHandler {
  static TransactionHandler? _instance;

  /// Orders events: ticks when a change is made, confirmed or announced, and
  /// when a snapshot read is sent.
  int _clock = 0;

  /// Changes that are on their way, plus confirmed ones that a rebase may
  /// still need (see [_prune]).
  final List<_Change> _sent = [];
  final List<int> _snapshotReadsInFlight = [];

  /// The offline queue, in the order the changes were made. Only this class
  /// writes it. It is kept in memory so that rebasing a snapshot never has to
  /// wait on storage, and only ever changed in place.
  List<_Change>? _queue;
  Future<List<_Change>>? _queueLoading;
  Future<void> _queueWrite = Future.value();
  Future<void>? _sendingQueue;
  bool _sendQueueAgain = false;

  TransactionHandler.internal();

  static TransactionHandler getInstance() {
    _instance ??= TransactionHandler.internal();

    return _instance!;
  }

  @protected
  bool get isForcedOffline => App.isForcedOffline;

  @protected
  Future<List<Transaction>> readQueuedTransactions() =>
      TransactionStorage.getInstance().readTransactions();

  @protected
  Future<void> writeQueuedTransactions(List<Transaction> transactions) =>
      TransactionStorage.getInstance().setTransaction(transactions);

  Future<List<_Change>> _loadQueue() async {
    if (_queue != null) return _queue!;
    _queueLoading ??= readQueuedTransactions().then((transactions) => [
          // Made before anything in this session, in queue order.
          for (int i = 0; i < transactions.length; i++)
            _Change(transactions[i], i - transactions.length),
        ]);
    final loaded = await _queueLoading!;
    _queue ??= loaded;

    return _queue!;
  }

  Future<bool> hasQueuedChanges() async => (await _loadQueue()).isNotEmpty;

  /// Writes the queue as it is when the write starts. Writes run one at a
  /// time, so the last one always leaves the latest queue on disk. The queue
  /// in memory is the one that counts, so a failed write is only logged.
  Future<void> _persistQueue() => _queueWrite = _queueWrite.then(
        (_) => writeQueuedTransactions(
          [for (final change in _queue!) change.transaction],
        ).catchError((Object e) {
          debugPrint("Saving the offline queue failed: $e");
        }),
      );

  /// Sends the offline queue in order. If asked again while sending, sends
  /// what is left once more when done, instead of sending twice at once.
  Future<void> runOpenTransactions() {
    if (_sendingQueue != null) {
      _sendQueueAgain = true;

      return _sendingQueue!;
    }

    return _sendingQueue = _sendQueueUntilDone();
  }

  Future<void> _sendQueueUntilDone() async {
    try {
      do {
        _sendQueueAgain = false;
        await _sendQueue();
      } while (_sendQueueAgain);
    } finally {
      _sendingQueue = null;
    }
  }

  Future<void> _sendQueue() async {
    if (!ApiService.getInstance().isConnected()) return;
    final queue = await _loadQueue();
    final now = DateTime.now();
    try {
      for (final change in List.of(queue)) {
        // Dropped while an earlier change was being sent.
        if (!queue.contains(change)) continue;
        final t = change.transaction;
        if (t is ErrorTransaction || now.difference(t.timestamp).inDays >= 3) {
          queue.remove(change);
          continue;
        }
        // Stays in the queue while it is on its way, so a snapshot read in
        // the meantime re-applies it either way.
        change.sending = true;
        bool sent;
        try {
          sent = _succeeded(await t.runOnline());
        } catch (e) {
          debugPrint("Sending a queued change failed: $e");
          sent = false;
        } finally {
          change.sending = false;
        }
        if (sent) {
          queue.remove(change);
          _sent.add(change);
          _settle(change, true);
        } else if (!_narrowToWhatNewerChangesLeave(change)) {
          queue.remove(change);
        }
      }
    } finally {
      _prune();
      await _persistQueue();
    }
  }

  Future<T> runTransaction<T>(
    Transaction<T> t, {
    bool forceOffline = false,
    bool saveTransaction = true,
  }) async {
    final change = t.saveTransaction && saveTransaction ? _logChange(t) : null;
    var confirmed = false;
    try {
      T? local;
      if (change != null) {
        // Apply the change to the cache right away, so anything read from the
        // cache from now on includes it.
        local = await t.runLocal();
        await _supersedeQueuedChanges(t);
      }
      // A transaction forced offline only reads the cache, so it shouldn't
      // wait for a reconnection attempt.
      if (!forceOffline && !ApiService.getInstance().isConnected()) {
        await ApiService.getInstance().refresh();
      }
      if (!forceOffline &&
          !isForcedOffline &&
          ApiService.getInstance().isConnected()) {
        final T? res = t is SnapshotTransaction<T>
            ? await _readSnapshot(t)
            : await t.runOnline();
        if (_succeeded(res)) {
          confirmed = true;
          return res as T;
        }
      }
      if (change != null) {
        final queue = await _loadQueue();
        // Move it from the log to the queue in one step, so a snapshot read
        // always finds it in one or the other. Changes made since may have
        // replaced it, in which case only what they leave is queued.
        _sent.remove(change);
        if (_narrowToWhatNewerChangesLeave(change)) {
          final i = queue.indexWhere((c) => c.madeAt > change.madeAt);
          queue.insert(i < 0 ? queue.length : i, change);
        }
        await _persistQueue();

        return local as T;
      }

      return await t.runLocal();
    } finally {
      if (change != null) _settle(change, confirmed);
    }
  }

  /// Applies a change that another client made, and that the server has
  /// already applied and announced, to the local cache.
  ///
  /// It is also re-applied to any snapshot that was requested before it
  /// arrived, so an older snapshot cannot undo it.
  Future<T> applyRemoteChange<T>(Transaction<T> t) async {
    _settle(_logChange(t), true);
    final local = await t.runLocal();
    await _supersedeQueuedChanges(t);

    return local;
  }

  bool _succeeded(dynamic res) => res != null && (res is! bool || res);

  _Change _logChange(Transaction t) {
    final change = _Change(t, ++_clock);
    _sent.add(change);

    return change;
  }

  /// Narrows or drops queued changes that [t] replaces. Changes being sent
  /// right now are left alone, and narrowed if sending them fails.
  Future<void> _supersedeQueuedChanges(Transaction t) async {
    final queue = await _loadQueue();
    var changed = false;
    for (final queued in List.of(queue)) {
      if (queued.sending) continue;
      final left = t.supersede(queued.transaction);
      if (identical(left, queued.transaction)) continue;
      changed = true;
      if (left == null) {
        queue.remove(queued);
      } else {
        queued.transaction = left;
      }
    }
    if (changed) {
      _prune();
      await _persistQueue();
    }
  }

  /// Narrows [change], which the server may not have applied, to what the
  /// changes made after it leave of it. Returns false if nothing is left.
  bool _narrowToWhatNewerChangesLeave(_Change change) {
    final newer = [..._sent, ...?_queue]
        .where((c) => c.madeAt > change.madeAt)
        .toList()
      ..sort((a, b) => a.madeAt.compareTo(b.madeAt));
    Transaction? left = change.transaction;
    for (final c in newer) {
      left = c.transaction.supersede(left!);
      if (left == null) return false;
    }
    change.transaction = left!;

    return true;
  }

  void _settle(_Change change, bool confirmed) {
    if (confirmed) {
      change.confirmedAt = ++_clock;
    } else {
      // Not sent, or the server refused it. If it is worth keeping it is in
      // the offline queue now.
      _sent.remove(change);
    }
    _prune();
  }

  /// Drops confirmed changes no rebase needs any more. A confirmed change is
  /// in every snapshot sent after the confirmation, but it is kept while:
  /// - a snapshot read sent before the confirmation is in flight, or
  /// - an older change is still on its way or queued: re-applying that one
  ///   means re-applying everything made after it too, in order.
  void _prune() {
    int? oldest(Iterable<int> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a < b ? a : b);
    final oldestRead = oldest(_snapshotReadsInFlight);
    final oldestUnconfirmed = oldest([
      for (final c in _sent)
        if (c.confirmedAt == null) c.madeAt,
      for (final c in _queue ?? <_Change>[])
        if (c.transaction is! ErrorTransaction) c.madeAt,
    ]);
    _sent.removeWhere((c) =>
        c.confirmedAt != null &&
        (oldestRead == null || c.confirmedAt! < oldestRead) &&
        (oldestUnconfirmed == null || c.madeAt < oldestUnconfirmed));
  }

  Future<T?> _readSnapshot<T>(Transaction<T> t) async {
    await _loadQueue();
    final sentAt = ++_clock;
    _snapshotReadsInFlight.add(sentAt);
    try {
      final snapshot = await t.runOnline();
      if (!_succeeded(snapshot)) return snapshot;

      // No await between collecting the changes and rebasing, so a change
      // made in between cannot be missed.
      return await (t as SnapshotTransaction<T>)
          .rebase(snapshot as T, _changesMissingFrom(sentAt));
    } finally {
      _snapshotReadsInFlight.remove(sentAt);
      _prune();
    }
  }

  /// The changes to re-apply to a snapshot sent at [sentAt], in the order
  /// they were made, which is the order the server applies them unless
  /// several were on their way at once.
  ///
  /// The snapshot may be missing changes still on their way or queued, and
  /// changes confirmed or announced after [sentAt]. Every change made after
  /// the oldest of those is re-applied too, so they stay in order. Other
  /// changes are left out: the server applied them before it built the
  /// snapshot, and re-applying one could undo a newer change from another
  /// client.
  List<Transaction> _changesMissingFrom(int sentAt) {
    final changes = [
      ..._sent,
      ...?_queue?.where((c) => c.transaction is! ErrorTransaction),
    ];
    final missing = changes
        .where((c) => c.confirmedAt == null || c.confirmedAt! > sentAt)
        .map((c) => c.madeAt);
    if (missing.isEmpty) return [];
    final from = missing.reduce((a, b) => a < b ? a : b);

    return [
      for (final change in changes.where((c) => c.madeAt >= from).toList()
        ..sort((a, b) => a.madeAt.compareTo(b.madeAt)))
        change.transaction,
    ];
  }
}
