import 'package:flutter_test/flutter_test.dart';
import 'package:photosync/kicad.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('wildcard matching follows ki_fp_filters syntax', () {
    expect(KicadDataset.matchesPattern('R_0805_2012Metric', 'R_*'), isTrue);
    expect(KicadDataset.matchesPattern('C_0805_2012Metric', 'R_*'), isFalse);
    expect(
      KicadDataset.matchesPattern('R_0805_2012Metric_HandSolder', 'R_?8*'),
      isTrue,
    );
    expect(KicadDataset.matchesPattern('anything', ''), isFalse);
  });

  test('variant detection', () {
    expect(KicadDataset.isVariant('R_0805_2012Metric_HandSolder'), isTrue);
    expect(
      KicadDataset.isVariant('R_0805_2012Metric_Pad1.20x1.40mm_HandSolder'),
      isTrue,
    );
    expect(KicadDataset.isVariant('R_0805_2012Metric'), isFalse);
  });

  test('bundled dataset loads and filters footprints', () async {
    final dataset = await KicadDataset.load();

    final resistors = dataset.symbolsFor(ComponentType.resistor);
    final capacitors = dataset.symbolsFor(ComponentType.capacitor);
    expect(resistors, isNotEmpty);
    expect(capacitors, isNotEmpty);
    expect(dataset.symbolsFor(ComponentType.other), isEmpty);

    final r = resistors.firstWhere((s) => s.name == 'R');
    expect(r.fpFilters, contains('R_*'));

    final footprints = dataset.footprintsFor(r);
    expect(footprints, isNotEmpty);
    expect(footprints.every((f) => f.name.startsWith('R_')), isTrue);
    expect(footprints.any((f) => f.name.contains('_HandSolder')), isFalse);
    expect(footprints.any((f) => f.name.contains('_Pad')), isFalse);

    final withVariants = dataset.footprintsFor(r, includeVariants: true);
    expect(withVariants.length, greaterThan(footprints.length));
    expect(withVariants.any((f) => f.name.contains('_HandSolder')), isTrue);

    final c = capacitors.firstWhere((s) => s.name == 'C');
    final cFootprints = dataset.footprintsFor(c);
    expect(cFootprints, isNotEmpty);
    expect(cFootprints.every((f) => f.name.startsWith('C_')), isTrue);
    expect(
      cFootprints.any((f) => f.library.startsWith('Capacitor_')),
      isTrue,
    );
  });

  test('picker lists symbols filtered by component type', () async {
    final dataset = await KicadDataset.load();

    final resistors = dataset.symbolsForPicker(ComponentType.resistor);
    expect(resistors, isNotEmpty);
    expect(resistors.every((s) => s.type == 'resistor'), isTrue);
    expect(resistors.map((s) => s.displayName), contains('Device:R'));

    final capacitors = dataset.symbolsForPicker(ComponentType.capacitor);
    expect(capacitors, isNotEmpty);
    expect(capacitors.every((s) => s.type == 'capacitor'), isTrue);

    final others = dataset.symbolsForPicker(ComponentType.other);
    expect(others, isNotEmpty);
    expect(
      others.every((s) => s.type != 'resistor' && s.type != 'capacitor'),
      isTrue,
    );
    expect(others.map((s) => s.displayName), contains('Device:Crystal'));
    expect(others.map((s) => s.displayName), isNot(contains('Device:R')));
    expect(others.map((s) => s.displayName), isNot(contains('Device:C')));

    expect(dataset.symbols.length, greaterThan(10000));
    expect(dataset.footprints.length, greaterThan(10000));

    expect(dataset.symbolByDisplayName('Device:R')?.name, 'R');
    expect(dataset.symbolByDisplayName('Device:Nope'), isNull);
  });

  test('picker lists footprints following the selected symbol', () async {
    final dataset = await KicadDataset.load();

    final r = dataset.symbolByDisplayName('Device:R');
    expect(r, isNotNull);
    final rFootprints =
        dataset.footprintsForPicker(ComponentType.resistor, symbol: r);
    expect(rFootprints, isNotEmpty);
    expect(
      rFootprints.every((f) => KicadDataset.matchesAny(f.name, r!.fpFilters)),
      isTrue,
    );
    expect(rFootprints.any((f) => KicadDataset.isVariant(f.name)), isFalse);

    final c = dataset.symbolByDisplayName('Device:C');
    expect(c, isNotNull);
    final cFootprints =
        dataset.footprintsForPicker(ComponentType.capacitor, symbol: c);
    expect(cFootprints, isNotEmpty);
    expect(
      cFootprints.every((f) => KicadDataset.matchesAny(f.name, c!.fpFilters)),
      isTrue,
    );

    // Without a symbol the list falls back to the type's name filters.
    final byType = dataset.footprintsForPicker(ComponentType.resistor);
    expect(byType, isNotEmpty);
    expect(
      byType.every((f) => KicadDataset.matchesAny(
          f.name, KicadDataset.resistorFootprintFilters)),
      isTrue,
    );

    final otherFootprints = dataset.footprintsForPicker(ComponentType.other);
    expect(otherFootprints, isNotEmpty);
    expect(
      otherFootprints.every((f) =>
          !f.name.startsWith('R_') &&
          !f.name.startsWith('C_') &&
          !f.name.startsWith('CP_')),
      isTrue,
    );
    expect(
      otherFootprints.any((f) => KicadDataset.isVariant(f.name)),
      isFalse,
    );
  });
}
