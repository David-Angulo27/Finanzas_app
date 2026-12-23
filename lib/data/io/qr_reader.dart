import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../domain/errors.dart';

/// Lee los códigos QR de una imagen guardada, en el teléfono y sin internet
/// (ML Kit dentro de la app, D102). Las pruebas lo sustituyen.
abstract interface class QrReader {
  /// Deja listo el lector antes de abrir la cámara.
  Future<void> prepare();

  /// El texto de cada QR que encuentra en la imagen de [path].
  Future<List<String>> readImage(String path);
}

final class MlKitQrReader implements QrReader {
  const MlKitQrReader();

  static const _formats = [BarcodeFormat.qrCode];
  static const _channel = MethodChannel('finanzas/security');

  /// ML Kit no arranca con la app (D66): se arranca aquí, al usarlo.
  @override
  Future<void> prepare() async {
    try {
      await _channel.invokeMethod<void>('prepareScanner');
    } on MissingPluginException {
      // Sin el lado nativo (pruebas, escritorio) no hay nada que arrancar.
    } on PlatformException {
      // Si no arrancó, la lectura lo dirá; esto no debe impedir intentarla.
    }
  }

  @override
  Future<List<String>> readImage(String path) async {
    await prepare();
    final controller = MobileScannerController(
      autoStart: false,
      formats: _formats,
    );
    try {
      final capture = await controller.analyzeImage(path, formats: _formats);
      return [
        for (final b in capture?.barcodes ?? const <Barcode>[])
          if (b.rawValue case final raw? when raw.isNotEmpty) raw,
      ];
    } on Object catch (e) {
      // MobileScannerException, MobileScannerBarcodeException (no es de la
      // misma familia), PlatformException o UnsupportedError: todos se ven
      // igual para la persona.
      if (e is Error && e is! UnsupportedError) rethrow;
      throw const DomainException('No se pudo leer esa imagen.');
    } finally {
      await controller.dispose();
    }
  }
}
