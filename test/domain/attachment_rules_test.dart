import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/attachments/attachment_storage.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';

AttachmentFile file(String name, String mime, {int size = 100}) =>
    AttachmentFile(name: name, mimeType: mime, path: 'x', sizeBytes: size);

StoredAttachment stored(
  String id,
  LocalDate date, {
  int size = 100,
  bool deleted = false,
}) => StoredAttachment(
  attachment: Attachment(
    id: id,
    transactionId: 't-$id',
    fileName: '$id.jpg',
    originalName: '$id.jpg',
    mimeType: AttachmentRules.jpeg,
    sizeBytes: size,
    createdAt: DateTime(2026, 12),
  ),
  date: date,
  title: 'Mercado',
  deletedAt: deleted ? DateTime(2026, 12, 20) : null,
);

/// Reglas de los comprobantes (punto 24, D84).
void main() {
  group('Qué se puede adjuntar', () {
    test('fotos, PDF, Word, Excel, TXT, XML y ZIP', () {
      for (final (name, mime, kind) in [
        ('a.jpg', 'image/jpeg', AttachmentKind.image),
        ('a.JPEG', 'application/octet-stream', AttachmentKind.image),
        ('a.pdf', 'application/pdf', AttachmentKind.pdf),
        ('a.doc', 'application/msword', AttachmentKind.word),
        ('a.docx', 'application/octet-stream', AttachmentKind.word),
        ('a.xls', 'application/vnd.ms-excel', AttachmentKind.excel),
        ('a.xlsx', 'application/zip', AttachmentKind.excel),
        ('a.txt', 'text/plain', AttachmentKind.text),
        ('factura.xml', 'text/xml', AttachmentKind.xml),
        ('factura.zip', 'application/x-zip-compressed', AttachmentKind.zip),
        // Sin terminación, vale lo que diga el teléfono.
        ('recibo', 'application/pdf', AttachmentKind.pdf),
      ]) {
        expect(AttachmentRules.checked(file(name, mime)).kind, kind);
      }
    });

    test('lo demás no, aunque venga disfrazado', () {
      for (final (name, mime) in [
        ('a.exe', 'application/octet-stream'),
        ('a.apk', 'application/zip'),
        ('a.mp4', 'video/mp4'),
        ('nada', 'application/octet-stream'),
      ]) {
        expect(
          () => AttachmentRules.checked(file(name, mime)),
          throwsA(AttachmentRules.notAllowed),
          reason: name,
        );
      }
    });

    test('hasta 10 MB, diciendo cuánto pesa', () {
      expect(
        AttachmentRules.checked(
          file('a.pdf', 'application/pdf', size: AttachmentRules.maxBytes),
        ).sizeLabel,
        '10,0 MB',
      );
      expect(
        () => AttachmentRules.checked(
          file('extracto.pdf', 'application/pdf', size: 13002342),
        ),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'mensaje',
            '"extracto.pdf" pesa 12,4 MB; el máximo por archivo es 10,0 MB.',
          ),
        ),
      );
      expect(
        () => AttachmentRules.checked(file('a.txt', 'text/plain', size: 0)),
        throwsA(isA<DomainException>()),
      );
    });

    test('el nombre no puede salirse de la carpeta', () {
      String name(String n) =>
          AttachmentRules.checked(file(n, AttachmentRules.jpeg)).name;
      expect(name('../../secreto/x.jpg'), 'Comprobante.jpg');
      expect(name('a/b:c.jpg'), 'a_b_c.jpg');
      expect(name('  '), 'Comprobante.jpg');
      // Al recortar un nombre larguísimo se conserva la terminación.
      expect(name('${'a' * 300}.jpg'), endsWith('a.jpg'));
      expect(name('${'a' * 300}.jpg'), hasLength(200));
    });

    test('una foto que llega con un número se llama "Foto"', () {
      expect(
        AttachmentRules.checked(
          file('foto-1797790307438.jpg', AttachmentRules.jpeg),
        ).name,
        'Foto.jpg',
      );
      expect(
        AttachmentRules.checked(file('1000038.jpg', AttachmentRules.jpeg)).name,
        'Foto.jpg',
      );
      // Un archivo conserva su nombre: puede ser el número de la factura.
      expect(
        AttachmentRules.checked(file('1000038.pdf', AttachmentRules.pdf)).name,
        '1000038.pdf',
      );
    });

    test('tamaño legible', () {
      expect(AttachmentRules.sizeLabel(500), '500 B');
      expect(AttachmentRules.sizeLabel(250 * 1024), '250 KB');
      expect(AttachmentRules.sizeLabel(1258291), '1,2 MB');
    });
  });

  group('Comprobantes y almacenamiento', () {
    test('por mes del movimiento, del más nuevo al más viejo', () {
      final groups = AttachmentStorage.group([
        stored('a', LocalDate(2026, 11, 3), size: 10),
        stored('b', LocalDate(2026, 12, 1), size: 20),
        stored('c', LocalDate(2026, 12, 19), size: 30),
        stored('d', LocalDate(2025, 12, 19), size: 40),
      ]);
      expect(groups.map((g) => g.month), [
        YearMonth(2026, 12),
        YearMonth(2026, 11),
        YearMonth(2025, 12),
      ]);
      expect(groups.first.items.map((s) => s.attachment.id), ['c', 'b']);
      expect(groups.map((g) => g.bytes), [50, 10, 40]);
    });

    test('los de movimientos eliminados, aparte y al final', () {
      final all = [
        stored('x', LocalDate(2026, 12, 20), size: 5, deleted: true),
        stored('a', LocalDate(2026, 11, 3), size: 10),
      ];
      final groups = AttachmentStorage.group(all);
      expect(groups.map((g) => g.month), [YearMonth(2026, 11), null]);
      expect(groups.last.items.single.attachment.id, 'x');
      // También cuentan en el total: siguen ocupando espacio.
      expect(AttachmentStorage.bytesOf(all), 15);
    });

    test('sin comprobantes no hay grupos', () {
      expect(AttachmentStorage.group(const []), isEmpty);
    });
  });
}
