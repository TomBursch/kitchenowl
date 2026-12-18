import 'package:kitchenowl/gen/l10n/app_localizations.dart';
import 'package:kitchenowl/widgets/kitchenowl_fab.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/cubits/shoppinglist_cubit.dart';

class ShoppingListConfirmRememoveFab extends StatelessWidget {
  const ShoppingListConfirmRememoveFab({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ShoppinglistCubit, ShoppinglistCubitState>(
      builder: (context, state) {
        if (state.selectedListItems.isEmpty ||
            state is SearchShoppinglistCubitState) return const SizedBox();

        return KitchenOwlFab.action(
          heroTag: null,
          tooltip: AppLocalizations.of(context)!.confirm,
          onPressed: context.read<ShoppinglistCubit>().confirmRemove,
          child: const Icon(Icons.done_all_rounded),
        );
      },
    );
  }
}
