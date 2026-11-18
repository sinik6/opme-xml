import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opme_frontend/core/utils/formatters.dart';

String _normSpace(String s) => s.replaceAll('\u00A0', ' ');

void main() {
  group('CurrencyFormatter - Precisão Decimal sem inflação 100x (INV-01 / AC-07)', () {
    test('formata strings ISO vindas da API sem multiplicar por 100x', () {
      expect(_normSpace(CurrencyFormatter.format('45000.00')), 'R\$ 45.000,00');
      expect(_normSpace(CurrencyFormatter.format('81.48')), 'R\$ 81,48');
      expect(_normSpace(CurrencyFormatter.format('427.8')), 'R\$ 427,80');
      expect(_normSpace(CurrencyFormatter.format('478391.86')), 'R\$ 478.391,86');
      expect(_normSpace(CurrencyFormatter.format('0.00')), 'R\$ 0,00');
    });

    test('formata strings em formato pt-BR corretamente', () {
      expect(_normSpace(CurrencyFormatter.format('45.000,00')), 'R\$ 45.000,00');
      expect(_normSpace(CurrencyFormatter.format('1.234,56')), 'R\$ 1.234,56');
      expect(_normSpace(CurrencyFormatter.format('81,48')), 'R\$ 81,48');
      expect(_normSpace(CurrencyFormatter.format('R\$ 363.620,90')), 'R\$ 363.620,90');
    });

    test('formata instâncias Decimal, num e null', () {
      expect(
        _normSpace(CurrencyFormatter.format(Decimal.parse('363620.90'))),
        'R\$ 363.620,90',
      );
      expect(_normSpace(CurrencyFormatter.format(1500.75)), 'R\$ 1.500,75');
      expect(_normSpace(CurrencyFormatter.format(null)), 'R\$ 0,00');
    });

    test('parse converte strings ISO e pt-BR para Decimal exato', () {
      expect(CurrencyFormatter.parse('45000.00'), Decimal.parse('45000.00'));
      expect(CurrencyFormatter.parse('81.48'), Decimal.parse('81.48'));
      expect(CurrencyFormatter.parse('45.000,00'), Decimal.parse('45000.00'));
      expect(CurrencyFormatter.parse('R\$ 1.234,56'), Decimal.parse('1234.56'));
      expect(CurrencyFormatter.parse(''), Decimal.zero);
    });

    test('formatForInput preserva casas decimais sem inflar strings ISO', () {
      expect(CurrencyFormatter.formatForInput('81.48'), '81,48');
      expect(CurrencyFormatter.formatForInput('45000.00'), '45.000,00');
      expect(CurrencyFormatter.formatForInput('1.234,56'), '1.234,56');
    });
  });

  group('NumberFormatter & DateFormatter (EC-03)', () {
    test('formatDecimal e formatPercent não inflam strings com ponto decimal', () {
      expect(NumberFormatter.formatDecimal('2.000', decimalDigits: 3), '2,000');
      expect(NumberFormatter.formatDecimal('1.5'), '1,5');
      expect(_normSpace(NumberFormatter.formatPercent('83.14')), '83,14%');
    });

    test('DateFormatter.parse aceita ISO, pt-BR e lida com null/vazio sem exceção', () {
      final iso = DateFormatter.parse('2026-07-06');
      expect(iso, isNotNull);
      expect(iso!.year, 2026);
      expect(iso.month, 7);
      expect(iso.day, 6);

      final ptBr = DateFormatter.parse('06/07/2026');
      expect(ptBr, isNotNull);
      expect(ptBr!.day, 6);
      expect(ptBr.month, 7);
      expect(ptBr.year, 2026);

      expect(DateFormatter.parse(null), isNull);
      expect(DateFormatter.parse(''), isNull);
      expect(DateFormatter.format(null), '');
    });
  });
}
