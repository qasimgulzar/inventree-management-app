import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:photosync/login_screen.dart';
import 'package:photosync/server_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('saved hosts fill the URL field without filling credentials',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final registry = ServerRegistry(
      servers: const [
        SavedServer(baseUrl: 'https://a.example.com', token: 'token-a'),
      ],
      knownHosts: const [
        'https://a.example.com',
        'https://other.example.com',
      ],
      activeUrl: 'https://a.example.com',
    );

    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(registry: registry, isFirstRun: true),
    ));
    await tester.pump();

    final dnsButton = find.byIcon(Icons.dns_outlined);
    expect(dnsButton, findsOneWidget);
    await tester.tap(dnsButton);
    await tester.pumpAndSettle();

    expect(find.text('https://other.example.com'), findsOneWidget);
    await tester.tap(find.text('https://other.example.com'));
    await tester.pumpAndSettle();

    final urlField = tester.widget<EditableText>(
        find.byType(EditableText).first);
    expect(urlField.controller.text, 'https://other.example.com');

    final usernameField = tester.widget<EditableText>(
        find.byType(EditableText).at(1));
    expect(usernameField.controller.text, isEmpty);

    final passwordField = tester.widget<EditableText>(
        find.byType(EditableText).at(2));
    expect(passwordField.controller.text, isEmpty);
  });
}
