import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fraction/fraction.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/models/recipe_scrape.dart';
import 'package:kitchenowl/services/api/api_service.dart';

class RecipeScraperCubit extends Cubit<RecipeScraperState> {
  final String url;
  final Household household;

  RecipeScraperCubit(this.household, this.url)
      : super(const RecipeScraperLoadingState()) {
    scrapeRecipe();
  }

  Future<void> scrapeRecipe() async {
    await for (final event
        in ApiService.getInstance().scrapeRecipeStream(household, url)) {
      if (isClosed) return;
      switch (event) {
        case RecipeScrapeStatusEvent(:final status):
          emit(RecipeScraperLoadingState(status: status));
        case RecipeScrapeDoneEvent(:final scrape):
          emit(RecipeScraperLoadedState.fromScrape(scrape));
        case RecipeScrapeErrorEvent(statusCode: 400):
          emit(RecipeScraperUnsupportedState());
        case RecipeScrapeErrorEvent(statusCode: 403):
          emit(RecipeScraperForbiddenState());
        case RecipeScrapeErrorEvent():
          emit(RecipeScraperErrorState());
      }
    }
  }

  void updateItem(String key, RecipeItem? item) {
    final _state = state;
    if (_state is RecipeScraperLoadedState) {
      final map = Map.of(_state.items);
      map[key] = item;
      emit(_state.copyWith(items: map));
    }
  }

  bool hasValidRecipe() {
    return state is RecipeScraperLoadedState &&
        (state as RecipeScraperLoadedState).isValid();
  }

  Recipe? getRecipe() {
    if (!hasValidRecipe()) return null;

    return (state as RecipeScraperLoadedState).getRecipe();
  }
}

abstract class RecipeScraperState extends Equatable {
  const RecipeScraperState();

  @override
  List<Object?> get props => [];
}

class RecipeScraperLoadingState extends RecipeScraperState {
  final RecipeScrapeStatus? status;

  const RecipeScraperLoadingState({this.status});

  @override
  List<Object?> get props => [status];
}

class RecipeScraperErrorState extends RecipeScraperState {}

class RecipeScraperForbiddenState extends RecipeScraperState {}

class RecipeScraperUnsupportedState extends RecipeScraperState {}

class RecipeScraperLoadedState extends RecipeScraperState {
  final Recipe recipe;
  final Map<String, RecipeItem?> items;

  const RecipeScraperLoadedState({
    required this.recipe,
    required this.items,
  });

  RecipeScraperLoadedState.fromScrape(RecipeScrape scrape)
      : recipe = scrape.recipe,
        items = scrape.items.map(
          (key, value) => MapEntry(
            key,
            value?.withFactor(
              1.toFraction(),
              addDescriptionWhenEmpty: false,
            ),
          ),
        );

  RecipeScraperLoadedState copyWith({
    Recipe? recipe,
    Map<String, RecipeItem?>? items,
  }) =>
      RecipeScraperLoadedState(
        recipe: recipe ?? this.recipe,
        items: items ?? this.items,
      );

  bool isValid() => true;

  /// The recipe with every item once. An item can be used for more than one
  /// ingredient, like butter for the dough and the topping.
  Recipe getRecipe() {
    final merged = <String, RecipeItem>{};
    for (final item in items.values.nonNulls) {
      merged.update(
        item.name.toLowerCase(),
        (other) => other.copyWith(
          description: [other.description, item.description]
              .where((description) => description.isNotEmpty)
              .join(', '),
          optional: other.optional && item.optional,
        ),
        ifAbsent: () => item,
      );
    }

    return recipe.copyWith(items: merged.values.toList());
  }

  @override
  List<Object?> get props => [recipe, items];
}
