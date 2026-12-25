import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/config.dart';
import 'package:kitchenowl/cubits/auth_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/pages/setup_page.dart';
import 'package:kitchenowl/services/storage/recent_servers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records the requested servers instead of connecting to them.
class _TestAuthCubit extends AuthCubit {
  final List<String> connections = [];

  @override
  void setup() {}

  @override
  Future<void> refresh() async {}

  @override
  void setupServer(String url) => connections.add(url);

  @override
  void setupDefaultServer() => connections.add(Config.defaultServer);
}

void main() {
  late _TestAuthCubit authCubit;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> pumpSetupPage(WidgetTester tester) async {
    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: SetupPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void createAuthCubit() {
    authCubit = _TestAuthCubit();
    addTearDown(authCubit.close);
  }

  testWidgets('connects to the official server', (tester) async {
    createAuthCubit();
    await pumpSetupPage(tester);

    await tester.tap(find.text('Official server'));

    expect(authCubit.connections, [Config.defaultServer]);
  });

  testWidgets('connects to an own server', (tester) async {
    createAuthCubit();
    await pumpSetupPage(tester);

    await tester.enterText(
      find.byType(TextFormField),
      'https://own.example.com',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Go'));

    expect(authCubit.connections, ['https://own.example.com']);
  });

  testWidgets('requires an address for an own server', (tester) async {
    createAuthCubit();
    await pumpSetupPage(tester);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Go'));
    await tester.pumpAndSettle();

    expect(find.text('Address cannot be empty.'), findsOneWidget);
    expect(authCubit.connections, isEmpty);
  });

  testWidgets('hides the recently used servers if there are none',
      (tester) async {
    createAuthCubit();
    await pumpSetupPage(tester);

    expect(find.text('Recently used'), findsNothing);
  });

  testWidgets('connects to and removes recently used servers', (tester) async {
    await RecentServers.add('https://a.example.com');
    await RecentServers.add('https://b.example.com');
    createAuthCubit();
    await pumpSetupPage(tester);

    expect(find.text('Recently used'), findsOneWidget);

    await tester.tap(find.text('https://a.example.com'));
    expect(authCubit.connections, ['https://a.example.com']);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'https://b.example.com'),
        matching: find.byTooltip('Delete'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('https://b.example.com'), findsNothing);
    expect(await RecentServers.load(), ['https://a.example.com']);
  });

  testWidgets('goes back to the previous server', (tester) async {
    SharedPreferences.setMockInitialValues({'URL': 'https://own.example.com'});
    createAuthCubit();
    authCubit.removeServer();
    await tester.pump();
    // a failed attempt stores no address, so leaving it keeps the previous one
    authCubit.removeServer();
    await pumpSetupPage(tester);

    await tester.tap(find.byType(BackButton));

    expect(authCubit.connections, ['https://own.example.com']);
  });

  testWidgets('goes back to the official server without a previous one',
      (tester) async {
    createAuthCubit();
    await pumpSetupPage(tester);

    await tester.tap(find.byType(BackButton));

    expect(authCubit.connections, [Config.defaultServer]);
  });
}
