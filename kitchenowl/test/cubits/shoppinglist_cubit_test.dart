import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/shoppinglist_cubit.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/services/storage/mem_storage.dart';
import 'package:kitchenowl/services/storage/transaction_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const household = Household(id: 1);

List<String> names(ShoppinglistCubitState state) =>
    state.selectedShoppinglist!.items.map((e) => e.name).toList();

Future<List<String>> cachedNames() async =>
    (await MemStorage.getInstance().readShoppingLists(household))!
        .first
        .items
        .map((e) => e.name)
        .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ShoppinglistCubit cubit;
  // The items of every state at the time it was emitted, i.e. what is rendered
  late List<List<String>> shown;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('kitchenowl_test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/device_info'),
      (_) => Completer().future,
    );
    PackageInfo.setMockInitialValues(
      appName: 'KitchenOwl',
      packageName: 'kitchenowl',
      version: '0.0.0',
      buildNumber: '0',
      buildSignature: '',
    );
    // The test binding answers every request with 400: the app is offline
    SharedPreferences.setMockInitialValues({'URL': 'http://localhost'});
    FlutterSecureStorage.setMockInitialValues({});
    App();
    await pumpEventQueue();
    await ApiService.getInstance().refresh();
    expect(ApiService.getInstance().isConnected(), false);
  });

  setUp(() async {
    await TransactionStorage.getInstance().clearTransactions();
    await MemStorage.getInstance().writeCategories(household, []);
    await MemStorage.getInstance().writeShoppingLists(household, [
      ShoppingList(
        id: 1,
        name: "Groceries",
        items: [const ShoppinglistItem(id: 1, name: "Milk")],
        recentItems: [const ItemWithDescription(id: 2, name: "Eggs")],
      ),
    ]);
    cubit = ShoppinglistCubit(household);
    await cubit.refresh();
    shown = [];
    cubit.stream.listen((state) => shown.add(names(state)));
  });

  tearDown(() => cubit.close());

  Future<void> searchAndAdd(String name) async {
    await cubit.search(name);
    final result = (cubit.state as SearchShoppinglistCubitState).result;
    await cubit.add(result.firstWhere((e) => e.name == name));
    await pumpEventQueue();
  }

  test("A new item is shown after adding it from the search", () async {
    await searchAndAdd("New item");

    expect(cubit.state, isNot(isA<SearchShoppinglistCubitState>()));
    expect(shown.last, ["Milk", "New item"]);
  });

  test("Leaving the search keeps the item that was just added", () async {
    await cubit.search("New item");
    final result = (cubit.state as SearchShoppinglistCubitState).result;
    final added = cubit.add(result.last);

    // Before the change is sent or saved
    expect(cubit.state, isNot(isA<SearchShoppinglistCubitState>()));
    expect(names(cubit.state), ["Milk", "New item"]);
    await added;
  });

  test("Several new items can be added while offline", () async {
    await searchAndAdd("New item");
    await searchAndAdd("Other item");

    expect(shown, everyElement(contains("Milk")));
    expect(shown.last, ["Milk", "New item", "Other item"]);

    await cubit.search("Other item");
    expect(
      (cubit.state as SearchShoppinglistCubitState).result.map((e) => e.name),
      ["Other item"],
    );
  });

  test("Changing the cached lists does not change the shown ones", () async {
    final before = cubit.state;
    final lists = await MemStorage.getInstance().readShoppingLists(household);
    lists!.first.items.clear();

    expect(names(before), ["Milk"]);
    expect(await cachedNames(), ["Milk"]);
  });

  test("Adding the same new item twice does not duplicate it", () async {
    const item = ItemWithDescription(name: "New item");
    await cubit.add(item);
    await cubit.add(item);
    await pumpEventQueue();

    expect(names(cubit.state), ["Milk", "New item"]);
    expect(await cachedNames(), ["Milk", "New item"]);
  });
}
