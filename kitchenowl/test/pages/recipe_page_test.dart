import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/auth_cubit.dart';
import 'package:kitchenowl/cubits/settings_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/pages/recipe_page.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:world_countries/world_countries.dart';

class _TestAuthCubit extends AuthCubit {
  _TestAuthCubit() : super(reloadTokenBeforeRequest: false) {
    emit(const Unauthenticated());
  }

  // keep the test off the platform channels and the network
  @override
  void setup() {}

  @override
  Future<void> updateState() async {}
}

class _TestSettingsCubit extends SettingsCubit {
  _TestSettingsCubit({required bool listView}) {
    // load() is overridden so no platform channels or preferences are touched
    emit(SettingsState(shoppingListListView: listView));
  }

  @override
  Future<void> load() async {}
}

final _recipe = Recipe(
  id: 100,
  name: 'Test recipe',
  description: 'A recipe with a few ingredients',
  items: [
    for (var i = 0; i < 6; i++) RecipeItem(name: 'Ingredient $i'),
    RecipeItem(name: 'Optional ingredient', optional: true),
  ],
  yields: 2,
);

Future<void> _pumpRecipePage(WidgetTester tester,
    {required bool listView}) async {
  // no server configured: mark the api as disconnected so the recipe is served
  // from the local transaction instead of hitting the network
  await ApiService.getInstance().refresh();
  await tester.pumpWidget(
    BlocProvider<SettingsCubit>.value(
      value: _TestSettingsCubit(listView: listView),
      child: BlocProvider<AuthCubit>(
        create: (_) => _TestAuthCubit(),
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
            TypedLocaleDelegate(),
          ],
          supportedLocales:
              const [Locale('en')] + AppLocalizations.supportedLocales,
          home: RecipePage(recipe: _recipe, showHousehold: false),
        ),
      ),
    ),
  );
  // bounded pumps instead of pumpAndSettle: the page keeps a frame callback
  // running in list mode, so it never settles in a test environment
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ingredients use the shopping list layout', () {
    expect(recipeIngredientsStyle(const SettingsState()).isList, isFalse);

    final listStyle = recipeIngredientsStyle(
      const SettingsState(
        shoppingListListView: true,
        listStyle: ListStyle.minimalist,
        gridSize: GridSize.small,
      ),
    );
    expect(listStyle.isList, isTrue);
    expect(listStyle.listStyle, ListStyle.minimalist);
    expect(listStyle.gridSize, GridSize.small);
  });

  testWidgets('recipe ingredients render as a grid by default', (tester) async {
    await _pumpRecipePage(tester, listView: false);

    expect(find.byType(SliverGrid), findsWidgets);
    expect(find.text('Ingredient 0'), findsOneWidget);
  });
}
