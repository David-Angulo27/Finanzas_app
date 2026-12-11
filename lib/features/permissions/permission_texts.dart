import 'package:material_ui/material_ui.dart';

/// Lo que se explica antes de pedir un permiso.
@immutable
final class PermissionText {
  const PermissionText({
    required this.icon,
    required this.title,
    required this.purpose,
    this.limits,
    this.refusal,
    this.action = 'Continuar',
  });

  final IconData icon;
  final String title;

  /// Para qué se usa.
  final String purpose;

  /// Qué NO hace la app con él.
  final String? limits;

  /// Qué pasa si no se acepta.
  final String? refusal;

  /// El botón que sigue adelante.
  final String action;
}

/// Una línea de la pantalla Permisos.
typedef PermissionNote = ({IconData icon, String title, String use});

/// Todos los textos de permisos, en un solo lugar (D72). Los de [ios] se copian
/// en `ios/Runner/Info.plist` (una prueba comprueba que sean iguales).
abstract final class PermissionTexts {
  static const notifications = PermissionText(
    icon: Icons.notifications_active_outlined,
    title: '¿Quieres que te avisemos?',
    purpose:
        'Para recordarte pagos y copias de seguridad, avisarte si llegas al '
        'límite de un presupuesto y mostrarte los pagos detectados.',
    limits:
        'No enviamos publicidad. Los avisos se crean en tu teléfono y tú '
        'eliges cuáles recibir.',
    refusal:
        'La app funciona igual, pero sin avisos. Puedes activarlos después en '
        'Ajustes.',
  );

  static const notificationsBlocked = PermissionText(
    icon: Icons.notifications_off_outlined,
    title: 'Las notificaciones están apagadas',
    purpose:
        'Tu teléfono no deja que Hoymoni te avise. Para cambiarlo, abre los '
        'ajustes y activa las notificaciones.',
    refusal: 'La app funciona igual, pero sin avisos.',
    action: 'Abrir ajustes',
  );

  /// Divulgación que exige Google Play: qué se lee, para qué y que también
  /// pasa con la app cerrada. No recortarla sin revisar esa política.
  static const captureAccess = PermissionText(
    icon: Icons.contactless_outlined,
    title: 'Acceso a tus notificaciones',
    purpose:
        'Hoymoni lee las notificaciones de Google Wallet y de las apps de '
        'mensajes que elijas para detectar tus pagos y dejarlos en tu bandeja, '
        'incluso cuando la app está cerrada o no la estás usando. De cada pago '
        'guarda el valor, el comercio, la fecha y los últimos 4 dígitos.',
    limits:
        'Los códigos, las claves y los mensajes personales se descartan sin '
        'guardarlos, y el contenido de las demás apps no se lee. No guarda el '
        'mensaje completo: si no lo entiende bien, conserva un fragmento con '
        'los datos sensibles tapados hasta que lo revises. No envía nada de '
        'esto por internet.',
    refusal:
        'La app funciona igual: registras tus gastos a mano o pegas el mensaje '
        'de tu banco.',
  );

  /// Android bloquea este acceso en las apps que no vienen de Google Play.
  static const captureRestricted = PermissionText(
    icon: Icons.lock_outline,
    title: '¿El teléfono no te dejó?',
    purpose:
        'Si dice "Ajuste restringido", abre los ajustes de Hoymoni, toca los '
        'tres puntos y elige "Permitir ajustes restringidos". Después vuelve a '
        'activarla.',
    refusal: 'La app funciona igual, pero no detecta tus pagos sola.',
    action: 'Abrir ajustes',
  );

  static const biometrics = PermissionText(
    icon: Icons.fingerprint,
    title: '¿Usar también huella o rostro?',
    purpose: 'Para abrir Hoymoni más rápido, sin escribir el PIN.',
    limits:
        'Hoymoni nunca ve ni guarda tu huella o tu rostro: tu teléfono los '
        'comprueba y solo le dice si eres tú.',
    refusal: 'Entras con tu PIN, como siempre.',
  );

  static const captureDenied =
      'No se activó: falta el acceso a las notificaciones.';

  // Pantalla Permisos.

  static const choicesTitle = 'Los que tú decides';
  static const choicesNote =
      'Todos son opcionales y los puedes cambiar cuando quieras.';

  static const automaticTitle = 'Los que el teléfono da solo';
  static const automaticNote =
      'Vienen con la app y no hay que aceptarlos. Ninguno da acceso a tus '
      'datos personales.';

  static const PermissionNote notificationsNote = (
    icon: Icons.notifications_outlined,
    title: 'Notificaciones',
    use: 'Recordarte pagos y avisarte de lo que se detecta.',
  );

