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
}
