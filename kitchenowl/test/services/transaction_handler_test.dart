import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/services/storage/transaction_storage.dart';
import 'package:kitchenowl/services/transaction_handler.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';

TransactionShoppingListAddItem addItem(String name) =>
    TransactionShoppingListAddItem(
      household: const Household(id: 1),
      shoppinglist: const ShoppingList(id: 1, name: "Groceries"),
      item: Item(name: name),
    );

Future<List<String>> queued() async =>
    (await TransactionStorage.getInstance().readTransactions())
        .map((t) => (t as TransactionShoppingListAddItem).item.name)
        .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // the test binding answers every request with 400 otherwise
  HttpOverrides.global = null;

  late HttpServer server;
  late List<String> received;
  late Completer<void> firstRequest;
  late Completer<void> respond;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('kitchenowl_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      if (request.uri.path.endsWith('/add-item-by-name')) {
        final String name = jsonDecode(body)['name'];
        received.add(name);
        if (!firstRequest.isCompleted) firstRequest.complete();
        await respond.future;
        if (name == "Rejected") request.response.statusCode = 400;
      } else {
        request.response.write(
          jsonEncode({'msg': 'OK', 'version': 9999, 'min_frontend_version': 0}),
        );
      }
      await request.response.close();
    });
    await ApiService.connectTo('http://127.0.0.1:${server.port}');
    expect(ApiService.getInstance().isConnected(), true);
  });

  tearDownAll(() => server.close(force: true));

  setUp(() async {
    received = [];
    firstRequest = Completer();
    respond = Completer();
    await TransactionStorage.getInstance().clearTransactions();
  });

  test("Changes queued while the queue is being sent are kept", () async {
    await TransactionStorage.getInstance().addTransaction(addItem("Milk"));
    final run = TransactionHandler.getInstance().runOpenTransactions();
    await firstRequest.future;
    await TransactionStorage.getInstance().addTransaction(addItem("Eggs"));
    respond.complete();
    await run;
    // the write used to be left running after the call returned
    await Future.delayed(const Duration(milliseconds: 100));

    expect(received, ["Milk"]);
    expect(await queued(), ["Eggs"]);
  });

  test("Overlapping calls send the queue once", () async {
    await TransactionStorage.getInstance().addTransaction(addItem("Milk"));
    final first = TransactionHandler.getInstance().runOpenTransactions();
    final second = TransactionHandler.getInstance().runOpenTransactions();
    await firstRequest.future;
    await Future.delayed(const Duration(milliseconds: 100));
    respond.complete();
    await Future.wait([first, second]);

    expect(received, ["Milk"]);
    expect(await queued(), isEmpty);
  });

  test("A rejected change stays queued and can be sent later", () async {
    for (final name in ["Milk", "Rejected", "Eggs"]) {
      await TransactionStorage.getInstance().addTransaction(addItem(name));
    }
    respond.complete();
    await TransactionHandler.getInstance().runOpenTransactions();
    await Future.delayed(const Duration(milliseconds: 100));
    expect(await queued(), ["Rejected"]);

    await TransactionHandler.getInstance().runOpenTransactions();
    expect(received, ["Milk", "Rejected", "Eggs", "Rejected"]);
  });

  test("Changes queued at the same time are all kept", () async {
    final names = ["Milk", "Eggs", "Bread", "Butter", "Salt"];
    await Future.wait(
      names.map(
        (name) =>
            TransactionStorage.getInstance().addTransaction(addItem(name)),
      ),
    );

    expect(await queued(), names);
  });
}
