import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/services/transaction_handler.dart';
import 'package:kitchenowl/services/transactions/item.dart';
import 'package:kitchenowl/services/transactions/shoppinglist.dart';

class ItemEditCubit<T extends Item> extends Cubit<ItemEditState> {
  final Household? household;
  final T _item;
  final TransactionHandler _transactionHandler;
  final ShoppingList? shoppingList;

  T get item {
    if (_item is ItemWithDescription) {
      return (((_item as ItemWithDescription).copyWith(
        description: state.description,
        category: Nullable(state.category),
        icon: Nullable(state.icon),
        customIcon: Nullable(state.customIcon),
        name: state.name,
      )) as T);
    }

    return _item.copyWith(
      category: Nullable(state.category),
      icon: Nullable(state.icon),
      customIcon: Nullable(state.customIcon),
      name: state.name,
    ) as T;
  }

  ItemEditCubit({
    required T item,
    required this.household,
    this.shoppingList,
    TransactionHandler? transactionHandler,
  })  : _item = item,
        _transactionHandler =
            transactionHandler ?? TransactionHandler.getInstance(),
        super(ItemEditState(
          description: (item is ItemWithDescription) ? item.description : '',
          icon: item.icon,
          customIcon: item.customIcon,
          name: item.name,
          category: item.category,
        )) {
    refresh();
  }

  Future<void> refresh() async {
    if (_item.id != null) {
      final recipes =
          (await _transactionHandler.runTransaction(TransactionItemGetRecipes(
        household: household,
        item: _item,
      )))
            ..sort(((a, b) {
              if (a.isPlanned == b.isPlanned) {
                return 0;
              } else if (b.isPlanned) {
                return 1;
              } else {
                return -1;
              }
            }));
      emit(state.copyWith(recipes: recipes));
    }
  }

  Future<void> saveItem() async {
    if (shoppingList != null && state.hasChangedDescription(_item)) {
      await _transactionHandler
          .runTransaction(TransactionShoppingListUpdateItem(
        household: household!,
        shoppinglist: shoppingList!,
        item: _item,
        description: state.description,
      ));
    }
    if (state.hasChangedItem(_item)) {
      if (item.id != null) {
        await _transactionHandler.runTransaction(TransactionItemUpdate(
          item: item,
          updateCustomIcon: state.iconSelected,
        ));
      } else if (household != null) {
        await _transactionHandler.runTransaction(TransactionItemAdd(
          household: household!,
          item: item,
        ));
      }
    }
  }

  Future<bool> deleteItem() async {
    if (_item.id != null) {
      return ApiService.getInstance().deleteItem(_item);
    }

    return false;
  }

  Future<bool> mergeItem(Item other) async {
    if (_item.id != null &&
        other.id != null &&
        await ApiService.getInstance().mergeItems(_item, other)) {
      emit(state.copyWith(hasMerged: true));
      return true;
    }

    return false;
  }

  void setName(String name) {
    emit(state.copyWith(name: name));
  }

  void setDescription(String desc) {
    emit(state.copyWith(description: desc));
  }

  void setCategory(Category? category) {
    emit(state.copyWith(
      category: Nullable(category),
    ));
  }

  void setIcon(ItemIconChoice choice) {
    emit(state.copyWith(
      icon: Nullable(choice.icon),
      customIcon: Nullable(choice.customIcon),
      iconSelected: true,
    ));
  }
}

class ItemEditState extends Equatable {
  final String name;
  final String description;
  final String? icon;
  final HouseholdItemIcon? customIcon;
  final bool iconSelected;
  final List<Recipe> recipes;
  final Category? category;
  final bool hasMerged;

  const ItemEditState({
    this.name = "",
    this.description = "",
    this.icon,
    this.customIcon,
    this.iconSelected = false,
    this.recipes = const [],
    this.category,
    this.hasMerged = false,
  });

  ItemEditState copyWith({
    String? name,
    String? description,
    Nullable<String>? icon,
    Nullable<HouseholdItemIcon>? customIcon,
    bool? iconSelected,
    List<Recipe>? recipes,
    Nullable<Category>? category,
    bool? hasMerged,
  }) =>
      ItemEditState(
        name: name ?? this.name,
        description: description ?? this.description,
        icon: (icon ?? Nullable(this.icon)).value,
        customIcon: (customIcon ?? Nullable(this.customIcon)).value,
        iconSelected: iconSelected ?? this.iconSelected,
        recipes: recipes ?? this.recipes,
        category: (category ?? Nullable(this.category)).value,
        hasMerged: hasMerged ?? this.hasMerged,
      );

  @override
  List<Object?> get props => [
        name,
        description,
        icon,
        customIcon,
        iconSelected,
        recipes,
        category,
        hasMerged
      ];

  bool hasChanged(Item comparedTo) =>
      hasChangedItem(comparedTo) || hasChangedDescription(comparedTo);

  bool hasChangedItem(Item comparedTo) =>
      comparedTo.category != category ||
      iconSelected ||
      comparedTo.name != name ||
      hasMerged;

  bool hasChangedDescription(Item comparedTo) {
    return comparedTo is ItemWithDescription &&
        (comparedTo).description != description;
  }
}
