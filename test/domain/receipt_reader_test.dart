import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/invoices/receipt_reader.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
final now = DateTime(2026, 12, 23, 10);

ReceiptRead? read(List<String> rows) =>
    ReceiptReader.read(rows, main: Currencies.cop, now: now);

// Recibos de ejemplo (inventados).
void main() {
  group('filas', () {
    TextLine line(String t, int left, int top, {int height = 20}) => TextLine(
      t,
      left: left,
      top: top,
      right: left + 100,
      bottom: top + height,
    );

    test('une lo que está a la misma altura, de izquierda a derecha', () {
      final rows = ReceiptText.rows([
        line(r'$45.900', 300, 102),
        line('TOTAL', 10, 100),
        line('SUPERMERCADO EL BARRIO', 10, 10),
        line('IVA', 10, 70),
        line(r'$7.329', 300, 71),
      ]);
      expect(rows, [
        'SUPERMERCADO EL BARRIO',
        r'IVA  $7.329',
        r'TOTAL  $45.900',
      ]);
    });

    test('las líneas vacías no cuentan', () {
      expect(ReceiptText.rows([line('  ', 0, 0)]), isEmpty);
    });
  });

  group('tiquete', () {
    final ticket = [
      'SUPERMERCADO EL BARRIO S.A.S',
      'NIT 900.123.456-7',
      'CRA 10 # 20-30 TEL 6011234567',
      'FACTURA POS No. 12345',
      'FECHA: 21/12/2026 HORA: 18:40',
      r'LECHE ENTERA 1L        2   $9.800',
      r'PAN TAJADO             1   $6.500',
      r'SUBTOTAL                  $38.571',
      r'IVA 19%                    $7.329',
      r'TOTAL                     $45.900',
      r'EFECTIVO                  $50.000',
      r'CAMBIO                     $4.100',
      'GRACIAS POR SU COMPRA',
    ];

    test('lee el total, no el subtotal, el efectivo ni el cambio', () {
      final r = read(ticket)!;
      expect(r.kind, ReceiptKind.receipt);
      expect(r.amount, cop(45900));
      expect(r.isIncome, isFalse);
    });

    test('lee la fecha, el NIT y el comercio', () {
      final r = read(ticket)!;
      expect(r.date, LocalDate(2026, 12, 21));
      expect(r.nit, '900123456');
      expect(r.merchant, 'Supermercado El Barrio S.A.S');
    });

    test('"total a pagar" manda sobre otro "total"', () {
      final r = read([
        'DROGUERIA LA SALUD',
        r'TOTAL ITEMS 3',
        r'TOTAL BRUTO $20.000',
        r'DESCUENTO $2.000',
        r'TOTAL A PAGAR $18.000',
      ])!;
      expect(r.amount, cop(18000));
    });

    test('el valor puede estar en la fila siguiente', () {
      final r = read([
        'RESTAURANTE LA ESQUINA',
        'NIT 800200300',
        'TOTAL',
        '32.500',
      ])!;
      expect(r.amount, cop(32500));
    });

    test('sin "total" no adivina el valor', () {
      final r = read(['TIENDA DON PEPE', 'NIT 1020304050', r'ARROZ $3.200'])!;
      expect(r.amount, isNull);
      expect(r.nit, '1020304050');
      expect(r.merchant, 'Tienda Don Pepe');
    });

    test('una fecha imposible se ignora', () {
      final r = read([
        'TIENDA',
        'NIT 900123456',
        'FECHA 01/01/2020',
        'TOTAL 5.000',
      ])!;
      expect(r.date, isNull);
    });
  });

  group('pantallazos', () {
    test('Nequi: un envío es un gasto, con su valor y a quién', () {
      final r = read([
        '¡Listo!',
        'Enviaste',
        r'$ 25.000',
        'a Pedro Pérez',
        '22 de diciembre de 2026 a las 7:15 p. m.',
        'Referencia M1234567',
      ])!;
      expect(r.kind, ReceiptKind.transfer);
      expect(r.isIncome, isFalse);
      expect(r.amount, cop(25000));
      expect(r.date, LocalDate(2026, 12, 22));
    });

    test('Nequi: el nombre va después de "Para" o "¿A quién?"', () {
      final sent = read([
        '¡Envío exitoso!',
        'Para',
        'PEDRO PEREZ',
        '¿Cuánto?',
        r'$ 20.000,00',
        'Referencia',
        'M1234567',
      ])!;
      expect(sent.amount, cop(20000));
      expect(sent.merchant, 'Pedro Perez');

      final paid = read([
        'Pago exitoso',
        '¿A quién?',
        'TIENDA LA ESQUINA',
        '¿Cuánto?',
        r'$ 35.500,00',
      ])!;
      expect(paid.amount, cop(35500));
      expect(paid.merchant, 'Tienda La Esquina');
    });

    test('sin el signo de pesos también se lee el valor', () {
      final r = read([
        'Envío realizado',
        'Para',
        'Ana',
        '¿Cuánto?',
        '20.000,00',
      ])!;
      expect(r.kind, ReceiptKind.transfer);
      expect(r.amount, cop(20000));
    });

    test('un retiro en cajero no es un gasto: pasa a efectivo', () {
      final r = read([
        'Nequi',
        'Retiro exitoso',
        'Sacaste plata en cajero',
        '¿Cuánto?',
        r'$ 50.000,00',
        'Retiro en cajero',
      ])!;
      expect(r.kind, ReceiptKind.transfer);
      expect(r.isWithdrawal, isTrue);
      expect(r.isIncome, isFalse);
      expect(r.amount, cop(50000));
      expect(r.merchant, 'Retiro en cajero');
      expect(r.wallet, 'Nequi');
    });

    test(
      '"Retiro en cajero" manda aunque antes diga "pago" o "movimiento"',
      () {
        final r = read([
          'Detalle del movimiento',
          'Pago de servicios no',
          'Nequi',
          r'$ 50.000,00',
          'Retiro en cajero',
          '23 de diciembre de 2026',
        ])!;
        expect(r.isWithdrawal, isTrue);
        expect(r.isIncome, isFalse);
        expect(r.amount, cop(50000));
        expect(r.merchant, 'Retiro en cajero');
      },
    );

    test('Daviplata: lo recibido es un ingreso', () {
      final r = read(['DaviPlata', r'Recibiste $120.000', 'de Ana Gómez'])!;
      expect(r.kind, ReceiptKind.transfer);
      expect(r.isIncome, isTrue);
      expect(r.amount, cop(120000));
    });
  });

  test('una imagen sin datos de un pago no llena nada', () {
    expect(read(const []), isNull);
    expect(read(['12345', '---']), isNull);
  });
}
