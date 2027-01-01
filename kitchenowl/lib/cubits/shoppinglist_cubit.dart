import 'dart:async';

import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/enums/shoppinglist_sorting.dart';
import 'package:kitchenowl/helpers/item_name.dart';
import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/services/location_service.dart';
import 'package:kitchenowl/services/storage/storage.dart';
import 'package:kitchenowl/services/transactions/category.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';
import 'package:kitchenowl/services/transaction_handler.dart';

class ShoppinglistCubit extends Cubit<ShoppinglistCubitState> {
  final Household household;
  final TransactionHandler _transactionHandler;
  final DateTime Function() _now;
  final bool _listenToServices;
  final Map<int, DateTime> _selectedItemTimestamps = {};
  Future<void>? _refreshThread;
  String? _refreshCurrentQuery;
  Timer? _periodicRefreshTimer;
  Connection? _lastConnectionState;

  String get query => (state is SearchShoppinglistCubitState)
      ? (state as SearchShoppinglistCubitState).query
      : "";

  ShoppinglistCubit(this.household, {DateTime Function()? now})
      : _transactionHandler = TransactionHandler.getInstance(),
        _now = now ?? DateTime.now,
        _listenToServices = true,
        super(const LoadingShoppinglistCubitState()) {
    PreferenceStorage.getInstance().readInt(key: 'itemSorting').then((i) {
      if (i != null && state.sorting.index != i) {
        setSorting(
          ShoppinglistSorting.values[i % ShoppinglistSorting.values.length],
          false,
        );
      }
    });
    _initialLoad();
    refresh();
    ApiService.getInstance().onShoppinglistAdd(onShoppinglistAdd);
    ApiService.getInstance().onShoppinglistUpdate(onShoppinglistUpdate);
    ApiService.getInstance().onShoppinglistDelete(onShoppinglistDelete);
    ApiService.getInstance().onShoppinglistItemAdd(onShoppinglistItemAdd);
    ApiService.getInstance().onShoppinglistItemRemove(onShoppinglistItemRemove);
    LocationService.requestedShoppingList
        .addListener(_handleRequestedShoppingList);

    // Refresh data when connection state transitions to authenticated
    _lastConnectionState = ApiService.getInstance().connectionStatus;
    ApiService.getInstance().addListener(_onConnectionChange);

    // Periodic refresh as fallback for missed WebSocket events
    _periodicRefreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (ApiService.getInstance().isAuthenticated()) {
          refresh();
        }
      },
    );
  }

  ShoppinglistCubit.forTesting(
    TransactionHandler transactionHandler,
    this.household,
    ShoppinglistCubitState initialState, {
    DateTime Function()? now,
  })  : _transactionHandler = transactionHandler,
        _now = now ?? DateTime.now,
        _listenToServices = false,
        super(initialState);

  void _onConnectionChange() {
    final current = ApiService.getInstance().connectionStatus;
    if (current == Connection.authenticated &&
        _lastConnectionState != Connection.authenticated) {
      refresh();
    }
    _lastConnectionState = current;
  }

  @override
  Future<void> close() async {
    _periodicRefreshTimer?.cancel();
    if (_listenToServices) {
      ApiService.getInstance().removeListener(_onConnectionChange);
      ApiService.getInstance().offShoppinglistAdd(onShoppinglistAdd);
      ApiService.getInstance().offShoppinglistUpdate(onShoppinglistUpdate);
      ApiService.getInstance().offShoppinglistDelete(onShoppinglistDelete);
      ApiService.getInstance().offShoppinglistItemAdd(onShoppinglistItemAdd);
      ApiService.getInstance()
          .offShoppinglistItemRemove(onShoppinglistItemRemove);
      LocationService.requestedShoppingList
          .removeListener(_handleRequestedShoppingList);
    }
    super.close();
  }

  void _handleRequestedShoppingList() {
    final request = LocationService.requestedShoppingList.value;
    if (request == null || request.householdId != household.id) return;
    final shoppingList = state.shoppinglists[request.shoppingListId];
    // Not loaded yet, will be handled after the next load
    if (shoppingList == null) return;
    LocationService.requestedShoppingList.value = null;
    setShoppingList(shoppingList);
  }

  void onShoppinglistAdd(dynamic data) {
    refresh();
  }

  void onShoppinglistUpdate(dynamic data) {
    refresh();
  }

  void onShoppinglistDelete(dynamic data) {
    refresh();
  }

  void onShoppinglistItemAdd(dynamic data) {
    final item = ShoppinglistItem.fromJson(data["item"]);
    TransactionHandler.getInstance().runTransaction(
      TransactionShoppingListAddItem(
        household: household,
        shoppinglist: ShoppingList.fromJson(data["shoppinglist"]),
        item: item,
      ),
      forceOffline: true,
      saveTransaction: false,
    );
    addLocally(
      ShoppinglistItem.fromJson(data["item"]),
      data["shoppinglist"]["id"],
    );
  }

  void onShoppinglistItemRemove(dynamic data) {
    final item = ShoppinglistItem.fromJson(data["item"]);
    TransactionHandler.getInstance().runTransaction(
      TransactionShoppingListRemoveItem(
        household: household,
        shoppinglist: ShoppingList.fromJson(data["shoppinglist"]),
        item: item,
      ),
      forceOffline: true,
      saveTransaction: false,
    );
    removeLocally(item, data["shoppinglist"]["id"]);
  }

  Future<void> search(String query) => refresh(query: query);

  Future<void> add(Item item) async {
    final _state = state;
    addLocally(ShoppinglistItem.fromItem(item: item));
    if (_state is SearchShoppinglistCubitState) {
      emit(_state.toStateWithoutSearch());
    }
    if (_state.selectedShoppinglist == null) return;
    await TransactionHandler.getInstance()
        .runTransaction(TransactionShoppingListAddItem(
      household: household,
      shoppinglist: _state.selectedShoppinglist!,
      item: item,
    ));
    await refresh();
  }

  void addLocally(ShoppinglistItem item, [int? shoppinglistId]) {
    final _state = state;
    shoppinglistId ??= _state.selectedShoppinglist?.id;
    if (shoppinglistId == null) return;
    final shoppinglist = _state.shoppinglists[shoppinglistId];
    if (shoppinglist == null) return;

    final l = List.of(shoppinglist.items);
    l.removeWhere((e) => e.id == item.id || e.name == item.name);
    l.add(item);
    ShoppinglistSorting.sortShoppinglistItems(l, state.sorting);
    final recent = List.of(shoppinglist.recentItems);
    recent.removeWhere((e) => e.name == item.name);
    if (_state is SearchShoppinglistCubitState) {
      final result = List.of(_state.result);
      final index = result.indexWhere((e) => e.id == item.id);
      if (index >= 0) {
        result.removeAt(index);
        result.insert(
          index,
          item,
        );
      }
      emit(_state.copyWith(
        shoppinglists: _replaceAndUpdateShoppingLists(_state.shoppinglists,
            shoppinglist.copyWith(items: l, recentItems: recent)),
        result: result,
      ));
    } else {
      emit(state.copyWith(
        shoppinglists: _replaceAndUpdateShoppingLists(_state.shoppinglists,
            shoppinglist.copyWith(items: l, recentItems: recent)),
      ));
    }
  }

  Future<void> remove(ShoppinglistItem item) async {
    final _state = state;
    removeLocally(item);
    if (!await TransactionHandler.getInstance()
        .runTransaction(TransactionShoppingListRemoveItem(
      household: household,
      shoppinglist: _state.selectedShoppinglist!,
      item: item,
    ))) {
      await refresh();
    }
  }

  void removeLocally(ShoppinglistItem item, [int? shoppinglistId]) {
    final _state = state;
    shoppinglistId ??= _state.selectedShoppinglist?.id;
    if (shoppinglistId == null) return;
    final shoppinglist = _state.shoppinglists[shoppinglistId];
    if (shoppinglist == null) return;

    final l = List.of(shoppinglist.items);
    l.removeWhere((e) => e.name == item.name);
    final recent = List.of(shoppinglist.recentItems);
    recent.removeWhere((e) => e.name == item.name);
    recent.insert(0, ItemWithDescription.fromItem(item: item));
    if (_state is SearchShoppinglistCubitState) {
      final result = List.of(_state.result);
      final index = result.indexOf(item);
      if (index >= 0) {
        result.removeAt(index);
        result.insert(
          index,
          ItemWithDescription.fromItem(
            item: item,
            description: item.description,
          ),
        );
      }
      emit(_state.copyWith(
          shoppinglists: _replaceAndUpdateShoppingLists(_state.shoppinglists,
              shoppinglist.copyWith(items: l, recentItems: recent)),
          result: result));
    } else {
      emit(state.copyWith(
        shoppinglists: _replaceAndUpdateShoppingLists(_state.shoppinglists,
            shoppinglist.copyWith(items: l, recentItems: recent)),
      ));
    }
  }

  void selectItem(ShoppinglistItem item) {
    final l = List.of(state.selectedListItems);
    if (l.contains(item)) {
      l.remove(item);
      if (item.id != null) {
        _selectedItemTimestamps.remove(item.id);
      }
    } else {
      l.insert(0, item);
      if (item.id != null) {
        _selectedItemTimestamps[item.id!] = _now();
      }
    }
    emit(state.copyWith(selectedListItems: l));
  }

  Future<void> confirmRemove() async {
    final _state = state;
    if (_state.selectedShoppinglist == null ||
        _state.selectedListItems.isEmpty) {
      return;
    }
    final itemTimestamps = <int, DateTime>{};
    for (final item in _state.selectedListItems) {
      final id = item.id;
      final tappedAt = id != null ? _selectedItemTimestamps[id] : null;
      if (id != null && tappedAt != null) {
        itemTimestamps[id] = tappedAt;
      }
    }
    _selectedItemTimestamps.clear();

    final selectedItems = _state.selectedListItems.sorted((a, b) {
      final aTime = a.id != null ? itemTimestamps[a.id!] : null;
      final bTime = b.id != null ? itemTimestamps[b.id!] : null;
      if (aTime != null && bTime != null) {
        final cmp = aTime.compareTo(bTime);
        if (cmp != 0) return cmp;
      } else if (aTime != null) {
        return -1;
      } else if (bTime != null) {
        return 1;
      }
      return a.id?.compareTo(b.id ?? 0) ?? -1;
    });
    final l = List.of(_state.selectedShoppinglist!.items);
    l.removeWhere(selectedItems.contains);
    final recent = List.of(_state.selectedShoppinglist!.recentItems);
    recent.insertAll(
      0,
      selectedItems.map((e) => ItemWithDescription.fromItem(item: e)),
    );

    if (_state is SearchShoppinglistCubitState) {
      final result = List.of(_state.result);
      for (final item in selectedItems) {
        final index = result.indexOf(item);
        if (index >= 0) {
          result.removeAt(index);
          result.insert(
            index,
            ItemWithDescription.fromItem(item: item),
          );
        }
      }
      emit(_state.copyWith(
        shoppinglists: _replaceAndUpdateShoppingLists(
            _state.shoppinglists,
            _state.selectedShoppinglist!
                .copyWith(items: l, recentItems: recent)),
        result: result,
        selectedListItems: [],
      ));
    } else {
      emit(_state.copyWith(
          shoppinglists: _replaceAndUpdateShoppingLists(
              _state.shoppinglists,
              _state.selectedShoppinglist!
                  .copyWith(items: l, recentItems: recent)),
          selectedListItems: []));
    }
    if (!await _transactionHandler
        .runTransaction(TransactionShoppingListRemoveItems(
      household: household,
      shoppinglist: _state.selectedShoppinglist!,
      items: selectedItems,
      itemTimestamps: itemTimestamps,
    ))) {
      await refresh();
    }
  }

  void incrementSorting() {
    setSorting(ShoppinglistSorting
        .values[(state.sorting.index + 1) % ShoppinglistSorting.values.length]);
  }

  void setSorting(ShoppinglistSorting sorting, [bool savePreference = true]) {
    if (state is! SearchShoppinglistCubitState &&
        state.selectedShoppinglist != null &&
        state.selectedShoppinglist?.items != const []) {
      state.shoppinglists.forEach((_, l) =>
          ShoppinglistSorting.sortShoppinglistItems(l.items, sorting));
    }
    if (savePreference) {
      PreferenceStorage.getInstance()
          .writeInt(key: 'itemSorting', value: sorting.index);
    }
    emit(state.copyWith(sorting: sorting));
  }

  void setShoppingList(ShoppingList shoppingList) {
    if (shoppingList.id != null) {
      PreferenceStorage.getInstance().writeInt(
        key: 'selectedShoppinglist',
        value: shoppingList.id!,
      );
    }
    if (shoppingList.id != state.selectedShoppinglistId) {
      _selectedItemTimestamps.clear();
    }
    emit(state.copyWith(
      selectedListItems:
          shoppingList.id != state.selectedShoppinglistId ? [] : null,
      selectedShoppinglistId: shoppingList.id,
    ));
  }

  Future<void> refresh({String? query}) {
    final state = this.state;
    if (state is SearchShoppinglistCubitState) {
      query = query ?? state.query;
    }
    if (_refreshThread != null && query != _refreshCurrentQuery) {
      _refreshCurrentQuery = query;
      _refreshThread = _refresh(query);
    }
    if (_refreshThread == null) {
      _refreshCurrentQuery = query;
      _refreshThread = _refresh(query);
    }

    return _refreshThread!;
  }

  Future<Map<int, ShoppingList>> fetchShoppingLists(
      [bool forceOffline = false]) async {
    final shoppingLists = await TransactionHandler.getInstance()
        .runTransaction(
          TransactionShoppingListGet(household: household),
          forceOffline: forceOffline,
        )
        .then((lists) => Map.fromEntries(lists
            .map((e) => e.id != null ? MapEntry(e.id!, e) : null)
            .nonNulls));

    shoppingLists.forEach((_, l) =>
        ShoppinglistSorting.sortShoppinglistItems(l.items, state.sorting));
    if (!forceOffline && shoppingLists.isNotEmpty) {
      LocationService.syncGeofences(household, shoppingLists.values);
    }

    return shoppingLists;
  }

  Future<List<Category>> fetchCategories([bool forceOffline = false]) {
    return TransactionHandler.getInstance().runTransaction(
      TransactionCategoriesGet(household: household),
      forceOffline: forceOffline,
    );
  }

  Future<void> _initialLoad() async {
    final shoppingLists = await fetchShoppingLists(true);

    ShoppingList? shoppingList = state.selectedShoppinglist;
    if (await PreferenceStorage.getInstance()
            .readBool(key: "restoreLastShoppingList") ??
        false) {
      int? id = await PreferenceStorage.getInstance()
          .readInt(key: "selectedShoppinglist");
      if (id != null) {
        shoppingList ??=
            shoppingLists.values.firstWhereOrNull((s) => s.id == id);
      }
    }
    shoppingList ??= shoppingLists.values.firstOrNull;

    if (shoppingList == null) return;

    Future<List<Category>> categories = fetchCategories(true);

    final retainedSelected = state.selectedListItems
        .map((e) =>
            shoppingList!.items.firstWhereOrNull((item) => item.id == e.id))
        .nonNulls
        .toList();
    final retainedIds = retainedSelected.map((e) => e.id).nonNulls.toSet();
    _selectedItemTimestamps.removeWhere((id, _) => !retainedIds.contains(id));

    final resState = LoadingShoppinglistCubitState(
      shoppinglists: shoppingLists,
      selectedShoppinglistId: shoppingList.id,
      categories: await categories,
      sorting: state.sorting,
      selectedListItems: retainedSelected,
    );

    if (state is LoadingShoppinglistCubitState) {
      emit(resState);
      _handleRequestedShoppingList();
    }
  }

  Future<void> _refresh([String? query]) async {
    // Get required information
    late ShoppinglistCubitState resState;
    if (state.selectedShoppinglistId == null ||
        (state.selectedShoppinglist?.items.isEmpty ?? true) &&
            (state.selectedShoppinglist?.recentItems.isEmpty ?? true) &&
            (query == null || query.isEmpty)) {
      emit(LoadingShoppinglistCubitState(
        selectedShoppinglistId: state.selectedShoppinglistId,
        shoppinglists: state.shoppinglists,
        sorting: state.sorting,
        categories: state.categories,
        selectedListItems: state.selectedListItems,
      ));
    }

    final shoppingLists = await fetchShoppingLists();

    int? selectedShoppinglistId = state.selectedShoppinglistId;
    if (selectedShoppinglistId != null &&
        !shoppingLists.containsKey(selectedShoppinglistId)) {
      selectedShoppinglistId = null;
    }
    selectedShoppinglistId ??= shoppingLists.values.firstOrNull?.id;

    if (selectedShoppinglistId == null) return;

    final shoppinglist = shoppingLists[selectedShoppinglistId];

    Future<List<Category>> categories = fetchCategories();

    if (query != null && query.isNotEmpty) {
      // Split query into name and description
      final splitIndex = query.indexOf(',');
      String queryName = query.trim();
      String? queryDescription;
      if (splitIndex >= 0) {
        queryName = query.substring(0, splitIndex).trim();
        queryDescription = query.substring(splitIndex + 1).trim();
      }

      Future<List<Item>> searchItems = TransactionHandler.getInstance()
          .runTransaction(
            TransactionShoppingListSearchItem(
              household: household,
              query: queryName,
            ),
          )
          .then((items) => items
              .map((e) => ItemWithDescription.fromItem(
                    item: e,
                    description: queryDescription,
                  ))
              .toList());

      List<Item> loadedItems = await searchItems;

      _mergeShoppinglistItems(loadedItems, shoppinglist?.items);
      if (loadedItems.isEmpty ||
          !loadedItems.any((e) =>
              normalizeItemName(e.name) == normalizeItemName(queryName))) {
        loadedItems.add(ItemWithDescription(
          name: queryName,
          description: queryDescription ?? '',
        ));
      }
      final retainedSelected = state.selectedListItems
          .map((e) =>
              shoppinglist?.items.firstWhereOrNull((item) => item.id == e.id))
          .nonNulls
          .toList();
      final retainedIds = retainedSelected.map((e) => e.id).nonNulls.toSet();
      _selectedItemTimestamps.removeWhere((id, _) => !retainedIds.contains(id));
      resState = SearchShoppinglistCubitState(
        shoppinglists: shoppingLists,
        selectedShoppinglistId: selectedShoppinglistId,
        result: loadedItems,
        query: query,
        categories: await categories,
        sorting: state.sorting,
        selectedListItems: retainedSelected,
      );
    } else {
      final retainedSelected = state.selectedListItems
          .map((e) =>
              shoppinglist?.items.firstWhereOrNull((item) => item.id == e.id))
          .nonNulls
          .toList();
      final retainedIds = retainedSelected.map((e) => e.id).nonNulls.toSet();
      _selectedItemTimestamps.removeWhere((id, _) => !retainedIds.contains(id));
      resState = ShoppinglistCubitState(
        shoppinglists: shoppingLists,
        selectedShoppinglistId: selectedShoppinglistId,
        categories: await categories,
        sorting: state.sorting,
        selectedListItems: retainedSelected,
      );
    }
    if (query == _refreshCurrentQuery) {
      emit(resState);
      _refreshThread = null;
      _handleRequestedShoppingList();
    }
  }

  void _mergeShoppinglistItems(
    List<Item> items,
    List<ShoppinglistItem>? shoppinglist,
  ) {
    if (shoppinglist == null || shoppinglist.isEmpty) return;
    for (int i = 0; i < items.length; i++) {
      final shoppinglistItem =
          shoppinglist.firstWhereOrNull((e) => e.id == items[i].id);
      if (shoppinglistItem != null) {
        items.removeAt(i);
        items.insert(i, shoppinglistItem);
      }
    }
  }

  Map<int, ShoppingList> _replaceAndUpdateShoppingLists(
      Map<int, ShoppingList> shoppinglists, ShoppingList shoppingList) {
    if (shoppingList.id == null) return shoppinglists;

    final res = Map.of(shoppinglists);
    res[shoppingList.id!] = shoppingList;
    return res;
  }
}

