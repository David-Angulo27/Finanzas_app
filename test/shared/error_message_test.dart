import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/shared/widgets/dialogs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('los errores propios dicen su mensaje', () {
    expect(errorMessage(const DomainException('Sin saldo.')), 'Sin saldo.');
  });

  test('un error inesperado se resume, sin el detalle técnico', () {
    final message = errorMessage(
      StateError('MobileScannerBarcodeException(algo muy largo y técnico)'),
    );
    expect(message, unexpectedErrorMessage);
    expect(message, isNot(contains('Exception')));
  });
}
