import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fraction/fraction.dart';
import 'package:go_router/go_router.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/auth_cubit.dart';
import 'package:kitchenowl/cubits/recipe_cubit.dart';
import 'package:kitchenowl/enums/update_enum.dart';
import 'package:kitchenowl/helpers/recipe_category_groups.dart';
import 'package:kitchenowl/helpers/share.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/pages/recipe_add_update_page.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/pages/recipe_cooking_page.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/services/storage/storage.dart';
import 'package:kitchenowl/widgets/recipe_markdown_body.dart';
import 'package:kitchenowl/widgets/recipe_source_chip.dart';
import 'package:kitchenowl/widgets/report_dialog.dart';
import 'package:kitchenowl/widgets/sliver_with_pinned_footer.dart';
import 'package:kitchenowl/helpers/responsive.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:tuple/tuple.dart';

class RecipePage extends StatefulWidget {
  final Household? household;
  final Recipe recipe;
  final bool updateOnPlanningEdit;
  final int? selectedYields;
  final bool showHousehold;

  const RecipePage({
    super.key,
    required this.recipe,
    this.household,
    this.updateOnPlanningEdit = false,
    this.selectedYields,
    this.showHousehold = true,
  });

  @override
  _RecipePageState createState() => _RecipePageState();
}

class _RecipePageState extends State<RecipePage> {
  late RecipeCubit cubit;

  /// Show the ingredients in sections by category (true) or as one flat grid.
  bool groupByCategory = true;

  @override
  void initState() {
    super.initState();
    cubit = RecipeCubit(
      widget.household,
      widget.recipe,
      widget.selectedYields,
    );
  }

  @override
  void dispose() {
    cubit.close();
    super.dispose();
  }