class ShoppinglistCubitState extends Equatable {
  final Map<int, ShoppingList> shoppinglists;
  final int? selectedShoppinglistId;
  final List<Category> categories;
  final ShoppinglistSorting sorting;
  final List<ShoppinglistItem> selectedListItems;
  final ShoppingList? _selectedShoppinglist;

  const ShoppinglistCubitState._({
    this.shoppinglists = const {},
    this.categories = const [],
    this.sorting = ShoppinglistSorting.alphabetical,
    this.selectedListItems = const [],
    this.selectedShoppinglistId = null,
  }) : this._selectedShoppinglist = null;

  ShoppinglistCubitState({
    this.shoppinglists = const {},
    required this.selectedShoppinglistId,
    this.categories = const [],
    this.sorting = ShoppinglistSorting.alphabetical,
    this.selectedListItems = const [],
  }) : _selectedShoppinglist = shoppinglists[selectedShoppinglistId];

  ShoppingList? get selectedShoppinglist => _selectedShoppinglist;

  ShoppinglistCubitState copyWith({
    Map<int, ShoppingList>? shoppinglists,
    int? selectedShoppinglistId,
    List<Category>? categories,
    ShoppinglistSorting? sorting,
    List<ShoppinglistItem>? selectedListItems,
  }) =>
      ShoppinglistCubitState(
        shoppinglists: shoppinglists ?? this.shoppinglists,
        selectedShoppinglistId:
            selectedShoppinglistId ?? this.selectedShoppinglistId,
        categories: categories ?? this.categories,
        sorting: sorting ?? this.sorting,
        selectedListItems: selectedListItems ?? this.selectedListItems,
      );

