import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/server_info_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/pages/login_page.dart';
import 'package:material_ui/material_ui.dart';

class _ConnectedServer extends ServerInfoCubit {
  _ConnectedServer() {
    emit(const ConnectedServerInfoState(version: 128, minFrontendVersion: 126));
  }
}

void main() {
  testWidgets('a provider launch is safe while disconnected', (tester) async {
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => ServerInfoCubit(),
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LoginPage(launch: 'google'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('Tab and Shift+Tab move between login fields on macOS',
      (tester) async {
    await tester.pumpWidget(
      BlocProvider<ServerInfoCubit>(
        create: (_) => _ConnectedServer(),
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.byType(EditableText);
    expect(fields, findsNWidgets(2));
    final username = tester.widget<EditableText>(fields.first);
    final password = tester.widget<EditableText>(fields.last);
    expect(password.obscureText, isTrue);
    await tester.enterText(fields.first, 'example');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(password.focusNode.hasFocus, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(username.focusNode.hasFocus, isTrue);
    expect(username.controller.text, 'example');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
