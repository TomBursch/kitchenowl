import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/recipe_list_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/widgets/index_bar.dart';
import 'package:kitchenowl/widgets/choice_scroll.dart';
import 'package:kitchenowl/widgets/recipe_card.dart';
import 'package:kitchenowl/widgets/recipe_item.dart';

class RecipeListPage extends StatefulWidget {
  const RecipeListPage({super.key});

  @override
  _RecipeListPageState createState() => _RecipeListPageState();
}

class _RecipeListPageState extends State<RecipeListPage> {
  final TextEditingController searchController = TextEditingController();
  late final IndexScrollController scrollController;
  final headerKey = GlobalKey();

  double getRowHeight() {
    if (!mounted) return 1;
    if (BlocProvider.of<RecipeListCubit>(context).state.listView) return 56;
    return ((headerKey.currentContext!.size!.width - 16 - 32) / getRowCount()) /
        0.67;
  }

  double getHeaderHeight() {
    return headerKey.currentContext!.size!.height;
  }

  int getRowCount() {
    if (!mounted) return 1;
    if (BlocProvider.of<RecipeListCubit>(context).state.listView) return 1;
    // header width - list padding
    return ((headerKey.currentContext!.size!.width - 16 - 32) / 328).ceil();
  }

  @override
  void initState() {
    super.initState();
    searchController.text = BlocProvider.of<RecipeListCubit>(context).query;
    scrollController = IndexScrollController(
      getRowHeight: getRowHeight,
      getHeaderHeight: getHeaderHeight,
      getItemRowCount: getRowCount,
    );
    // Attach the infinite-scroll trigger to the same controller used by
    // CustomScrollView so the IndexBar and pagination share one controller.
    scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!mounted) return;
    if (!scrollController.hasClients) return;
    final cubit = BlocProvider.of<RecipeListCubit>(context);
    final maxScroll = scrollController.position.maxScrollExtent;
    final current = scrollController.offset;
    if (maxScroll - current < 400) {
      cubit.loadMore();
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = BlocProvider.of<RecipeListCubit>(context);

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          SizedBox(
            height: 70,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: BlocListener<RecipeListCubit, RecipeListState>(
                bloc: cubit,
                listener: (context, state) {
                  if (state is! SearchRecipeListState) {
                    if (searchController.text.isNotEmpty) {
                      searchController.clear();
                    }
                  }
                },
                child: SearchTextField(
                  controller: searchController,
                  clearOnSubmit: false,
                  onSearch: (s) => cubit.search(s),
                  textInputAction: TextInputAction.search,
                  suffix: !App.isOffline
                      ? IconButton(
                          onPressed: () => context.go(
                            "/household/${cubit.household.id}/recipes/discover",
                            extra: cubit.household,
                          ),
                          tooltip: AppLocalizations.of(context)!.discover,
                          icon: const Icon(
                            Icons.auto_awesome_rounded,
                            color: Colors.grey,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
          Expanded(
            child: BlocBuilder<RecipeListCubit, RecipeListState>(
              bloc: cubit,
              builder: (context, state) {
                Widget header = Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: TrailingIconTextButton(
                    onPressed: cubit.toggleView,
                    text: state.listView
                        ? AppLocalizations.of(context)!.sortingAlphabetical
                        : AppLocalizations.of(context)!.grid,
                    icon: Icon(state.listView
                        ? Icons.view_agenda_rounded
                        : Icons.grid_view_rounded),
                  ),
                );
                if (state is! ListRecipeListState ||
                    state.tags.isEmpty ||
                    state is SearchRecipeListState) {
                  header = Align(
                    key: headerKey,
                    alignment: Alignment.topRight,
                    child: header,
                  );
                } else {
                  header = Align(
                    key: headerKey,
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: LeftRightWrap(
                        crossAxisSpacing: 6,
                        left: ChoiceScroll(
                            children: state.tags
                                .sorted((a, b) =>
                                    (state is FilteredListRecipeListState)
                                        ? (state.selectedTags.contains(a)
                                                ? 0
                                                : 1)
                                            .compareTo(
                                                state.selectedTags.contains(b)
                                                    ? 0
                                                    : 1)
                                        : 0)
                                .map((tag) {
                          return Padding(
                            key: ValueKey(tag.id),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FilterChip(
                              label: Text(
                                tag.name,
                                style: TextStyle(
                                  color: (state
                                              is FilteredListRecipeListState) &&
                                          state.selectedTags.contains(tag)
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : null,
                                ),
                              ),
                              selected:
                                  (state is FilteredListRecipeListState) &&
                                      state.selectedTags.contains(tag),
                              selectedColor:
                                  Theme.of(context).colorScheme.secondary,
                              onSelected: (bool selected) =>
                                  cubit.tagSelected(tag, selected),
                            ),
                          );
                        }).toList()),
                        right: header,
                      ),
                    ),
                  );
                }

                // Error state
                if (state is ErrorRecipeListState) {
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Align(
                        key: headerKey,
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: TrailingIconTextButton(
                            onPressed: cubit.toggleView,
                            text: state.listView
                                ? AppLocalizations.of(context)!
                                    .sortingAlphabetical
                                : AppLocalizations.of(context)!.grid,
                            icon: Icon(state.listView
                                ? Icons.view_agenda_rounded
                                : Icons.grid_view_rounded),
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Icon(Icons.cloud_off_rounded, size: 48),
                      const SizedBox(height: 16),
                      Text(AppLocalizations.of(context)!.recipeLoadError),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: cubit.refresh,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(AppLocalizations.of(context)!.refresh),
                      ),
                      const Spacer(),
                    ],
                  );
                }

                if (state is! ListRecipeListState) {
                  return Column(
                    children: [
                      header,
                      const Padding(
                        padding: EdgeInsets.only(left: 28, right: 12),
                        child: ShimmerCard(
                            trailing: Icon(Icons.arrow_right_rounded)),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(left: 28, right: 12),
                        child: ShimmerCard(
                            trailing: Icon(Icons.arrow_right_rounded)),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(left: 28, right: 12),
                        child: ShimmerCard(
                            trailing: Icon(Icons.arrow_right_rounded)),
                      ),
                    ],
                  );
                }
                final recipes = state.recipes;

                if (recipes.isEmpty) {
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      header,
                      const Spacer(),
                      const Icon(Icons.no_food_rounded),
                      const SizedBox(height: 16),
                      Text(state is SearchRecipeListState ||
                              state is FilteredListRecipeListState
                          ? AppLocalizations.of(context)!.recipeEmptySearch
                          : AppLocalizations.of(context)!.recipeEmpty),
                      const Spacer(),
                    ],
                  );
                }

                return RefreshIndicator(
                  onRefresh: cubit.refresh,
                  child: Stack(
                    children: [
                      CustomScrollView(
                        controller: scrollController,
                        slivers: [
                          SliverToBoxAdapter(child: header),
                          SliverPadding(
                            padding: EdgeInsets.only(
                                left: state is SearchRecipeListState ? 16 : 32,
                                right: 16),
                            sliver: state.listView
                                ? SliverList(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, i) => RecipeItemWidget(
                                        recipe: recipes[i],
                                        onUpdated: cubit.refresh,
                                      ),
                                      childCount: recipes.length,
                                    ),
                                  )
                                : SliverGrid.builder(
                                    itemCount: recipes.length,
                                    gridDelegate:
                                        const SliverGridDelegateWithMaxCrossAxisExtent(
                                      maxCrossAxisExtent: 328,
                                      childAspectRatio: 0.67,
                                    ),
                                    itemBuilder: (context, i) => RecipeCard(
                                      key: Key(recipes[i].name),
                                      recipe: recipes[i],
                                      onUpdated: cubit.refresh,
                                    ),
                                  ),
                          ),
                          if (state.isLoadingMore)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(
                                    child: CircularProgressIndicator()),
                              ),
                            ),
                          const SliverSafeArea(
                            top: false,
                            sliver: SliverToBoxAdapter(
                              child: SizedBox.shrink(),
                            ),
                          ),
                        ],
                      ),
                      if (state is! SearchRecipeListState)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IndexBar(
                            controller: scrollController,
                            names: recipes.map((r) => r.name).toList(),
                            indexHintBuilder: (context, tag) {
                              final colorScheme = Theme.of(context).colorScheme;
                              return AdaptiveSurface.circular(
                                size: 50,
                                elevation: 4,
                                touch: null,
                                child: Center(
                                  child: Text(
                                    tag,
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                      color: AdaptiveSurface.useGlass(context)
                                          ? colorScheme.primary
                                          : colorScheme.onPrimary,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
