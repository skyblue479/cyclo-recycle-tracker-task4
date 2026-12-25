import 'dart:ui' show Size;

import 'package:cyclo_recycle_tracker/main.dart';
import 'package:cyclo_recycle_tracker/models/user.dart';
import 'package:cyclo_recycle_tracker/services/in_memory_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show ElevatedButton, MaterialApp, NavigationBar, NavigationRail, TextFormField;

void main() {
  testWidgets('CYCLO opens the user authentication screen', (tester) async {
    await tester.pumpWidget(const CycloApp());
    expect(find.text('CYCLO'), findsOneWidget);
    expect(find.text('Recycle more. Earn more. Live greener.'), findsOneWidget);
  });

  testWidgets('registered users can sign in from repository accounts', (tester) async {
    final repository = InMemoryCycloRepository();
    const user = CycloUser(
      fullName: 'Test User',
      username: 'saved-user',
      email: 'saved@example.test',
      password: 'test-password-123',
    );
    await repository.createUser(user);

    CycloUser? authenticatedUser;
    await tester.pumpWidget(
      MaterialApp(
        home: CycloAuthScreen(
          accounts: const {},
          repository: repository,
          onAuthenticated: (value) async {
            authenticatedUser = value;
          },
        ),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'saved-user');
    await tester.enterText(fields.at(1), 'test-password-123');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();

    expect(authenticatedUser?.username, 'saved-user');
  });

  testWidgets('desktop layout uses a navigation rail', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigation(
          repository: InMemoryCycloRepository(),
          user: const CycloUser(
            fullName: 'Desktop Test',
            username: 'desktop-test',
            email: 'desktop@example.test',
            password: 'not-used',
          ),
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

}
