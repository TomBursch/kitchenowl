import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/cubits/recategorize_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:material_ui/material_ui.dart';

/// Pops with true if the items were changed
class HouseholdSettingsRecategorizePage extends StatelessWidget {
  final Household household;

  const HouseholdSettingsRecategorizePage({super.key, required this.household});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => RecategorizeCubit(household),
      child: BlocBuilder<RecategorizeCubit, RecategorizeState>(
        builder: (context, state) {
          final l10n = AppLocalizations.of(context)!;
          final cubit = context.read<RecategorizeCubit>();
          final items = state.changes.keys.toList();

          return Scaffold(
            appBar: AppBar(
              title: Text(l10n.recategorize),
              actions: [
                if (!state.isLoading && items.isNotEmpty)
                  Checkbox(
                    tristate: true,
                    value: state.selected.isEmpty
                        ? false
                        : state.selected.length == items.length
                            ? true
                            : null,
                    onChanged: (_) => cubit.toggleAll(),
                  ),
                const SizedBox(width: 16),
              ],
            ),
            body: Column(
              children: [
                if (state.isLoading)
                  LinearProgressIndicator(
                    value: state.progress > 0 ? state.progress : null,
                  ),
                if (state.hasError)
                  ListTile(
                    leading: const Icon(Icons.error_outline_rounded),
                    title: Text(l10n.recategorizeIncomplete),
                  ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            state.isLoading
                                ? l10n.recategorizeLoading
                                : state.hasError
                                    ? ""
                                    : l10n.recategorizeEmpty,
                          ),
                        )
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, i) => CheckboxListTile(
                            value: state.selected.contains(items[i]),
                            onChanged: state.isLoading
                                ? null
                                : (_) => cubit.toggle(items[i]),
                            title: Text(items[i].name),
                            subtitle: Text(
                              "${items[i].category?.name ?? l10n.uncategorized} → ${state.changes[items[i]]!.name}",
                            ),
                          ),
                        ),
                ),
                if (!state.isLoading && items.isNotEmpty)
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: LoadingElevatedButton(
                        onPressed: state.selected.isEmpty
                            ? null
                            : () async {
                                final success = await cubit.apply();
                                if (!context.mounted) return;
                                if (success) {
                                  Navigator.of(context).pop(true);
                                } else {
                                  showSnackbar(
                                    context: context,
                                    content: Text(l10n.error),
                                    width: null,
                                  );
                                }
                              },
                        child: Text(
                          l10n.recategorizeApply(state.selected.length),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
