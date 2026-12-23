import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;

import '../../../app/di.dart';
import '../../../core/money/currency.dart';
import '../../../data/io/attachment_picker.dart';
import '../../../data/io/qr_reader.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/errors.dart';
import '../../../domain/invoices/dian_invoice.dart';
import '../../../domain/invoices/receipt_reader.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../permissions/permission_flow.dart';
import '../../permissions/permission_texts.dart';

/// De dónde sale la imagen que se lee.
enum _Source { camera, gallery, files }

/// Lo leído: una factura electrónica (D102) o un recibo sin QR (D103), con el
/// archivo que la persona eligió, que se sugiere como comprobante.
final class InvoiceScan {
  const InvoiceScan(DianInvoice this.invoice, {this.file}) : receipt = null;

  /// Un recibo o un pantallazo sin QR, leído con su texto (D103).
  const InvoiceScan.receipt(ReceiptRead this.receipt, {this.file})
    : invoice = null;

  final DianInvoice? invoice;
  final ReceiptRead? receipt;
  final AttachmentFile? file;
}

/// Abre el escáner de facturas (D102). La cámara se pide aquí si falta; sin
/// ella, se puede elegir una imagen o el PDF de la factura.
Future<InvoiceScan?> scanInvoice(BuildContext context) async {
  // Sin cámara, el escáner abre en modo archivo y lo explica él mismo.
  final camera = await requestCameraAccess(
    context,
    PermissionTexts.cameraForScan,
    notifyDenied: false,
  );
  if (!context.mounted) return null;
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await container.read(qrReaderProvider).prepare();
  } on PlatformException {
    // Sin el lector, la cámara muestra su error y quedan la galería y los
    // archivos.
  }
  if (!context.mounted) return null;
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<InvoiceScan>(
      fullscreenDialog: true,
      builder: (_) => InvoiceScannerPage(camera: camera),
    ),
  );
}

/// La cámara ocupa toda la pantalla, por eso no usa PageListView (D102).
class InvoiceScannerPage extends ConsumerStatefulWidget {
  const InvoiceScannerPage({required this.camera, super.key});

  /// Si hay permiso de cámara.
  final bool camera;

  @override
  ConsumerState<InvoiceScannerPage> createState() => _InvoiceScannerState();
}

class _InvoiceScannerState extends ConsumerState<InvoiceScannerPage> {
  /// Páginas de un PDF en las que se busca el QR.
  static const _pdfPages = 3;

