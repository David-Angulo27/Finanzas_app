/// Los pasos para que cada marca de teléfono no detenga la captura. Cada
/// fabricante lo llama distinto y lo cambia entre versiones.
enum PhoneBrand {
  xiaomi(
    'Xiaomi, Redmi y POCO',
    ['xiaomi', 'redmi', 'poco'],
    battery: [
      'Abre Ajustes › Aplicaciones › Administrar aplicaciones › Hoymoni.',
      // "Energía" en HyperOS 3; "Ahorro de batería" en versiones anteriores.
      'Entra a "Energía" o "Ahorro de batería" y elige "Sin restricciones".',
    ],
    autoStart: ['Busca Hoymoni en "Autoinicio" y actívalo.'],
    autoStartAction: 'Abrir Autoinicio',
  ),
  samsung(
    'Samsung',
    ['samsung'],
    battery: [
      'Abre Ajustes › Aplicaciones › Hoymoni › Batería.',
      'Elige "Sin restricciones".',
    ],
    autoStart: [
      'Abre Ajustes › Batería › Límites de uso en segundo plano.',
      'Si Hoymoni está en "Aplicaciones en suspensión", quítala de ahí.',
      'Agrégala a "Aplicaciones que nunca se suspenden".',
    ],
  ),
  huawei(
    'Huawei y Honor',
    ['huawei', 'honor'],
    battery: [
      'Abre Ajustes y busca "Optimización de batería".',
      'Muestra todas las aplicaciones, elige Hoymoni y marca "No permitir".',
    ],
    autoStart: [
      'Abre Ajustes › Batería › Inicio de aplicaciones.',
      'Busca Hoymoni y apaga "Gestionar automáticamente".',
      'Deja activados "Inicio automático", "Inicio secundario" y "Ejecutar en '
          'segundo plano".',
    ],
  ),
  oppo(
    'OPPO y realme',
    ['oppo', 'realme'],
    battery: [
      'Abre Ajustes › Aplicaciones › Administración de aplicaciones › Hoymoni › '
          'Uso de batería.',
      'Activa "Permitir actividad en segundo plano".',
    ],
    autoStart: [
      'En la pantalla de Hoymoni, activa "Permitir inicio automático".',
    ],
    autoStartAction: 'Abrir ajustes de Hoymoni',
  ),
  vivo(
    'vivo',
    ['vivo', 'iqoo'],
    battery: [
      'Abre Ajustes › Batería › Administración del consumo en segundo plano.',
      'Busca Hoymoni y permite que use batería en segundo plano.',
    ],
    autoStart: [
      'Abre Ajustes › Aplicaciones › Permisos › Inicio automático.',
      'Activa Hoymoni.',
    ],
  ),
  motorola(
    'Motorola',
    ['motorola'],
    battery: [
      'Abre Ajustes › Aplicaciones › Hoymoni › Uso de batería.',
      'Elige "Sin restricciones".',
    ],
  ),
  other(
    'Tu teléfono',
    [],
    battery: [
      'Abre Ajustes › Aplicaciones › Hoymoni › Batería.',
      'Elige "Sin restricciones" o "No optimizar".',
    ],
  );

  const PhoneBrand(
    this.label,
    this._makers, {
    required this.battery,
    this.autoStart = const [],
    this.autoStartAction,
  });

  final String label;
  final List<String> _makers;

  /// Para quitarla de la optimización de batería.
  final List<String> battery;

  /// Para que el teléfono la deje arrancar sola. Vacío: esta marca no lo
  /// impide.
  final List<String> autoStart;

  /// El botón que abre esa pantalla, en las marcas donde se puede llegar.
  final String? autoStartAction;

  /// [maker]: fabricante y marca, como los dice Android.
  static PhoneBrand of(String maker) {
    final words = maker.toLowerCase().split(RegExp(r'[^a-z]+')).toSet();
    return values.firstWhere(
      (b) => b._makers.any(words.contains),
      orElse: () => other,
    );
  }
}
