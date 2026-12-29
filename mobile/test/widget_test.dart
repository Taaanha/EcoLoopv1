import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/main.dart';
import 'package:mobile/screens/sign_in_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('EcoLoop opens the responsive demo shell', (tester) async {
    await tester.pumpWidget(const EcoLoopApp());
    expect(find.text('EcoLoop'), findsOneWidget);
    expect(find.text('DEMO'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Waste'), findsOneWidget);
    expect(find.text('Analytics'), findsOneWidget);
    expect(find.text('Twin'), findsOneWidget);
    expect(find.text('Community'), findsOneWidget);
  });

  testWidgets('sign-in submits credentials and shows Supabase auth errors', (
    tester,
  ) async {
    var submittedBody = '';
    final client = SupabaseClient(
      'https://demo.supabase.co',
      'sb_publishable_test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        submittedBody = request.body;
        return http.Response('{"msg":"Invalid login credentials"}', 400);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: SignInScreen(client: client)));
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'member@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(submittedBody, contains('member@example.com'));
    expect(find.text('Invalid login credentials'), findsOneWidget);
  });
}