  late final _controller = widget.camera
      ? MobileScannerController(
          formats: const [BarcodeFormat.qrCode],
          detectionSpeed: DetectionSpeed.noDuplicates,
          // Acerca solo los QR pequeños, como los de un tiquete (Android).
          autoZoom: true,
        )
      : null;
  bool _done = false;
  bool _busy = false;
  String? _hint;

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || _busy) return;
    for (final b in capture.barcodes) {
      if (DianQr.parse(b.rawValue ?? '') case final invoice?) {
        return _finish(InvoiceScan(invoice));
      }
    }
    if (capture.barcodes.isNotEmpty) {
      setState(() => _hint = 'Ese código QR no es de una factura electrónica.');
    }
  }

  void _finish(InvoiceScan scan) {
    _done = true;
    unawaited(HapticFeedback.selectionClick());
    Navigator.of(context).pop(scan);
  }

  /// Busca la factura o el recibo en una foto del recibo (cámara del
  /// teléfono), una foto o un pantallazo de la galería (selector de fotos, sin
  /// permisos) o un archivo.
  Future<void> _pick(_Source source) async {
    // La foto del recibo usa la cámara: se pide aquí si falta.
    if (source == _Source.camera &&
        !await requestCameraAccess(context, PermissionTexts.cameraForPhoto)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _hint = null;
    });
    // La cámara se suelta mientras el selector está abierto.
    await _controller?.stop();
    String? hint;
    try {
      final picker = ref.read(attachmentPickerProvider);
      final picked = switch (source) {
        _Source.camera => await picker.takePhoto(),
        _Source.gallery => await picker.pickPhotos(),
        _Source.files => await picker.pickFiles(),
      };
      final file = picked.files.firstOrNull;
      for (final extra in picked.files.skip(1)) {
        discardFile(extra);
      }
      if (file == null) {
        hint = picked.problem;
      } else {
        final InvoiceScan? scan;
        try {
          scan = await _read(file);
        } on Object {
          discardFile(file);
          rethrow;
        }
        if (scan != null) return _finish(scan);
        discardFile(file);
        hint = 'No encontramos los datos de una factura o un recibo ahí.';
      }
    } on Object catch (e) {
      hint = errorMessage(e);
    } finally {
      if (mounted && !_done) {
        setState(() {
          _busy = false;
          _hint = hint;
        });
        await _controller?.start();
      }
    }
  }

  /// Primero el QR de la DIAN; si no está, el texto (D103). De un PDF se miran
  /// sus primeras páginas (el texto, solo de la primera), que se borran al
  /// terminar.
  Future<InvoiceScan?> _read(AttachmentFile file) async {
    final pages = <File>[];
    try {
      final qr = ref.read(qrReaderProvider);
      String? first;
      if (file.kind == AttachmentKind.image) {
        first = file.path;
        if (await _invoiceIn(qr, file.path) case final invoice?) {
          return InvoiceScan(invoice, file: file);
        }
      } else if (file.mimeType == AttachmentRules.pdf) {
        final tools = ref.read(attachmentToolsProvider);
        final count = math.min(await tools.pdfPageCount(file.path), _pdfPages);
        final dir = await ref.read(cacheDirectoryProvider)();
        for (var i = 0; i < count; i++) {
          final page = File(p.join(dir.path, 'factura-qr', 'pagina-$i.jpg'));
          pages.add(page);
          await page.parent.create(recursive: true);
          await page.writeAsBytes(
            await tools.pdfPage(file.path, i, 1600),
            flush: true,
          );
          first ??= page.path;
          if (await _invoiceIn(qr, page.path) case final invoice?) {
            return InvoiceScan(invoice, file: file);
          }
        }
      }
      if (first == null) return null;
      final lines = await ref.read(textReaderProvider).readImage(first);
      final main =
          ref.read(profileProvider).value?.mainCurrencyCode ??
          Currencies.cop.code;
      final receipt = ReceiptReader.read(
        ReceiptText.rows(lines),
        main: Currencies.byCode(main),
        now: ref.read(clockProvider).now(),
      );
      return receipt == null ? null : InvoiceScan.receipt(receipt, file: file);
    } finally {
      for (final page in pages) {
        if (page.existsSync()) await page.delete();
      }
    }
  }

  /// La factura del QR de la imagen. Si el lector de QR no puede con ella
  /// (pasa con algunos pantallazos), se sigue con el texto.
  static Future<DianInvoice?> _invoiceIn(QrReader qr, String path) async {
    final List<String> codes;
    try {
      codes = await qr.readImage(path);
    } on DomainException {
      return null;
    }
    for (final code in codes) {
      if (DianQr.parse(code) case final invoice?) return invoice;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = _controller;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: controller == null ? scheme.surface : scheme.scrim,
      appBar: GlassAppBar(
        title: const Text('Factura o recibo'),
        actions: [
          if (controller != null)
            ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, state, _) =>
                  state.torchState == TorchState.unavailable
                  ? const SizedBox.shrink()
                  : IconButton(
                      key: const Key('scan-torch'),
                      tooltip: 'Linterna',
                      isSelected: state.torchState == TorchState.on,
                      icon: const Icon(Icons.flashlight_off_outlined),
                      selectedIcon: const Icon(Icons.flashlight_on),
                      onPressed: () => unawaited(controller.toggleTorch()),
                    ),
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null) ...[
            MobileScanner(
              controller: controller,
              onDetect: _onDetect,
              tapToFocus: true,
              errorBuilder: (context, _) => const _NoCamera(
                message:
                    'No se pudo abrir la cámara. Elige una foto, un pantallazo '
                    'o el PDF de la factura.',
              ),
            ),
            const IgnorePointer(child: _Viewfinder()),
          ] else
            const _NoCamera(
              message:
                  'Sin la cámara, elige una foto, un pantallazo o el PDF de la '
                  'factura.',
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _BottomPanel(
              camera: controller != null,
              hint: _hint,
              busy: _busy,
              onCamera: () => unawaited(_pick(_Source.camera)),
              onPhotos: () => unawaited(_pick(_Source.gallery)),
              onFiles: () => unawaited(_pick(_Source.files)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Oscurece alrededor del recuadro donde va el QR.
class _Viewfinder extends StatelessWidget {
  const _Viewfinder();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _ViewfinderPainter(
        shade: scheme.scrim.withValues(alpha: 0.55),
        accent: scheme.primary,
      ),
    );
  }
}

class _ViewfinderPainter extends CustomPainter {
  const _ViewfinderPainter({required this.shade, required this.accent});

  final Color shade;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width * 0.72, 300.0);
    final center = Offset(size.width / 2, size.height * 0.42);
    final window = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: side, height: side),
      const Radius.circular(28),
    );
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(window),
      ),
      Paint()..color = shade,
    );
    // Esquinas.
    final corner = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    const arm = 36.0;
    final r = window.outerRect;
    for (final (x, y, dx, dy) in [
      (r.left, r.top, 1.0, 1.0),
      (r.right, r.top, -1.0, 1.0),
      (r.left, r.bottom, 1.0, -1.0),
      (r.right, r.bottom, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * arm)
          ..lineTo(x, y + dy * 20)
          ..quadraticBezierTo(x, y, x + dx * 20, y)
          ..lineTo(x + dx * arm, y),
        corner,
      );
    }
  }

  @override
  bool shouldRepaint(_ViewfinderPainter old) =>
      old.shade != shade || old.accent != accent;
}

class _NoCamera extends StatelessWidget {
  const _NoCamera({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 160),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.receipt_long_outlined,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                message,
                key: const Key('scan-no-camera'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.camera,
    required this.hint,
    required this.busy,
    required this.onCamera,
    required this.onPhotos,
    required this.onFiles,
  });

  final bool camera;
  final String? hint;
  final bool busy;
  final VoidCallback onCamera;
  final VoidCallback onPhotos;
  final VoidCallback onFiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      minimum: const EdgeInsets.all(16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                camera
                    ? 'Apunta al código QR de la factura'
                    : 'Elige la factura o el recibo',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Sin QR, toma una foto del recibo o elige un pantallazo o un '
                'PDF. Se lee en tu teléfono, sin internet, y revisas el gasto '
                'antes de guardarlo.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (camera) ...[
                const SizedBox(height: 12),
                Row(
                  key: const Key('scan-paper-tip'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'En facturas de papel, el QR debe verse nítido: si está '
                        'borroso, gastado o muy pequeño, puede no leerse. '
                        'Acércalo, toca para enfocar o enciende la linterna.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (hint case final hint?) ...[
                const SizedBox(height: 12),
                Text(
                  hint,
                  key: const Key('scan-hint'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (busy)
                const Center(
                  child: SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else ...[
                FilledButton.tonalIcon(
                  key: const Key('scan-take-photo'),
                  onPressed: onCamera,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Foto del recibo'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const Key('scan-pick-photo'),
                        onPressed: onPhotos,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Galería'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const Key('scan-pick-file'),
                        onPressed: onFiles,
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Archivo o PDF'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