  @override
  List<Object?> get props => [
        shoppinglists,
        selectedShoppinglistId,
        categories,
        sorting,
        selectedListItems,
      ];
}

class LoadingShoppinglistCubitState extends ShoppinglistCubitState {
  const LoadingShoppinglistCubitState({
    super.sorting,
    super.selectedShoppinglistId,
    super.shoppinglists,
    super.categories,
    super.selectedListItems,
  }) : super._();

  @override
  ShoppinglistCubitState copyWith({
    Map<int, ShoppingList>? shoppinglists,
    int? selectedShoppinglistId,
    List<ShoppinglistItem>? listItems,
    List<ItemWithDescription>? recentItems,
    List<Category>? categories,
    ShoppinglistSorting? sorting,
    List<ShoppinglistItem>? selectedListItems,
  }) =>
      LoadingShoppinglistCubitState(
        sorting: sorting ?? this.sorting,
        shoppinglists: shoppinglists ?? this.shoppinglists,
        selectedShoppinglistId:
            selectedShoppinglistId ?? this.selectedShoppinglistId,
        categories: categories ?? this.categories,
        selectedListItems: selectedListItems ?? this.selectedListItems,
      );
}

class SearchShoppinglistCubitState extends ShoppinglistCubitState {
  final String query;
  final List<Item> result;

