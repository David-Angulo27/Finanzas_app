import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/invoices/dian_invoice.dart';
import 'package:finanzas_app/domain/invoices/invoice_repository.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

// Datos de ejemplo (no son facturas reales).
const _cufe =
    '941cf36af62dbbc06f105d2a80e9bfe683a90e84960eae4d351cc3afbe8f848c26c39bac4fbc80fa254824c6369ea694';

void main() {
  test('lee una factura completa, campo por campo', () {
    final invoice = DianQr.parse('''
NumFac: SETP990000002
FecFac: 2026-12-21
HorFac: 07:46:23-05:00
NitFac: 900123456
DocAdq: 1020304050
ValFac: 1500000.00
ValIva: 285000.00
ValOtroIm: 0.00
ValTolFac: 1785000.00
CUFE: $_cufe
QRCode: https://catalogo-vpfe.dian.gov.co/document/searchqr?documentkey=$_cufe
''')!;
    expect(invoice.number, 'SETP990000002');
    expect(invoice.nit, '900123456');
    expect(invoice.buyerId, '1020304050');
    expect(invoice.date, LocalDate(2026, 12, 21));
    expect(invoice.time, '07:46:23-05:00');
    expect(invoice.subtotal, const Money(150000000, 'COP'));
    expect(invoice.tax, const Money(28500000, 'COP'));
    expect(invoice.total, const Money(178500000, 'COP'));
    expect(invoice.cufe, _cufe);
    expect(invoice.hasAmount, isTrue);
  });

  test('los campos pueden venir seguidos y en otro orden', () {
    final invoice = DianQr.parse(
      'NumFac:FE1234 FecFac:20261130 NitFac:800.200.300-1 '
      'ValTolFac:45.900,00 CUFE:${_cufe.toUpperCase()}',
    )!;
    expect(invoice.number, 'FE1234');
    expect(invoice.date, LocalDate(2026, 11, 30));
    expect(invoice.nit, '800200300');
    expect(invoice.total, const Money(4590000, 'COP'));
    expect(invoice.cufe, _cufe);
  });

  test('sin total, lo suma del valor y los impuestos', () {
    final invoice = DianQr.parse(
      'NitFac: 900123456\nValFac: 10000.00\nValIva: 1900.00\n'
      'ValOtroIm: 800.00\nCUFE: $_cufe',
    )!;
    expect(invoice.total, const Money(1270000, 'COP'));
  });

  test('solo el enlace de la DIAN: se sabe la factura, no el valor', () {
    final invoice = DianQr.parse(
      'https://catalogo-vpfe.dian.gov.co/document/searchqr?documentkey=$_cufe',
    )!;
    expect(invoice.cufe, _cufe);
    expect(invoice.total, isNull);
    expect(invoice.hasAmount, isFalse);
    expect(invoice.nit, isNull);
  });

  test('un CUFE antiguo (SHA-1) también sirve', () {
    const old = 'a675432fecc1d537361dcdbdfbd08d6e5283f2bc';
    expect(DianQr.parse('CUFE: $old ValTolFac: 1000')!.cufe, old);
  });

  test('sin CUFE, necesita NIT y valor', () {
    expect(
      DianQr.parse('NitFac: 900123456 ValTolFac: 25000')!.total,
      const Money(2500000, 'COP'),
    );
    expect(DianQr.parse('NitFac: 900123456'), isNull);
    expect(DianQr.parse('ValTolFac: 25000'), isNull);
  });

  test('otros QR no son facturas', () {
    expect(DianQr.parse(''), isNull);
    expect(DianQr.parse('https://www.ejemplo.com/menu'), isNull);
    expect(DianQr.parse('WIFI:S:Casa;T:WPA;P:clave;;'), isNull);
    expect(DianQr.parse('Hola, este es un texto cualquiera'), isNull);
  });

  test('valores en cero o inválidos no llenan el gasto', () {
    final invoice = DianQr.parse('ValTolFac: 0.00 CUFE: $_cufe')!;
    expect(invoice.total, isNull);
    expect(invoice.hasAmount, isFalse);
    expect(DianQr.parse('FecFac: 2026-13-45 CUFE: $_cufe')!.date, isNull);
  });

  test('el NIT descarta el dígito de verificación y lo que no es NIT', () {
    expect(DianQr.parse('NitFac: 900123456-7 CUFE: $_cufe')!.nit, '900123456');
    expect(DianQr.parse('NitFac: 12 CUFE: $_cufe')!.nit, isNull);
  });

  test('los importes con miles y decimales en ambos formatos', () {
    Money? total(String v) => DianQr.parse('ValTolFac: $v CUFE: $_cufe')!.total;
    expect(total('1785000'), const Money(178500000, 'COP'));
    expect(total(r'$ 1,785,000.00'), const Money(178500000, 'COP'));
    expect(total('1.785.000'), const Money(178500000, 'COP'));
    expect(total('1785000.5'), const Money(178500050, 'COP'));
  });

  group('lo que se recuerda de un NIT', () {
    const invoice = DianInvoice(number: 'FE1234', nit: '900123456');

    test('de un recibo sin QR (D103): lo escrito, sin vacíos y corto', () {
      expect(
        InvoiceRules.receiptNameToRemember('  Tienda Don Pepe '),
        'Tienda Don Pepe',
      );
      expect(InvoiceRules.receiptNameToRemember('   '), isNull);
      expect(InvoiceRules.receiptNameToRemember('a' * 80), 'a' * 60);
    });

    test('la clave de la regla y su NIT', () {
      expect(InvoiceRules.ruleKey('900123456'), 'nit:900123456');
      expect(InvoiceRules.isNitKey('nit:900123456'), isTrue);
      expect(InvoiceRules.isNitKey('exito'), isFalse);
      expect(InvoiceRules.nitOf('nit:900123456'), '900123456');
      expect(InvoiceRules.nitOf('exito'), isNull);
    });

    test('la descripción sugerida', () {
      expect(InvoiceRules.descriptionFor(invoice), 'Factura FE1234');
      expect(
        InvoiceRules.descriptionFor(invoice, rememberedName: ' Tienda D1 '),
        'Tienda D1',
      );
      expect(
        InvoiceRules.descriptionFor(const DianInvoice()),
        'Factura electrónica',
      );
    });

    test('solo recuerda un nombre escrito por la persona', () {
      expect(InvoiceRules.nameToRemember(invoice, 'Factura FE1234'), isNull);
      expect(InvoiceRules.nameToRemember(invoice, '   '), isNull);
      expect(InvoiceRules.nameToRemember(invoice, ' Tienda D1 '), 'Tienda D1');
      expect(InvoiceRules.nameToRemember(invoice, 'a' * 80), 'a' * 60);
    });

    test('solo los gastos guardan factura', () {
      final day = LocalDate(2026, 12, 20);
      const money = Money(100, 'COP');
      expect(
        InvoiceRules.accepts(
          ExpenseDraft(
            date: day,
            amount: money,
            accountId: 'a',
            categoryId: 'c',
          ),
        ),
        isTrue,
      );
      expect(
        InvoiceRules.accepts(
          IncomeDraft(
            date: day,
            amount: money,
            accountId: 'a',
            categoryId: 'c',
          ),
        ),
        isFalse,
      );
    });
  });
}
