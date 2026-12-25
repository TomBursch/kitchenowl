import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_l10n;
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/app.dart';
import 'package:kitchenowl/cubits/auth_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/recipe.dart';
import 'package:kitchenowl/models/user.dart';
import 'package:kitchenowl/pages/recipe_add_update_page.dart';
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
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The page reads App.isForcedOffline, which needs an App instance. Its
    // cubits try to use platform plugins which are not available in tests,
    // these errors are irrelevant here.
    runZonedGuarded(() => App(), (_, __) {});

    // The default test font is much wider than the one of the app
    final roboto = FontLoader('Roboto');
    for (final style in ['Regular', 'Medium']) {
      roboto.addFont(
        File('fonts/Roboto-$style.ttf')
            .readAsBytes()
            .then((bytes) => ByteData.view(bytes.buffer)),
      );
    }
    await roboto.load();
  });

  for (final entry in const {
    'en': ['Private', 'Link', 'Public'],
    'de': ['Privat', 'Link', 'Öffentlich'],
  }.entries) {
    testWidgets('the ${entry.key} visibility segments stay on one line',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _useHttpClient(_FakeHttpClient((_, __, ___) => (400, '')));
      final auth = _AuthCubit();
      addTearDown(auth.close);

      await tester.pumpWidget(
        BlocProvider<AuthCubit>.value(
          value: auth,
          child: MaterialApp(
            locale: Locale(entry.key),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              ...GlobalMaterialLocalizations.delegates,
              flutter_l10n.GlobalMaterialLocalizations.delegate,
              TypedLocaleDelegate(),
            ],
            supportedLocales:
                const [Locale('en')] + AppLocalizations.supportedLocales,
            home: const AddUpdateRecipePage(
              household: Household(id: 1, name: 'Home'),
              recipe: Recipe(id: 1, name: 'Soup'),
            ),
          ),
        ),
      );
      // The localizations load asynchronously
      await tester.pumpAndSettle();

      for (final label in entry.value) {
        final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
        // Neither wrapped nor cut off
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5,
          ),
          reason: label,
        );
      }
    });
  }
}
