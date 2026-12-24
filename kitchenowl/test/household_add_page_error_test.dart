import 'dart:async';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_l10n;
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/auth_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/user.dart';
import 'package:kitchenowl/pages/household_add_page.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:world_countries/world_countries.dart';

const _user = User(id: 1, name: 'Self', username: 'self');

/// A signed in user, without any server connection
class _AuthCubit extends Cubit<AuthState> implements AuthCubit {
  _AuthCubit() : super(const Authenticated(_user));

  @override
  User? getUser() => _user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A server which never answers
class _HangingHttpClient implements HttpClient {
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Completer<HttpClientRequest>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The page reads App.isOffline, which needs an App instance. Its cubits
    // try to use platform plugins which are not available in tests, these
    // errors are irrelevant here.
    runZonedGuarded(() => App(), (_, __) {});
  });

  Future<void> pumpPage(WidgetTester tester) async {
    final auth = _AuthCubit();
    addTearDown(auth.close);

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: auth,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
            flutter_l10n.GlobalMaterialLocalizations.delegate,
            TypedLocaleDelegate(),
          ],
          supportedLocales:
              const [Locale('en')] + AppLocalizations.supportedLocales,
          home: const HouseholdAddPage(),
        ),
      ),
    );
    // The localizations load asynchronously
    await tester.pumpAndSettle();
  }

  testWidgets('a failed household creation shows an error after 30 seconds',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    HttpOverrides.runZoned(
      () {
        ApiService.getInstance().dispose();
        ApiService.getInstance();
      },
      createHttpClient: (_) => _HangingHttpClient(),
    );

    await pumpPage(tester);
    await tester.enterText(find.byType(TextFormField), 'Home');
    await tester.pump();
    await tester.tap(find.widgetWithText(LoadingElevatedButton, 'Add'));
    await tester.pump();

    // Creating a household may take longer than other requests
    await tester.pump(const Duration(seconds: 29));
    expect(find.byType(SnackBar), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('An error occurred'), findsOneWidget);
    expect(find.byType(HouseholdAddPage), findsOneWidget);
  });
}
