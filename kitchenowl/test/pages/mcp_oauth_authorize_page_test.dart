import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/pages/mcp_oauth_authorize_page.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapWithApp(Widget child) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: const [Locale('en')],
    home: child,
  );
}

const _sampleQueryParams = <String, String>{
  'client_id': 'client-123',
  'redirect_uri': 'cursor://anysphere.cursor-retrieval/oauth',
  'response_type': 'code',
  'code_challenge': 'challenge-abc',
  'code_challenge_method': 'S256',
  'state': 'state-xyz',
  'scope': 'mcp',
};

const _sampleRequestInfo = McpOAuthRequestInfo(
  clientId: 'client-123',
  clientName: 'Cursor',
  redirectUri: 'cursor://anysphere.cursor-retrieval/oauth',
  scope: 'mcp',
  state: 'state-xyz',
);

void main() {
  testWidgets(
    'shows loading indicator then client name, redirect URI, permissions, and buttons',
    (tester) async {
      final completer = Completer<McpOAuthRequestInfo?>();
      Map<String, String>? receivedParams;

      await tester.pumpWidget(
        _wrapWithApp(
          McpOAuthAuthorizePage(
            queryParams: _sampleQueryParams,
            loadRequest: (params) {
              receivedParams = params;
              return completer.future;
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(receivedParams, _sampleQueryParams);

      completer.complete(_sampleRequestInfo);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Authorize MCP Client'), findsOneWidget);
      expect(
        find.text('Cursor wants to access your KitchenOwl account.'),
        findsOneWidget,
      );
      expect(
        find.text('cursor://anysphere.cursor-retrieval/oauth'),
        findsOneWidget,
      );
      expect(
        find.text(
          'This will allow reading and modifying your households, shopping lists, items, recipes, tags, meal plans, and expenses. You can revoke access anytime in User Settings.',
        ),
        findsOneWidget,
      );
      expect(find.text('Authorize'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping Approve submits approve=true and redirects to custom scheme URL',
    (tester) async {
      bool? submittedApprove;
      Map<String, String>? submittedParams;
      String? redirectedUrl;

      await tester.pumpWidget(
        _wrapWithApp(
          McpOAuthAuthorizePage(
            queryParams: _sampleQueryParams,
            loadRequest: (_) async => _sampleRequestInfo,
            submitDecision: ({
              required Map<String, String> queryParams,
              required bool approve,
            }) async {
              submittedParams = queryParams;
              submittedApprove = approve;
              return 'cursor://anysphere.cursor-retrieval/oauth?code=auth-code-1&state=state-xyz';
            },
            onRedirect: (url) async {
              redirectedUrl = url;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Authorize'));
      await tester.pump();
      await tester.pump();

      expect(submittedParams, _sampleQueryParams);
      expect(submittedApprove, isTrue);
      expect(
        redirectedUrl,
        'cursor://anysphere.cursor-retrieval/oauth?code=auth-code-1&state=state-xyz',
      );
      expect(find.text('Redirecting back to client...'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping Deny submits approve=false and redirects with error=access_denied',
    (tester) async {
      bool? submittedApprove;
      String? redirectedUrl;

      await tester.pumpWidget(
        _wrapWithApp(
          McpOAuthAuthorizePage(
            queryParams: _sampleQueryParams,
            loadRequest: (_) async => _sampleRequestInfo,
            submitDecision: ({
              required Map<String, String> queryParams,
              required bool approve,
            }) async {
              submittedApprove = approve;
              return 'cursor://anysphere.cursor-retrieval/oauth?error=access_denied&state=state-xyz';
            },
            onRedirect: (url) async {
              redirectedUrl = url;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Deny'));
      await tester.pump();
      await tester.pump();

      expect(submittedApprove, isFalse);
      expect(
        redirectedUrl,
        'cursor://anysphere.cursor-retrieval/oauth?error=access_denied&state=state-xyz',
      );
      expect(find.text('Redirecting back to client...'), findsOneWidget);
    },
  );

  testWidgets(
    'loadRequest returning null shows invalid request message and hides Approve button',
    (tester) async {
      await tester.pumpWidget(
        _wrapWithApp(
          McpOAuthAuthorizePage(
            queryParams: _sampleQueryParams,
            loadRequest: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Invalid or expired authorization request.'),
        findsOneWidget,
      );
      expect(find.text('Authorize'), findsNothing);
      expect(find.text('Deny'), findsNothing);
    },
  );

  testWidgets(
    'submitDecision returning null shows error snackbar and re-enables buttons',
    (tester) async {
      var submitCalls = 0;

      await tester.pumpWidget(
        _wrapWithApp(
          McpOAuthAuthorizePage(
            queryParams: _sampleQueryParams,
            loadRequest: (_) async => _sampleRequestInfo,
            submitDecision: ({
              required Map<String, String> queryParams,
              required bool approve,
            }) async {
              submitCalls++;
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Authorize'));
      await tester.pumpAndSettle();

      expect(submitCalls, 1);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Authorize'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);

      final denyButton =
          tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(denyButton.onPressed, isNotNull);

      await tester.tap(find.text('Authorize'));
      await tester.pumpAndSettle();

      expect(submitCalls, 2);
    },
  );
}
