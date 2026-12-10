import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../domain/capture/parser_template.dart';
import '../../domain/errors.dart';

final templateUpdaterProvider = Provider<TemplateUpdater>(TemplateUpdater.new);

/// Trae los formatos de mensajes nuevos sin esperar otra versión de la app.
/// Solo descarga; si no hay red o el archivo está mal, sirven los que había.
final class TemplateUpdater {
  TemplateUpdater(this._ref);

  final Ref _ref;
  bool _tried = false;

  static const every = Duration(days: 7);

  /// Una vez por semana, y solo si el usuario usa la captura. Nunca falla.
  Future<void> updateIfDue() async {
    if (_tried) return;
    _tried = true;
    try {
      final settings = _ref.read(captureSettingsRepositoryProvider);
      if (!(await settings.watchPreferences().first).isEnabled) return;
      final last = await settings.downloadedAt();
      final now = _ref.read(clockProvider).now();
      if (last != null && now.difference(last) < every) return;
      await update();
    } on Object catch (e) {
      debugPrint('Formatos de mensajes sin actualizar: ${e.runtimeType}');
    }
  }

  Future<void> update() async {
    final settings = _ref.read(captureSettingsRepositoryProvider);
    final List<ParserTemplate> templates;
    try {
      final file = await _ref.read(templateDownloadProvider).fetch();
      templates = TemplateSet.parse(file, origin: TemplateOrigin.remote);
    } on Object {
      throw const DomainException(
        'No pudimos descargar los formatos. La app sigue con los que tiene.',
      );
    }
    await settings.replaceDownloaded(templates);
  }
}
