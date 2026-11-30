import 'package:finanzas_app/data/io/native_channel.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('finanzas/prueba');

  test('sin lado nativo, un mensaje claro en vez de un error técnico', () {
    expect(
      callNative<String>(channel, 'pickBackup'),
      throwsA(
        isA<DomainException>().having(
          (e) => e.message,
          'message',
          'Esta función todavía no está disponible en este teléfono.',
        ),
      ),
    );
  });

  test('con lado nativo, devuelve su respuesta', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return {'name': 'recibo.pdf', 'method': call.method};
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    expect(await callNativeMap(channel, 'pickAttachment'), {
      'name': 'recibo.pdf',
      'method': 'pickAttachment',
    });
  });
}
