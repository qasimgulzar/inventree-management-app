import 'package:flutter_test/flutter_test.dart';
import 'package:photosync/api.dart';

void main() {
  group('Part.fromJson', () {
    test('parses stock fields and units', () {
      final p = Part.fromJson({
        'pk': 7,
        'name': 'Bolt',
        'in_stock': 12,
        'stock_item_count': 3,
        'units': 'pcs',
      });
      expect(p.inStock, 12);
      expect(p.stockItemCount, 3);
      expect(p.stockLabel, '12 pcs in stock');
    });

    test('defaults stock to zero when absent', () {
      final p = Part.fromJson({'pk': 1, 'name': 'Nut'});
      expect(p.inStock, 0);
      expect(p.stockItemCount, 0);
      expect(p.stockLabel, 'Out of stock');
    });

    test('formats fractional and integer quantities', () {
      expect(Part.formatQuantity(10), '10');
      expect(Part.formatQuantity(2.5), '2.5');
      expect(Part.formatQuantity(1.25), '1.25');
      expect(Part.formatQuantity(1.20), '1.2');
    });
  });

  group('ParameterTemplate.fromJson', () {
    Map<String, dynamic> base({Object? choices}) => {
          'pk': 3,
          'name': 'Tolerance',
          'model_type': 'part',
          if (choices != null) 'choices': choices,
        };

    test('parses choices as a list', () {
      final t = ParameterTemplate.fromJson(base(choices: ['1%', '5%']));
      expect(t.choices, ['1%', '5%']);
      expect(t.isPartTemplate, isTrue);
    });

    test('tolerates choices as a JSON string', () {
      final t = ParameterTemplate.fromJson(base(choices: '["1%", "5%"]'));
      expect(t.choices, ['1%', '5%']);
    });

    test('tolerates choices as a plain string', () {
      final t = ParameterTemplate.fromJson(base(choices: '1%'));
      expect(t.choices, ['1%']);
    });

    test('empty or absent choices', () {
      expect(ParameterTemplate.fromJson(base(choices: '')).choices, isEmpty);
      expect(ParameterTemplate.fromJson(base()).choices, isEmpty);
    });

    test('flags non-part templates', () {
      final t = ParameterTemplate.fromJson({
        'pk': 4,
        'name': 'Location',
        'model_type': 'stockitem',
      });
      expect(t.isPartTemplate, isFalse);
    });
  });
}
