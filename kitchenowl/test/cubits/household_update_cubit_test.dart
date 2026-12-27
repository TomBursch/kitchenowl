import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/household_add_update/household_update_cubit.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/services/api/api_service.dart';

typedef _Handler = Future<(int, String)> Function(String method, String path);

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

  _FakeRequest(this.handler, this.method, this.path);

  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  Future<HttpClientResponse> close() async {
    final (status, body) = await handler(method, path);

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

/// Recreates the [ApiService] so that it uses [handler]
void _useHandler(_Handler handler) {
  HttpOverrides.runZoned(
    () {
      ApiService.getInstance().dispose();
      ApiService.getInstance();
    },
    createHttpClient: (_) => _FakeHttpClient(handler),
  );
}

/// Answers the requests of [HouseholdUpdateCubit.refresh] with one shopping
/// list, tag, category and expense category, each named [name]
(int, String) _household(String path, String name) => switch (path) {
      '/household/1' => (
          200,
          jsonEncode({'id': 1, 'name': 'Home $name'})
        ),
      '/household/1/shoppinglist' => (
          200,
          jsonEncode([
            {'id': 1, 'name': name}
          ])
        ),
      '/household/1/tag' => (
          200,
          jsonEncode([
            {'id': 1, 'name': name}
          ])
        ),
      '/household/1/category' => (
          200,
          jsonEncode([
            {'id': 1, 'name': name, 'ordering': 0}
          ])
        ),
      '/household/1/expense/categories' => (
          200,
          jsonEncode([
            {'id': 1, 'name': name}
          ])
        ),
      _ => (404, ''),
    };

void expectContent(HouseholdUpdateState state, String name) {
  expect(state.name, 'Home $name');
  expect(state.shoppingLists.map((e) => e.name), [name]);
  expect(state.tags.map((e) => e.name), [name]);
  expect(state.categories.map((e) => e.name), [name]);
  expect(state.expenseCategories.map((e) => e.name), [name]);
}

void main() {
  const household = Household(id: 1, name: 'Home');

  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  tearDown(() => ApiService.getInstance().dispose());

  test('a failed reload keeps the lists that are shown', () async {
    var fail = false;
    _useHandler((method, path) async =>
        fail ? (401, '') : _household(path, 'Groceries'));
    final cubit = HouseholdUpdateCubit(household);
    addTearDown(cubit.close);

    await cubit.refresh();
    expectContent(cubit.state, 'Groceries');

    // For example while the session token is refreshed
    fail = true;
    await cubit.refresh();
    expectContent(cubit.state, 'Groceries');
    expect(cubit.state, isNot(isA<LoadingHouseholdUpdateState>()));
  });

  test('an older reload that finishes last does not overwrite a newer one',
      () async {
    final slow = Completer<void>();
    final calls = <String, int>{};
    _useHandler((method, path) async {
      // The first request of each path belongs to the reload started by the
      // constructor, which answers last
      final call = calls[path] = (calls[path] ?? 0) + 1;
      if (call == 1) {
        await slow.future;

        return _household(path, 'Old');
      }

      return _household(path, 'New');
    });
    final cubit = HouseholdUpdateCubit(household);
    addTearDown(cubit.close);

    await cubit.refresh();
    expectContent(cubit.state, 'New');

    slow.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expectContent(cubit.state, 'New');
  });

  test('a reload that finishes after closing does not emit', () async {
    final slow = Completer<void>();
    _useHandler((method, path) async {
      await slow.future;

      return _household(path, 'Groceries');
    });
    // The constructor also loads the supported languages, which answer after
    // closing as well
    final cubit = HouseholdUpdateCubit(household);
    final pending = cubit.refresh();

    await cubit.close();
    slow.complete();

    await expectLater(pending, completes);
  });
}
