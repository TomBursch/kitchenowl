import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_l10n;
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/household_add_update/household_add_update_cubit.dart';
import 'package:kitchenowl/enums/views_enum.dart';
import 'package:kitchenowl/helpers/named_bytearray.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/widgets/settings_household/sliver_household_feature_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:world_countries/world_countries.dart';

class _ViewState extends HouseholdAddUpdateState {
  const _ViewState({super.viewOrdering}) : super(featureExpenses: false);
}

/// Only handles the view order, without any server connection.
class _ViewCubit extends HouseholdAddUpdateCubit<_ViewState> {
  _ViewCubit() : super(const _ViewState());

  @override
  void reorderView(int oldIndex, int newIndex) {
    final l = List.of(state.viewOrdering);
    l.insert(newIndex, l.removeAt(oldIndex));
    emit(_ViewState(viewOrdering: l));
  }

  @override
  void resetViewOrder() => emit(const _ViewState());

  @override
  void setName(String name) {}

  @override
  void setImage(NamedByteArray image) {}

  @override
  void setView(ViewsEnum view, bool value) {}

  @override
  Future<void> setLanguage(String? langCode) => Future.value();

  @override
  Future<void> setCurrency(String? currency) => Future.value();
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The view icons read App.isOffline, which needs an App instance. Its
    // cubits try to use platform plugins which are not available in tests,
    // these errors are irrelevant here.
    runZonedGuarded(() => App(), (_, __) {});
  });

  testWidgets('features can be reordered by dragging', (tester) async {
    final cubit = _ViewCubit();
    addTearDown(cubit.close);

    await tester.pumpWidget(
      BlocProvider<_ViewCubit>.value(
        value: cubit,
        child: MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
            flutter_l10n.GlobalMaterialLocalizations.delegate,
            TypedLocaleDelegate(),
          ],
          supportedLocales:
              const [Locale('en')] + AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverHouseholdFeatureSettings<_ViewCubit, _ViewState>(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final first = find.byKey(const ValueKey(ViewsEnum.items));
    final third = find.byKey(const ValueKey(ViewsEnum.planner));
    final distance = tester.getCenter(third) - tester.getCenter(first);
    final start = tester.getCenter(
      find.descendant(of: first, matching: find.byType(Text)),
    );

    final gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);

    // Move in steps so the list can make room for the dragged tile
    for (int i = 1; i <= 10; i++) {
      await gesture.moveTo(start + distance * (i / 10));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(cubit.state.viewOrdering, isNot(equals(ViewsEnum.values)));
    expect(
      cubit.state.viewOrdering,
      unorderedEquals(ViewsEnum.values),
    );
    expect(cubit.state.viewOrdering.last, ViewsEnum.more);
  });
}
