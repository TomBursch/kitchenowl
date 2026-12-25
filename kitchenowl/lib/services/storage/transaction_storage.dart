import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kitchenowl/services/transaction.dart';
import 'package:path_provider/path_provider.dart' as pathProvider;

class TransactionStorage {
  static TransactionStorage? _instance;

  TransactionStorage._internal();
  static TransactionStorage getInstance() {
    _instance ??= TransactionStorage._internal();

    return _instance!;
  }

  Future<void> _lastWrite = Future.value();

  /// Changes to the file run one after the other, so none overwrites another.
  Future<void> _synchronized(Future<void> Function() change) {
    final result = _lastWrite.then((_) => change());
    _lastWrite = result.catchError((_) {});

    return result;
  }

  Future<String> get _localPath async {
    return pathProvider
        .getApplicationSupportDirectory()
        .then((dir) => dir.path);
  }

  Future<File> get _localFile async {
    final path = await _localPath;

    return File('$path/transactions.json');
  }

  Future<List<Transaction>> readTransactions() async {
    if (!kIsWeb) {
      try {
        final file = await _localFile;
        final String content = await file.readAsString();

        return List<Transaction>.from(
          json.decode(content).map((e) => Transaction.fromJson(e)),
        );
      } catch (_) {}
    }

    return [];
  }

  Future<void> clearTransactions() async {
    if (!kIsWeb) {
      try {
        final file = await _localFile;
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  /// Removes [done] and keeps everything else, including transactions that
  /// were added after [done] was read.
  Future<void> removeTransactions(List<Transaction> done) =>
      _synchronized(() async {
        final transactions = await readTransactions();
        final entries =
            transactions.map((t) => json.encode(t.toJson())).toList();
        final count = transactions.length;
        for (final t in done) {
          final i = entries.indexOf(json.encode(t.toJson()));
          if (i < 0) continue;
          entries.removeAt(i);
          transactions.removeAt(i);
        }
        if (transactions.length < count) await _write(transactions);
      });

  Future<void> addTransaction(Transaction t) => _synchronized(() async {
        if (!kIsWeb) {
          final transactions = (await readTransactions());
          transactions.add(t);
          await _write(transactions);
        }
      });

  Future<void> _write(List<Transaction> transactions) async {
    final file = await _localFile;
    await file.writeAsString(
      json.encode(transactions.map((t) => t.toJson()).toList()),
    );
  }
}
