import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;

import '../../../app/di.dart';
import '../../../data/io/attachment_picker.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/invoices/dian_invoice.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../permissions/permission_flow.dart';
import '../../permissions/permission_texts.dart';

/// Lo que se leyó: la factura y, si vino de un archivo, ese archivo, que se
/// sugiere como comprobante.
final class InvoiceScan {
  const InvoiceScan(this.invoice, {this.file});

  final DianInvoice invoice;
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

  /// Elige una foto o un pantallazo (selector de fotos del teléfono, sin
  /// permisos) o un archivo, y busca el QR.
  Future<void> _pick({required bool photos}) async {
    setState(() {
      _busy = true;
      _hint = null;
    });
    // La cámara se suelta mientras el selector está abierto.
    await _controller?.stop();
    String? hint;
    try {
      final picker = ref.read(attachmentPickerProvider);
      final picked = photos
          ? await picker.pickPhotos()
          : await picker.pickFiles();
      final file = picked.files.firstOrNull;
      for (final extra in picked.files.skip(1)) {
        discardFile(extra);
      }
      if (file == null) {
        hint = picked.problem;
      } else {
        final texts = await _readQr(file);
        for (final text in texts) {
          if (DianQr.parse(text) case final invoice?) {
            return _finish(InvoiceScan(invoice, file: file));
          }
        }
        discardFile(file);
        hint = texts.isEmpty
            ? 'No encontramos un código QR en ese archivo.'
            : 'Ese código QR no es de una factura electrónica.';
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

  /// El texto de los QR de una imagen, o de las primeras páginas de un PDF.
  Future<List<String>> _readQr(AttachmentFile file) async {
    final reader = ref.read(qrReaderProvider);
    if (file.kind == AttachmentKind.image) return reader.readImage(file.path);
    if (file.mimeType != AttachmentRules.pdf) return const [];
    final tools = ref.read(attachmentToolsProvider);
    final pages = math.min(await tools.pdfPageCount(file.path), _pdfPages);
    final dir = await ref.read(cacheDirectoryProvider)();
    final found = <String>[];
    for (var i = 0; i < pages; i++) {
      final page = File(p.join(dir.path, 'factura-qr', 'pagina-$i.jpg'));
      try {
        await page.parent.create(recursive: true);
        await page.writeAsBytes(
          await tools.pdfPage(file.path, i, 1600),
          flush: true,
        );
        found.addAll(await reader.readImage(page.path));
      } finally {
        if (page.existsSync()) await page.delete();
      }
      if (found.isNotEmpty) break;
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = _controller;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: controller == null ? scheme.surface : scheme.scrim,
      appBar: GlassAppBar(
        title: const Text('Escanear factura'),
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
              onPhotos: () => unawaited(_pick(photos: true)),
              onFiles: () => unawaited(_pick(photos: false)),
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
    required this.onPhotos,
    required this.onFiles,
  });

  final bool camera;
  final String? hint;
  final bool busy;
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
                    : 'Elige la factura',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Se lee en tu teléfono, sin internet. Después revisas el gasto '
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
              else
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
          ),
        ),
      ),
    );
  }
}
