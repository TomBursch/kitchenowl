import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/household_add_update/household_update_cubit.dart';
import 'package:kitchenowl/cubits/server_info_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/pages/settings_household/household_settings_shoppinglist_locations_page.dart';
import 'package:kitchenowl/widgets/dismissible_card.dart';
import 'package:reorderables/reorderables.dart';
import 'package:sliver_tools/sliver_tools.dart';

enum _ShoppinglistAction {
  rename,
  locations,
  setDefault,
  delete;
}

class HouseholdSettingsShoppinglistPage extends StatelessWidget {
  const HouseholdSettingsShoppinglistPage({super.key});

  static Future<bool> confirmDeleteShoppingList(
      BuildContext context, ShoppingList shoppinglist) async {
    return await askForConfirmation(
        context: context,
        title: Text(
          AppLocalizations.of(context)!.shoppingListDelete,
        ),
        content: SingleChildScrollView(
          child: ListBody(
            children: [
              Text(
                AppLocalizations.of(context)!.shoppingListDeleteConfirmation(
                  shoppinglist.name,
                ),
              ),
              if (shoppinglist.items.length > 0) const SizedBox(height: 20),
              if (shoppinglist.items.length > 0)
                Text(AppLocalizations.of(context)!
                    .shoppingListContainsEntries(shoppinglist.items.length))
            ],
          ),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final serverInfo = App.serverInfo;
    final shoppinglistOrdering = serverInfo is ConnectedServerInfoState &&
        serverInfo.shoppinglistOrdering;
    final shoppinglistDefault = serverInfo is ConnectedServerInfoState &&
        serverInfo.shoppinglistDefault;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            title: Text(AppLocalizations.of(context)!.shoppingLists),
            actions: [
              if (shoppinglistOrdering)
                IconButton(
                  icon: const Icon(Icons.sort_by_alpha_rounded),
                  tooltip:
                      AppLocalizations.of(context)!.shoppingListSortAlphabetically,
                  onPressed: () async {
                    final ok = await BlocProvider.of<HouseholdUpdateCubit>(context)
                        .sortShoppingListsAlphabetically();
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(AppLocalizations.of(context)!.error)),
                      );
                    }
                  },
                ),
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: AppLocalizations.of(context)!.addShoppingList,
                onPressed: () async {
                  final res = await showDialog<String>(
                    context: context,
                    builder: (BuildContext context) {
                      return TextDialog(
                        title: AppLocalizations.of(context)!.addShoppingList,
                        doneText: AppLocalizations.of(context)!.add,
                        hintText: AppLocalizations.of(context)!.name,
                        isInputValid: (s) => s.isNotEmpty,
                      );
                    },
                  );
                  if (res != null) {
                    BlocProvider.of<HouseholdUpdateCubit>(context)
                        .addShoppingList(res);
                  }
                },
              ),
            ],
          ),
          SliverCrossAxisConstrained(
            maxCrossAxisExtent: 600,
            child: BlocBuilder<HouseholdUpdateCubit, HouseholdUpdateState>(
              buildWhen: (prev, curr) =>
                  prev.shoppingLists != curr.shoppingLists ||
                  prev is LoadingHouseholdUpdateState,
              builder: (context, state) {
                if (state is LoadingHouseholdUpdateState) {
                  return const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                // The default list cannot be deleted. It is flagged by the
                // server (fallback: lowest id) and can be anywhere in the order.
                final defaultId =
                    ShoppingList.defaultOf(state.shoppingLists)?.id;

                Widget buildShoppingList(BuildContext context, int i) {
                  final shoppingList = state.shoppingLists.elementAt(i);
                  final isDefault = shoppingList.id == defaultId;

                  return DismissibleCard(
                    key: ValueKey<int?>(shoppingList.id),
                    isDismissable: !isDefault,
                    confirmDismiss: (direction) async =>
                        await confirmDeleteShoppingList(
                            context, shoppingList),
                    onDismissed: (direction) {
                      BlocProvider.of<HouseholdUpdateCubit>(context)
                          .deleteShoppingList(shoppingList);
                    },
                    title: Text(shoppingList.name),
                    subtitle: _buildSubtitle(
                      context,
                      shoppingList,
                      isDefault,
                    ),
                    displayDraggable: shoppinglistOrdering,
                    onTap: () async {
                      _handleAction(
                        context,
                        state.shoppingLists,
                        i,
                        await showKitchenOwlBottomSheet(
                          context: context,
                          showDragHandle: true,
                          builder: (context) => SafeArea(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment:
                                    CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Text(
                                      shoppingList.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                  ),
                                  const Divider(),
                                  Wrap(
                                    alignment: WrapAlignment.start,
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      ActionChip(
                                        avatar:
                                            const Icon(Icons.edit_rounded),
                                        label: Text(
                                          AppLocalizations.of(context)!
                                              .rename,
                                        ),
                                        onPressed: () =>
                                            Navigator.of(context).pop(
                                                _ShoppinglistAction.rename),
                                      ),
                                      ActionChip(
                                        avatar: const Icon(
                                            Icons.location_on_rounded),
                                        label: Text(
                                          AppLocalizations.of(context)!
                                              .shoppingListLocations,
                                        ),
                                        onPressed: () =>
                                            Navigator.of(context).pop(
                                                _ShoppinglistAction
                                                    .locations),
                                      ),
                                      if (shoppinglistDefault && !isDefault)
                                        ActionChip(
                                          avatar: const Icon(
                                              Icons.star_rounded),
                                          label: Text(
                                            AppLocalizations.of(context)!
                                                .shoppingListSetDefault,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(
                                                  _ShoppinglistAction
                                                      .setDefault),
                                        ),
                                      if (!isDefault)
                                        ActionChip(
                                          avatar: const Icon(
                                              Icons.delete_rounded),
                                          label: Text(
                                            AppLocalizations.of(context)!
                                                .delete,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(
                                                  _ShoppinglistAction
                                                      .delete),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                }

                if (!shoppinglistOrdering) {
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      childCount: state.shoppingLists.length,
                      buildShoppingList,
                    ),
                  );
                }

                return ReorderableSliverList(
                  onReorder: (oldIndex, newIndex) async {
                    final ok = await BlocProvider.of<HouseholdUpdateCubit>(
                            context)
                        .reorderShoppingList(oldIndex, newIndex);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text(AppLocalizations.of(context)!.error)),
                      );
                    }
                  },
                  buildDraggableFeedback: (_, c, w) => ConstrainedBox(
                    constraints: c,
                    child: w,
                  ),
                  delegate: ReorderableSliverChildBuilderDelegate(
                    childCount: state.shoppingLists.length,
                    buildShoppingList,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget? _buildSubtitle(
    BuildContext context,
    ShoppingList shoppingList,
    bool isDefault,
  ) {
    final parts = [
      if (isDefault) '(${AppLocalizations.of(context)!.defaultWord})',
      if (shoppingList.locations.isNotEmpty)
        AppLocalizations.of(context)!
            .shoppingListLocationsCount(shoppingList.locations.length),
    ];

    return parts.isEmpty ? null : Text(parts.join(' · '));
  }

  //ignore: long-method
  Future<void> _handleAction(
    BuildContext context,
    List<ShoppingList> shoppingLists,
    int shoppingListIndex,
    _ShoppinglistAction? action,
  ) async {
    if (action == null) return;
    switch (action) {
      case _ShoppinglistAction.rename:
        final res = await showDialog<String>(
          context: context,
          builder: (BuildContext context) {
            return TextDialog(
              title: AppLocalizations.of(context)!.shoppingListEdit,
              doneText: AppLocalizations.of(context)!.rename,
              hintText: AppLocalizations.of(context)!.name,
              initialText: shoppingLists.elementAt(shoppingListIndex).name,
              isInputValid: (s) =>
                  s.trim().isNotEmpty &&
                  s != shoppingLists.elementAt(shoppingListIndex).name,
            );
          },
        );

        if (res != null) {
          BlocProvider.of<HouseholdUpdateCubit>(context).updateShoppingList(
            shoppingLists.elementAt(shoppingListIndex).copyWith(name: res),
          );
        }
        break;
      case _ShoppinglistAction.locations:
        final cubit = BlocProvider.of<HouseholdUpdateCubit>(context);
        Navigator.of(context).push(MaterialPageRoute(
          builder: (context) => BlocProvider.value(
            value: cubit,
            child: HouseholdSettingsShoppinglistLocationsPage(
              shoppingListId: shoppingLists.elementAt(shoppingListIndex).id!,
            ),
          ),
        ));
        break;
      case _ShoppinglistAction.setDefault:
        final ok = await BlocProvider.of<HouseholdUpdateCubit>(context)
            .setDefaultShoppingList(shoppingLists.elementAt(shoppingListIndex));
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context)!.error)),
          );
        }
        break;
      case _ShoppinglistAction.delete:
        if (await confirmDeleteShoppingList(
            context, shoppingLists.elementAt(shoppingListIndex))) {
          BlocProvider.of<HouseholdUpdateCubit>(context).deleteShoppingList(
            shoppingLists.elementAt(shoppingListIndex),
          );
        }
        break;
    }
  }
}
