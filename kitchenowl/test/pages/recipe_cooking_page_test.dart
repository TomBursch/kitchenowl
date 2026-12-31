import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/settings_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/pages/recipe_cooking_page.dart';
import 'package:kitchenowl/widgets/item_chip.dart';
import 'package:kitchenowl/widgets/shopping_item.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets("Cooking mode shows ingredients with punctuation in their name",
      (tester) async {
    await tester.pumpWidget(BlocProvider(
      create: (_) => SettingsCubit(),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RecipeCookingPage(
          recipe: const Recipe(
            description: "Drain the @kidney_beans_dark_red_canned.",
            items: [RecipeItem(id: 1, name: "Kidney beans (dark red, canned)")],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(ItemChip), findsOneWidget);
    // The ingredient is also highlighted in the list below the step
    expect(
      tester
          .widget<ShoppingItemWidget<RecipeItem>>(
              find.byType(ShoppingItemWidget<RecipeItem>))
          .selected,
      isTrue,
    );
  });
}
