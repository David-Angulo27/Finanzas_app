import '../../core/io/csv.dart';
import 'xlsx.dart';

/// Archivo elegido por el usuario: nombre y contenido.
final class PickedFile {
  const PickedFile(this.name, this.bytes);

  final String name;
  final List<int> bytes;
}

/// Lee un archivo de Excel (.xlsx) o CSV como filas de texto.
abstract final class TableFile {
  /// Formatos que se pueden importar (lo que se le muestra al usuario).
  static const formats = ['XLSX', 'CSV'];

  static List<List<String>> read(PickedFile file) {
    final name = file.name.toLowerCase();
    if (name.endsWith('.xls')) {
      throw const FormatException(
        'Los archivos .xls (Excel 97-2003) no se pueden leer. Ábrelo en '
        'Excel y guárdalo como .xlsx o .csv.',
      );
    }
    final isZip =
        file.bytes.length > 4 && file.bytes[0] == 0x50 && file.bytes[1] == 0x4B;
    final rows = name.endsWith('.xlsx') || isZip
        ? Xlsx.decode(file.bytes)
        : Csv.decodeBytes(file.bytes);
    if (rows.isEmpty) {
      throw const FormatException('El archivo no tiene datos.');
    }
    return rows;
  }
}