  SearchShoppinglistCubitState({
    super.shoppinglists = const {},
    required super.selectedShoppinglistId,
    super.categories = const [],
    super.sorting = ShoppinglistSorting.alphabetical,
    this.query = "",
    this.result = const [],
    super.selectedListItems,
  });

  @override
  ShoppinglistCubitState copyWith({
    Map<int, ShoppingList>? shoppinglists,
    int? selectedShoppinglistId,
    List<Category>? categories,
    ShoppinglistSorting? sorting,
    List<Item>? result,
    List<ShoppinglistItem>? selectedListItems,
  }) =>
      SearchShoppinglistCubitState(
        shoppinglists: shoppinglists ?? this.shoppinglists,
        selectedShoppinglistId:
            selectedShoppinglistId ?? this.selectedShoppinglistId,
        sorting: sorting ?? this.sorting,
        categories: categories ?? this.categories,
        query: query,
        result: result ?? this.result,
        selectedListItems: selectedListItems ?? this.selectedListItems,
      );

  ShoppinglistCubitState toStateWithoutSearch() => ShoppinglistCubitState(
        shoppinglists: shoppinglists,
        selectedShoppinglistId:
            selectedShoppinglistId ?? this.selectedShoppinglistId,
        sorting: sorting,
        categories: categories,
        selectedListItems: selectedListItems,
      );

  @override
  List<Object?> get props => super.props + [result, query];
}