  List<Widget> _ingredientSlivers(RecipeState state, bool optional) {
    final items = state.dynamicRecipe.items
        .where((e) => e.optional == optional)
        .toList();

    if (!groupByCategory) {
      return [
        SliverItemGridList(
          items: items,
          selected: (item) => state.selectedItems.contains(item.name),
          onPressed: Nullable(cubit.itemSelected),
          readOnlyItemPage: true,
        ),
      ];
    }

    final groups = groupItemsByCategory(items);

    return [
      for (final group in groups) ...[
        if (group.key != null || groups.length > 1)
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Text(
                group.key?.name ??
                    AppLocalizations.of(context)!.uncategorized,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        SliverItemGridList(
          items: group.value,
          selected: (item) => state.selectedItems.contains(item.name),
          onPressed: Nullable(cubit.itemSelected),
          readOnlyItemPage: true,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: cubit.state.updateState == UpdateEnum.unchanged,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) Navigator.of(context).pop(cubit.state.updateState);
      },
      child: BlocProvider.value(
        value: cubit,
        child: BlocConsumer<RecipeCubit, RecipeState>(
          bloc: cubit,
          listenWhen: (previous, current) => current is RecipeErrorState,
          listener: (context, state) {
            if (state is RecipeErrorState) {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.go("/");
              }
            }
          },
          builder: (context, state) {
            final left = <Widget>[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                sliver: SliverList(
                  delegate: SliverChildListDelegate(
                    [
                      Wrap(
                        runSpacing: 8,
                        spacing: 5,
                        children: [
                          if (state.recipe.source.isNotEmpty)
                            RecipeSourceChip(
                              source: state.recipe.source,
                            ),
                          if ((state.recipe.time) > 0)
                            Chip(
                              avatar: Icon(
                                Icons.alarm_rounded,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                              label: Text(
                                "${state.recipe.time} ${AppLocalizations.of(context)!.minutesAbbrev}",
                                style: TextStyle(
                                  color:
                                      Theme.of(context).colorScheme.onPrimary,
                                ),
                              ),
                              backgroundColor:
                                  Theme.of(context).colorScheme.primary,
                              elevation: 3,
                            ),
                          ...state.recipe.tags.map((e) => Chip(
                                key: Key(e.name),
                                label: Text(e.name),
                              )),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (state.recipe.prepTime > 0)
                        Text(
                          "${AppLocalizations.of(context)!.preparationTime}: ${state.recipe.prepTime} ${AppLocalizations.of(context)!.minutesAbbrev}",
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      if (state.recipe.cookTime > 0)
                        Text(
                          "${AppLocalizations.of(context)!.cookingTime}: ${state.recipe.cookTime} ${AppLocalizations.of(context)!.minutesAbbrev}",
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      if (state.recipe.prepTime + state.recipe.cookTime > 0)
                        const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
              if (widget.showHousehold &&
                  BlocProvider.of<AuthCubit>(context).getUser() != null &&
                  !state.isOwningHousehold &&
                  state.recipe.household != null)
                SliverList(
                  delegate: SliverChildListDelegate(
                    [
                      ListTile(
                        leading: HouseholdCircleAvatar(
                          household: state.recipe.household!,
                          radius: 16,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                state.recipe.household!.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (state.recipe.household!.verified)
                              Icon(
                                Icons.verified_rounded,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                          ],
                        ),
                        subtitle: state.recipe.household!.description != null
                            ? Text(
                                state.recipe.household!.description!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: const Icon(Icons.arrow_forward_ios_rounded),
                        onTap: () => context.push(
                          "/household/about/${state.recipe.household!.id}",
                          extra: state.recipe.household!,
                        ),
                      ),
                      Divider(),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: RecipeMarkdownBody(recipe: state.recipe),
                ),
              ),
            ];

            final right = SliverWithPinnedFooter(
              sliver: SliverMainAxisGroup(slivers: [
                if (state.recipe.yields > 0)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)!.yields,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          NumberSelector(
                            value: state.selectedYields ?? state.recipe.yields,
                            setValue: cubit.setSelectedYields,
                            defaultValue: state.recipe.yields,
                            lowerBound: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (state.recipe.items.where((e) => !e.optional).isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.all(16),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        '${AppLocalizations.of(context)!.ingredients}:',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                if (state.recipe.items.where((e) => !e.optional).isNotEmpty)
                  ..._ingredientSlivers(state, false),
                if (state.recipe.items.where((e) => e.optional).isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.all(16),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        '${AppLocalizations.of(context)!.ingredientsOptional}:',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                if (state.recipe.items.where((e) => e.optional).isNotEmpty)
                  ..._ingredientSlivers(state, true),
              ]),
              footer: Container(
                color: Theme.of(context).colorScheme.surface,
                child: Column(
                  children: [
                    if (state.isOwningHousehold &&
                        state.household!.defaultShoppingList != null &&
                        state.recipe.items.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              child: LoadingElevatedButton(
                                onPressed: state.selectedItems.isEmpty
                                    ? null
                                    : cubit.addItemsToList,
                                child: Text(
                                  AppLocalizations.of(context)!
                                      .addNumberIngredients(
                                    state.selectedItems.length,
                                  ),
                                ),
                              ),
                            ),
                            if (state.shoppingLists.length > 1)
                              Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: LoadingElevatedButton(
                                  onPressed: state.selectedItems.isEmpty
                                      ? null
                                      : () async {
                                          ShoppingList? list =
                                              await showDialog<ShoppingList>(
                                            context: context,
                                            builder: (context) => SelectDialog(
                                              title:
                                                  AppLocalizations.of(context)!
                                                      .addNumberIngredients(
                                                          state.selectedItems
                                                              .length),
                                              cancelText:
                                                  AppLocalizations.of(context)!
                                                      .cancel,
                                              options: state.shoppingLists
                                                  .map(
                                                    (e) => SelectDialogOption(
                                                      e,
                                                      e.name,
                                                    ),
                                                  )
                                                  .toList(),
                                            ),
                                          );
                                          if (list != null) {
                                            await cubit.addItemsToList(list);
                                          }
                                        },
                                  child: const Icon(Icons.shopping_bag_rounded),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (!App.isOffline &&
                        state.household != null &&
                        !state.isOwningHousehold &&
                        state.inHouseholdRecipe == null)
                      Container(
                        padding: const EdgeInsets.all(16),
                        width: double.infinity,
                        child: LoadingElevatedButton(
                          onPressed: () async {
                            if (state.household!.language == null ||
                                state.household!.language !=
                                    state.recipe.household?.language) {
                              final res = await context.push(Uri(
                                path:
                                    "/household/${state.household!.id}/recipes/scrape",
                                queryParameters: {
                                  "url":
                                      "kitchenowl:///recipe/${state.recipe.id}"
                                },
                              ).toString());
                              if (mounted &&
                                  res != null &&
                                  res == UpdateEnum.updated) {
                                Navigator.of(context).pop(UpdateEnum.updated);
                              }
                            } else {
                              final res = await cubit.addRecipeToHousehold();

                              if (mounted && res?.id != null) {
                                context.go(
                                  "/household/${state.household!.id}/recipes/details/${res!.id!}",
                                  extra: Tuple2(state.household!, res),
                                );
                              }
                            }
                          },
                          child: Text(
                            AppLocalizations.of(context)!
                                .recipeAddToHousehold(state.household!.name),
                          ),
                        ),
                      ),
                    if (state.household != null &&
                        !state.isOwningHousehold &&
                        state.inHouseholdRecipe != null)
                      Container(
                        padding: const EdgeInsets.all(16),
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            if (mounted && state.inHouseholdRecipe != null) {
                              context.push<UpdateEnum>(
                                "/household/${state.household!.id}/recipes/details/${state.inHouseholdRecipe!.id}",
                                extra: Tuple2(
                                    state.household!, state.inHouseholdRecipe!),
                              );
                            }
                          },
                          child: Text(
                            AppLocalizations.of(context)!
                                .recipeGoToInHousehold(state.household!.name),
                          ),
                        ),
                      ),
                    if (state.isOwningHousehold &&
                        (state.household!.featurePlanner ?? false))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: LoadingElevatedButton(
                                child: Text(
                                  state.selectedYields != null &&
                                          state.selectedYields !=
                                              state.recipe.yields
                                      ? AppLocalizations.of(context)!
                                          .addRecipeToPlanner(
                                          state.selectedYields!,
                                        )
                                      : AppLocalizations.of(context)!
                                          .addRecipeToPlannerShort,
                                ),
                                onPressed: () async {
                                  await cubit.addRecipeToPlanner(
                                    updateOnAdd: widget.updateOnPlanningEdit,
                                  );
                                  if (!mounted) return;
                                  Navigator.of(context).pop(
                                    widget.updateOnPlanningEdit
                                        ? UpdateEnum.updated
                                        : UpdateEnum.unchanged,
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            LoadingElevatedButton(
                              child: const Icon(Icons.calendar_month_rounded),
                              onPressed: () async {
                                final DateTime? cookingDate =
                                    await showDatePicker(
                                  context: context,
                                  initialDate: DateTime.now(),
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime.now()
                                      .add(const Duration(days: 400)),
                                );
                                if (cookingDate != null) {
                                  await cubit.addRecipeToPlanner(
                                    cookingDate:
                                        cookingDate.millisecondsSinceEpoch > 0
                                            ? DateTime.utc(
                                                cookingDate.year,
                                                cookingDate.month,
                                                cookingDate.day)
                                            : null,
                                    updateOnAdd: widget.updateOnPlanningEdit,
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    if (!state.isOwningHousehold &&
                        state.household == null &&
                        BlocProvider.of<AuthCubit>(context).getUser() == null)
                      Container(
                        padding: const EdgeInsets.all(16),
                        width: double.infinity,
                        child: ElevatedButton(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              AppLocalizations.of(context)!
                                  .loginToAddToShoppingList,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          onPressed: () => context.go("/signin"),
                        ),
                      ),
                    SizedBox(
                      height: MediaQuery.paddingOf(context).bottom,
                    ),
                  ],
                ),
              ),
            );

            return Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: CustomScrollView(
                  primary: true,
                  slivers: [
                    SliverImageAppBar(
                      title: state.recipe.name,
                      imageUrl: state.recipe.image,
                      imageHash: state.recipe.imageHash,
                      popValue: () => cubit.state.updateState,
                      actions: (isCollapsed) => [
                        if (state.recipe.items.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: LoadingIconButton(
                              tooltip: AppLocalizations.of(context)!.category,
                              variant: state.recipe.image == null ||
                                      state.recipe.image!.isEmpty ||
                                      isCollapsed
                                  ? LoadingIconButtonVariant.standard
                                  : LoadingIconButtonVariant.filledTonal,
                              onPressed: () async {
                                setState(() {
                                  groupByCategory = !groupByCategory;
                                });
                              },
                              icon: Icon(
                                groupByCategory
                                    ? Icons.category_outlined
                                    : Icons.view_agenda_outlined,
                              ),
                            ),
                          ),
                        if (state.recipe.visibility != RecipeVisibility.private)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: LoadingIconButton(
                              tooltip: AppLocalizations.of(context)!.share,
                              variant: state.recipe.image == null ||
                                      state.recipe.image!.isEmpty ||
                                      isCollapsed
                                  ? LoadingIconButtonVariant.standard
                                  : LoadingIconButtonVariant.filledTonal,
                              onPressed: () async {
                                final uri = Uri.tryParse(App.currentServer +
                                    '/recipe/${widget.recipe.id}');
                                if (uri == null) return;

                                Share.shareUri(context, uri);
                              },
                              icon: Icon(Icons.adaptive.share_rounded),
                            ),
                          ),
                        if (state.recipe.description.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: LoadingIconButton(
                              tooltip: AppLocalizations.of(context)!.start,
                              variant: state.recipe.image == null ||
                                      state.recipe.image!.isEmpty ||
                                      isCollapsed
                                  ? LoadingIconButtonVariant.standard
                                  : LoadingIconButtonVariant.filledTonal,
                              onPressed: () async {
                                final textScaleFactor = await PreferenceStorage
                                        .getInstance()
                                    .readDouble(
                                        key:
                                            "recipeCookingPageTextScaleFactor");
                                Navigator.of(context).push(MaterialPageRoute(
                                  builder: (context) => RecipeCookingPage(
                                    recipe: state.dynamicRecipe,
                                    initialTextScaleFactor: textScaleFactor,
                                    recipeScaleFactor:
                                        state.selectedYields != null &&
                                                state.recipe.yields > 0 &&
                                                state.recipe.yields !=
                                                    state.selectedYields
                                            ? Fraction(state.selectedYields!,
                                                state.recipe.yields)
                                            : null,
                                  ),
                                ));
                              },
                              icon: const Icon(Icons.soup_kitchen_rounded),
                            ),
                          ),
                        if (!App.isOffline && state.isOwningHousehold)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: LoadingIconButton(
                              tooltip: AppLocalizations.of(context)!.recipeEdit,
                              variant: state.recipe.image == null ||
                                      state.recipe.image!.isEmpty ||
                                      isCollapsed
                                  ? LoadingIconButtonVariant.standard
                                  : LoadingIconButtonVariant.filledTonal,
                              onPressed: () async {
                                final res = await Navigator.of(context)
                                    .push<UpdateEnum>(MaterialPageRoute(
                                  builder: (context) => AddUpdateRecipePage(
                                    household: state.household!,
                                    recipe: state.recipe,
                                  ),
                                ));
                                if (res == UpdateEnum.updated) {
                                  cubit.setUpdateState(UpdateEnum.updated);
                                  await cubit.refresh();
                                }
                                if (res == UpdateEnum.deleted) {
                                  if (!mounted) return;
                                  Navigator.of(context).pop(UpdateEnum.deleted);
                                }
                              },
                              icon: const Icon(Icons.edit),
                            ),
                          ),
                        if (!state.isOwningHousehold && !App.isOffline)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: MenuAnchor(
                              menuChildren: [
                                MenuItemButton(
                                  child: Text(AppLocalizations.of(context)!
                                      .reportRecipe),
                                  leadingIcon: Icon(Icons.report_rounded),
                                  onPressed: () {
                                    showDialog(
                                      context: context,
                                      builder: (context) => ReportDialog(
                                        recipe: state.recipe,
                                      ),
                                    );
                                  },
                                ),
                                if (context
                                        .read<AuthCubit>()
                                        .getUser()
                                        ?.hasServerAdminRights() ??
                                    false) ...[
                                  MenuItemButton(
                                    child: Text(AppLocalizations.of(context)!
                                        .recipeEdit),
                                    leadingIcon: Icon(Icons.edit_rounded),
                                    onPressed: () async {
                                      if (state.recipe.household != null) {
                                        final res = await Navigator.of(context)
                                            .push<UpdateEnum>(MaterialPageRoute(
                                          builder: (context) =>
                                              AddUpdateRecipePage(
                                            household: state.recipe.household!,
                                            recipe: state.recipe,
                                          ),
                                        ));
                                        if (res == UpdateEnum.updated)
                                          cubit.refresh();
                                        if (res == UpdateEnum.deleted) {
                                          if (!mounted) return;
                                          Navigator.of(context)
                                              .pop(UpdateEnum.deleted);
                                        }
                                      }
                                    },
                                  ),
                                  MenuItemButton(
                                    child: Text(AppLocalizations.of(context)!
                                        .recipeDelete),
                                    leadingIcon:
                                        Icon(Icons.delete_forever_rounded),
                                    onPressed: () async {
                                      final confirmed =
                                          await askForConfirmation(
                                        context: context,
                                        title: Text(
                                          AppLocalizations.of(context)!
                                              .recipeDelete,
                                        ),
                                        content: Text(
                                          AppLocalizations.of(context)!
                                              .recipeDeleteConfirmation(
                                                  state.recipe.name),
                                        ),
                                      );
                                      if (confirmed) {
                                        ApiService.getInstance()
                                            .deleteRecipe(state.recipe);
                                        if (!mounted) return;
                                        Navigator.of(context)
                                            .pop(UpdateEnum.deleted);
                                      }
                                    },
                                  ),
                                ],
                              ],
                              builder: (context, controller, child) => Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: LoadingIconButton(
                                  tooltip: AppLocalizations.of(context)!.more,
                                  variant: state.recipe.image == null ||
                                          state.recipe.image!.isEmpty ||
                                          isCollapsed
                                      ? LoadingIconButtonVariant.standard
                                      : LoadingIconButtonVariant.filledTonal,
                                  onPressed: () async {
                                    if (controller.isOpen) {
                                      controller.close();
                                    } else {
                                      controller.open();
                                    }
                                  },
                                  icon: Icon(Icons.adaptive.more_rounded),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    SliverCrossAxisConstrained(
                      maxCrossAxisExtent: 1600,
                      child: getValueForScreenType<Widget>(
                        context: context,
                        mobile: SliverMainAxisGroup(
                          slivers: left + [right],
                        ),
                        tablet: SliverCrossAxisGroup(
                          slivers: [
                            SliverMainAxisGroup(
                              slivers: left +
                                  [
                                    SliverToBoxAdapter(
                                      child: SizedBox(
                                        height: MediaQuery.paddingOf(context)
                                            .bottom,
                                      ),
                                    ),
                                  ],
                            ),
                            right,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
