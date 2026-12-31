import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/services/api/api_service.dart';

/// Collects new categories for all items, nothing is changed until [apply]
class RecategorizeCubit extends Cubit<RecategorizeState> {
  static const _batchSize = 50; // The most the server accepts
  static const _parallelRequests = 4;

  final Household household;

  RecategorizeCubit(this.household) : super(const RecategorizeState()) {
    _load();
  }

  Future<void> _load() async {
    final api = ApiService.getInstance();
    final fItems = api.getAllItems(household);
    final fCategories = api.getCategories(household);
    final items = await fItems;
    final categories = {
      for (final e in await fCategories ?? const <Category>[]) e.id: e,
    };
    if (isClosed) return;
    if (items == null || categories.isEmpty) {
      emit(state.copyWith(isLoading: false, hasError: true));

      return;
    }

    final batches = [
      for (int i = 0; i < items.length; i += _batchSize)
        items.skip(i).take(_batchSize).toList(),
    ];
    int done = 0;
    Future<void> worker() async {
      while (batches.isNotEmpty && !isClosed) {
        final batch = batches.removeAt(0);
        final suggestions = await api.suggestCategories(household, batch);
        if (isClosed) return;
        done += batch.length;
        final changes = {
          ...state.changes,
          for (final item in batch)
            if (categories[suggestions?[item.id]] != null)
              item: categories[suggestions![item.id]]!,
        };
        emit(state.copyWith(
          progress: done / items.length,
          changes: changes,
          selected: changes.keys.toSet(),
          hasError: state.hasError || suggestions == null,
        ));
      }
    }

    await Future.wait([for (int i = 0; i < _parallelRequests; i++) worker()]);
    if (!isClosed) emit(state.copyWith(isLoading: false));
  }

  void toggle(Item item) {
    final selected = Set.of(state.selected);
    if (!selected.remove(item)) selected.add(item);
    emit(state.copyWith(selected: selected));
  }

  void toggleAll() => emit(state.copyWith(
        selected: state.selected.length == state.changes.length
            ? const {}
            : state.changes.keys.toSet(),
      ));

  Future<bool> apply() => ApiService.getInstance().setItemCategories(
        household,
        {for (final item in state.selected) item: state.changes[item]!},
      );
}

class RecategorizeState extends Equatable {
  final bool isLoading;
  final double progress;

  /// Whether some items couldn't be checked
  final bool hasError;
  final Map<Item, Category> changes;
  final Set<Item> selected;

  const RecategorizeState({
    this.isLoading = true,
    this.progress = 0,
    this.hasError = false,
    this.changes = const {},
    this.selected = const {},
  });

  RecategorizeState copyWith({
    bool? isLoading,
    double? progress,
    bool? hasError,
    Map<Item, Category>? changes,
    Set<Item>? selected,
  }) =>
      RecategorizeState(
        isLoading: isLoading ?? this.isLoading,
        progress: progress ?? this.progress,
        hasError: hasError ?? this.hasError,
        changes: changes ?? this.changes,
        selected: selected ?? this.selected,
      );

  @override
  List<Object?> get props => [isLoading, progress, hasError, changes, selected];
}
