import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_l10n;
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/household_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/update_value.dart';
import 'package:kitchenowl/pages/item_page.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:world_countries/world_countries.dart';

class _HouseholdCubit extends Cubit<HouseholdState> implements HouseholdCubit {
  _HouseholdCubit()
      : super(const HouseholdState(household: Household(id: 1, name: 'Home')));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Handler = (int, String) Function(
  String method,
  String path,
  String body,
);

/// Answers all requests of the [ApiService] without a server
class _FakeHttpClient implements HttpClient {
  final _Handler handler;

  _FakeHttpClient(this.handler);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeRequest(handler, method, url.path);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeRequest implements HttpClientRequest {
  final _Handler handler;
  @override
  final String method;
  final String path;
  final List<int> _body = [];

  _FakeRequest(this.handler, this.method, this.path);

  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(_body.addAll);

  @override
  Future<HttpClientResponse> close() async {
    final (status, body) = handler(method, path, utf8.decode(_body));

    return _FakeResponse(status, utf8.encode(body));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final List<int> bytes;

  _FakeResponse(this.statusCode, this.bytes);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(bytes).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  int get contentLength => bytes.length;

  @override
  HttpHeaders get headers => _FakeHeaders();

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Recreates the [ApiService] so that it uses [client]
void _useHttpClient(HttpClient client) {
  HttpOverrides.runZoned(
    () {
      ApiService.getInstance().dispose();
      ApiService.getInstance();
    },
    createHttpClient: (_) => client,
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The page reads App.isOffline, which needs an App instance. Its cubits
    // try to use platform plugins which are not available in tests, these
    // errors are irrelevant here.
    runZonedGuarded(() => App(), (_, __) {});
  });

  testWidgets('the category of a recipe ingredient can be set',
      (tester) async {
    Map<String, dynamic>? saved;
    _useHttpClient(_FakeHttpClient((method, path, body) {
      if (method == 'GET' && path == '/household/1/category') {
        return (
          200,
          jsonEncode([
            {'id': 1, 'name': 'Baking', 'ordering': 0},
            {'id': 2, 'name': 'Dairy', 'ordering': 1},
          ]),
        );
      }
      if (method == 'GET' && path == '/item/7/recipes') return (200, '[]');
      if (method == 'POST' && path == '/item/7') {
        saved = jsonDecode(body) as Map<String, dynamic>;

        return (200, '{}');
      }

      return (400, '');
    }));
    final household = _HouseholdCubit();
    addTearDown(household.close);
    UpdateValue<RecipeItem>? result;

    await tester.pumpWidget(
      BlocProvider<HouseholdCubit>.value(
        value: household,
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
          // Opened without categories, like the recipe editor does
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context)
                    .push<UpdateValue<RecipeItem>>(
                  MaterialPageRoute(
                    builder: (_) => const ItemPage(
                      item: RecipeItem(id: 7, name: 'Butter'),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    // The localizations load asynchronously
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final dropdown = find.byType(DropdownButton<Category?>);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dairy').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownButton<Category?>>(dropdown).value?.name,
      'Dairy',
    );

    // Leaving the page saves the item
    await Navigator.of(tester.element(dropdown)).maybePop();
    await tester.pumpAndSettle();

    expect(saved?['category']?['id'], 2);
    expect(result?.data?.category?.name, 'Dairy');
  });
}
