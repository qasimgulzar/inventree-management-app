import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosync/add_part_screen.dart';
import 'package:photosync/api.dart';
import 'package:photosync/kicad.dart';
import 'package:photosync/settings.dart';

void main() {
  const settings = AppSettings(
    baseUrl: 'https://example.test',
    token: 'dummy',
  );

  late KicadDataset dataset;
  late List<ParameterTemplate> templates;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dataset = await KicadDataset.load();
    templates = [
      ParameterTemplate.fromJson({
        'pk': 1,
        'name': 'Symbol',
        'model_type': 'part',
        'description': 'KiCad symbol (Library:Symbol)',
      }),
      ParameterTemplate.fromJson({
        'pk': 2,
        'name': 'Footprint',
        'model_type': 'part',
        'description': 'KiCad footprint (Library:Footprint)',
      }),
      ParameterTemplate.fromJson({
        'pk': 3,
        'name': 'Value',
        'model_type': 'part',
        'description': 'Value shown on the KiCad schematic',
      }),
    ];
  });

  Widget buildScreen() => MaterialApp(
        home: AddPartScreen(
          settings: settings,
          partsApi: PartsApi(settings),
          initialTemplates: templates,
          initialDataset: dataset,
        ),
      );

  testWidgets('Add part requires a name', (tester) async {
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    expect(find.text('Add part'), findsOneWidget);
    expect(find.text('Save part'), findsOneWidget);
    expect(find.text('No category'), findsOneWidget);

    await tester.tap(find.text('Save part'));
    await tester.pump();

    expect(find.text('Name is required'), findsOneWidget);
  });

  testWidgets('Symbol and Footprint use type-filtered dropdowns',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    expect(find.text('Symbol'), findsOneWidget);
    expect(find.text('Footprint'), findsOneWidget);
    expect(find.text('Value'), findsOneWidget);
    expect(find.text('Device:R'), findsNothing);

    await tester.tap(find.text('Resistor'));
    await tester.pumpAndSettle();

    expect(find.text('Device:R'), findsOneWidget);

    await tester.tap(find.text('Capacitor'));
    await tester.pumpAndSettle();

    expect(find.text('Device:C'), findsOneWidget);
    expect(find.text('Device:R'), findsNothing);

    await tester.tap(find.text('Resistor'));
    await tester.pumpAndSettle();

    expect(find.text('Device:R'), findsOneWidget);

    await tester.tap(find.text('Device:R'));
    await tester.pumpAndSettle();

    expect(find.text('Device:R_45deg'), findsOneWidget);
    expect(find.text('Device:C'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Enter manually…'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enter manually…'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Custom:Thing',
    );
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();

    expect(find.text('Custom:Thing'), findsOneWidget);

    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();

    // Other lists every non-R/C symbol, so the custom value is preserved
    // without falling back to manual entry.
    expect(find.text('No matching options — enter manually'), findsNothing);
    expect(find.text('Custom:Thing'), findsOneWidget);

    await tester.tap(find.text('Custom:Thing'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      ),
      'Device:Crystal',
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'Device:Crystal'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, 'Device:Crystal'));
    await tester.pumpAndSettle();

    expect(find.text('Device:Crystal'), findsOneWidget);
    expect(find.text('Custom:Thing'), findsNothing);
  });
}
