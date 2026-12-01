import 'dart:io';

import 'package:drift/native.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('finanzas_create'));
  tearDown(() => root.deleteSync(recursive: true));

  /// Lo que la app ve al abrir: perfil, categorías y versión.
  Future<(int, int, int)> openAndRead(File file) async {
    final db = AppDatabase(NativeDatabase(file));
    try {
      final profiles = await db.select(db.userProfileTable).get();
      final categories = await db.select(db.categoryTable).get();
      final version = await db
          .customSelect('PRAGMA user_version')
          .map((r) => r.read<int>('user_version'))
          .getSingle();
      return (profiles.length, categories.length, version);
    } finally {
      await db.close();
    }
  }

  test('una base creada a medias (la app se cerró al crearla) se rehace al '
      'abrir', () async {
    // Esquema completo de una base sana, para copiar parte de él.
    final healthy = File('${root.path}/sana.sqlite');
    final (profiles, categories, version) = await openAndRead(healthy);
    expect((profiles, version), (1, AppDatabase.currentSchemaVersion));
    final schema = sqlite3.open(healthy.path);
    final creates = [
      for (final row in schema.select(
        'SELECT sql FROM sqlite_master WHERE sql IS NOT NULL '
        "AND name NOT LIKE 'sqlite_%' ORDER BY type DESC",
      ))
        row['sql'] as String,
    ];
    schema.close();

    // Como quedó en el teléfono (1-dic-2026): todas las tablas e índices,
    // sin datos y con la versión en 0; y también a mitad de las tablas.
    for (final (name, count) in [
      ('completa', creates.length),
      ('mitad', creates.length ~/ 2),
    ]) {
      final broken = File('${root.path}/$name.sqlite');
      final partial = sqlite3.open(broken.path);
      creates.take(count).forEach(partial.execute);
      expect(partial.userVersion, 0);
      partial.close();

      expect(await openAndRead(broken), (
        1,
        categories,
        AppDatabase.currentSchemaVersion,
      ), reason: name);
    }
  });

  test(
    'crear la base marca la versión dentro de la misma transacción',
    () async {
      final file = File('${root.path}/nueva.sqlite');
      await openAndRead(file);
      final db = sqlite3.open(file.path);
      addTearDown(db.close);
      expect(db.userVersion, AppDatabase.currentSchemaVersion);
      expect(
        db.select('SELECT count(*) AS n FROM user_profile').single['n'],
        1,
      );
    },
  );
}