  static const PermissionNote captureNote = (
    icon: Icons.contactless_outlined,
    title: 'Acceso a notificaciones',
    use: 'Detectar tus pagos en los mensajes de tu banco y en Google Wallet.',
  );

  /// Ajuste de algunos teléfonos, como los Xiaomi (D69).
  static const PermissionNote autoStartNote = (
    icon: Icons.rocket_launch_outlined,
    title: 'Autoinicio',
    use: 'Que el teléfono no detenga la detección de pagos al cerrar la app.',
  );

  static const PermissionNote biometricsNote = (
    icon: Icons.fingerprint,
    title: 'Huella o rostro',
    use: 'Abrir la app sin escribir el PIN.',
  );

  /// Permisos normales del manifiesto de Android. Al agregar o quitar uno
  /// allá, cambiarlo también aquí (lo comprueba una prueba).
  static const Map<String, PermissionNote> automatic = {
    'INTERNET': (
      icon: Icons.language_outlined,
      title: 'Internet',
      use:
          'Entrar con Google y descargar los formatos de los mensajes de los '
          'bancos.',
    ),
    'ACCESS_NETWORK_STATE': (
      icon: Icons.wifi_outlined,
      title: 'Estado de la conexión',
      use: 'Saber si hay internet al entrar con Google.',
    ),
    'RECEIVE_BOOT_COMPLETED': (
      icon: Icons.restart_alt_outlined,
      title: 'Saber que el teléfono se reinició',
      use: 'Volver a programar tus recordatorios.',
    ),
    'VIBRATE': (
      icon: Icons.vibration_outlined,
      title: 'Vibración',
      use: 'Vibrar cuando llega un aviso.',
    ),
    'USE_BIOMETRIC': (
      icon: Icons.sensors_outlined,
      title: 'Sensor de huella o rostro',
      use: 'Preguntarle al teléfono si eres tú.',
    ),
    'BIND_SERVICE': (
      icon: Icons.memory_outlined,
      title: 'Inteligencia artificial del teléfono',
      use:
          'Leer mensajes de bancos que la app no conoce, sin enviarlos por '
          'internet.',
    ),
  };

  /// Lo que dice el iPhone al pedir cada permiso (D74). El de notificaciones
  /// no deja poner un texto.
  static const ios = {
    'NSCameraUsageDescription':
        'Para tomar la foto de un comprobante y adjuntarla a un movimiento. '
        'No la enviamos a ningún servidor.',
    'NSFaceIDUsageDescription':
        'Para abrir Hoymoni con tu rostro, sin escribir el PIN. Hoymoni nunca '
        've ni guarda tu rostro.',
    'NSPhotoLibraryAddUsageDescription':
        'Para guardar un comprobante en tus fotos si eliges "Guardar imagen" '
        'al compartirlo. Hoymoni no ve tus demás fotos.',
  };

  /// En iPhone la cámara y guardar fotos sí se piden.
  static const List<PermissionNote> iosChoices = [
    (
      icon: Icons.photo_camera_outlined,
      title: 'Cámara',
      use: 'Tomar la foto de un comprobante. El iPhone te pregunta al usarla.',
    ),
    (
      icon: Icons.add_photo_alternate_outlined,
      title: 'Guardar en tus fotos',
      use: 'Solo si compartes un comprobante y eliges "Guardar imagen".',
    ),
  ];

  static const List<PermissionNote> iosUnused = [
    (
      icon: Icons.photo_library_outlined,
      title: 'Ver tus fotos y archivos',
      use: 'Para un comprobante, Hoymoni solo recibe el archivo que elijas.',
    ),
    (
      icon: Icons.sms_outlined,
      title: 'Mensajes y notificaciones de otras apps',
      use: 'El iPhone no deja que ninguna app los lea.',
    ),
    (
      icon: Icons.location_off_outlined,
      title: 'Ubicación, contactos y micrófono',
      use: 'No los necesita.',
    ),
  ];

  static const unusedTitle = 'Los que Hoymoni no pide';
  static const List<PermissionNote> unused = [
    (
      icon: Icons.photo_camera_outlined,
      title: 'Cámara, fotos y archivos',
      use:
          'Para un comprobante se abre la cámara o el selector del teléfono: '
          'Hoymoni solo recibe lo que elijas.',
    ),
    (
      icon: Icons.sms_outlined,
      title: 'SMS',
      use: 'No lee tu bandeja de mensajes: solo los avisos que autorices.',
    ),
    (
      icon: Icons.alarm_outlined,
      title: 'Alarmas exactas',
      use: 'Por eso un recordatorio puede llegar unos minutos tarde.',
    ),
    (
      icon: Icons.location_off_outlined,
      title: 'Ubicación, contactos y micrófono',
      use: 'No los necesita.',
    ),
  ];
}
