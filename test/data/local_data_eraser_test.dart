import 'dart:io';

import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/erase/local_data_eraser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late AppPaths paths;

  setUp(() {
    root = Directory.systemTemp.createTempSync('finanzas_erase');
    paths = AppPaths(
      databaseFile: () async =>
          File(p.join(root.path, 'docs', 'finanzas.sqlite')),
      attachmentsDirectory: () async =>
          Directory(p.join(root.path, 'support', 'comprobantes')),
      workDirectory: () async =>
          Directory(p.join(root.path, 'support', 'respaldos')),
      exportDirectory: () async => Directory(p.join(root.path, 'cache')),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  File put(String path) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync('dato');

  test('borra la base, sus restos, los comprobantes y las copias de la app; '
      'nada más', () async {
    final appFiles = [
      put('docs/finanzas.sqlite'),
      put('docs/finanzas.sqlite-wal'),
      put('docs/finanzas.sqlite-journal'),
      put('docs/finanzas.sqlite.anterior'),
      put('support/comprobantes/recibo.jpg'),
      put('support/comprobantes.anterior/viejo.jpg'),
      put('support/respaldos/automatica.zip'),
      put('cache/hoymoni-copia.zip'),
    ];
    // Otros archivos de la app (p. ej. de plugins) no son datos de Hoymoni.
    final other = put('docs/otro_plugin.txt');

    await LocalDataEraser(paths).eraseFiles();

    for (final f in appFiles) {
      expect(f.existsSync(), isFalse, reason: f.path);
    }
    expect(
      Directory(p.join(root.path, 'support', 'comprobantes')).existsSync(),
      isFalse,
    );
    expect(other.existsSync(), isTrue);
  });

  test('sin datos (app recién instalada) no falla', () async {
    await LocalDataEraser(paths).eraseFiles();
  });
}
