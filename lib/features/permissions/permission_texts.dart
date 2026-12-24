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

/// Aviso destacado: ocupa toda la pantalla y se muestra antes de pedir un
/// permiso delicado o de subir algo (D76).
@immutable
final class Disclosure {
  const Disclosure({
    required this.icon,
    required this.title,
    required this.parts,
    this.accept = 'Aceptar y continuar',
  });

  final IconData icon;
  final String title;

  /// Subtítulo y texto.
  final List<(String, String)> parts;

  /// El botón que cuenta como aceptar.
  final String accept;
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

  static const _keeps =
      'El tipo de movimiento, el valor, la moneda, el comercio, los últimos 4 '
      'dígitos y la fecha. Nunca el mensaje completo: si no se entiende bien, '
      'queda un fragmento con los datos sensibles tapados, que se borra cuando '
      'lo confirmas o lo descartas.';

  static const _discards =
      'La app descarta los códigos de verificación, las claves y los mensajes '
      'que no son de bancos, sin guardar nada de ellos.';

  static const _stays =
      'Todo se lee y se queda en tu teléfono. Ningún mensaje se envía por '
      'internet ni lo vemos nosotros.';

  /// Avisos que exige Google Play: qué se lee, para qué, qué se guarda y que
  /// también pasa con la app cerrada. No recortarlos sin revisar esa política,
  /// y que la de privacidad diga lo mismo.
  static const smsAccess = Disclosure(
    icon: Icons.sms_outlined,
    title: 'Registrar tus compras con los SMS de tu banco',
    parts: [
      (
        'Qué lee',
        'Los SMS que te envían los bancos y las entidades financieras, cuando '
            'llegan, incluso con la app cerrada o sin usarla.',
      ),
      (
        'Para qué',
        'Para detectar tus compras, pagos e ingresos y dejarlos listos en tu '
            'bandeja. Nada se registra sin que lo confirmes.',
      ),
      ('Qué guarda', _keeps),
      ('Dónde queda', _stays),
      ('Qué descarta', _discards),
      (
        'Tú decides',
        'Puedes desactivarlo en cualquier momento en Ajustes › Gastos por SMS y '
            'Google Wallet. Si no aceptas, la app funciona completa: registras '
            'a mano, o pegas o compartes el mensaje de tu banco.',
      ),
    ],
  );

  static const smsImport = Disclosure(
    icon: Icons.history,
    title: 'Importar tus mensajes bancarios de los últimos 90 días',
    parts: [
      (
        'Qué lee',
        'Los SMS de los últimos 90 días que ya están en tu teléfono y que '
            'vienen de bancos y entidades financieras. Los que te escriben '
            'desde un número de teléfono no se abren.',
      ),
      (
        'Para qué',
        'Para dejar en tu bandeja los movimientos que ya pasaron. Nada se '
            'registra sin que lo confirmes.',
      ),
      ('Qué guarda', _keeps),
      ('Dónde queda', _stays),
      ('Qué descarta', _discards),
      (
        'Solo cuando lo pidas',
        'Se leen una vez, ahora. Hoymoni no vuelve a mirar tus mensajes '
            'guardados a menos que toques esta opción otra vez. Puedes quitar '
            'el permiso en los ajustes del teléfono.',
      ),
    ],
  );

  static const captureAccess = Disclosure(
    icon: Icons.contactless_outlined,
    title: 'Acceso a tus notificaciones',
    parts: [
      (
        'Qué lee',
        'Los avisos de Google Wallet y de las apps de bancos que elijas, '
            'incluso con la app cerrada o sin usarla. Nunca los de las apps de '
            'mensajes ni el contenido de las demás.',
      ),
      (
        'Para qué',
        'Para detectar tus pagos y dejarlos listos en tu bandeja. Nada se '
            'registra sin que lo confirmes.',
      ),
      ('Qué guarda', _keeps),
      ('Dónde queda', _stays),
      ('Qué descarta', _discards),
      (
        'Tú decides',
        'Ahora se abrirán los ajustes del teléfono para que lo permitas. Puedes '
            'desactivarlo cuando quieras. Si no aceptas, la app funciona '
            'completa: registras a mano, o pegas el mensaje de tu banco.',
      ),
    ],
  );

  static const driveBackup = Disclosure(
    icon: Icons.add_to_drive_outlined,
    title: 'Copias automáticas en tu Google Drive',
    accept: 'Activar copias',
    parts: [
      (
        'Qué se guarda',
        'Una copia de todo lo que tienes en Hoymoni: tus cuentas, movimientos, '
            'ajustes y, si quieres, tus comprobantes. El PIN no se incluye.',
      ),
      (
        'Cómo se protege',
        'Se cifra en tu teléfono, antes de subirla, con una contraseña que solo '
            'tú conoces.',
      ),
      (
        'Dónde queda',
        'En una carpeta oculta de tu propio Google Drive, que ocupa parte de tu '
            'espacio. Solo Hoymoni la puede abrir, con tu autorización. '
            'Nosotros no tenemos acceso a ella ni a tus demás archivos.',
      ),
      (
        'Cada cuánto',
        'Una vez por semana, o cada día si lo prefieres. Se conservan las '
            'últimas 5 copias.',
      ),
      (
        'Tú decides',
        'Puedes desactivarlas, borrar las copias y quitar el acceso cuando '
            'quieras, desde esta misma pantalla.',
      ),
    ],
  );

  /// Antes de la primera exportación a Google Sheets (D87). Hasta aceptarlo
  /// no se pide el permiso de Google ni se envía nada.
  static const sheetsExport = Disclosure(
    icon: Icons.table_chart_outlined,
    title: 'Exportar tus movimientos a Google Sheets',
    accept: 'Aceptar y exportar',
    parts: [
      (
        'Qué se envía',
        'Tus movimientos, con las mismas columnas de la exportación a Excel: '
            'fecha, tipo, categoría, descripción, cuenta, destino, tarjeta '
            'débito (su nombre y los últimos 4 dígitos), cuotas, monto (valor '
            'original, 4×1.000 y total), moneda, un identificador, lo pagado '
            'en otra divisa y la tasa de cambio. También un resumen por mes y '
            'por categoría.',
      ),
      (
        'A dónde',
        'A una hoja llamada "Hoymoni", en una carpeta "Hoymoni" de tu propio '
            'Google Drive. La app solo puede ver y cambiar los archivos que '
            'ella misma crea: no ve el resto de tu Drive.',
      ),
      (
        'Quién lo ve',
        'Hoymoni no tiene servidores y no ve esos datos: van directo de tu '
            'teléfono a tu cuenta de Google. La hoja no va cifrada: la puede '
            'leer quien entre a tu Drive o a quien se la compartas.',
      ),
      (
        'Cada cuánto',
        'Ahora, y después una vez por semana, con la app cerrada, el mismo día '
            'que tus copias en Drive si las tienes. Y cuando toques "Exportar '
            'ahora".',
      ),
      (
        'Tú decides',
        'Puedes desconectarla en Ajustes › Google Sheets o quitar el acceso en '
            'myaccount.google.com/permissions. La hoja se queda en tu Drive '
            'hasta que la borres.',
      ),
    ],
  );

  /// Para restaurar en un teléfono donde no están activas.
  static const driveRestore = Disclosure(
    icon: Icons.restore,
    title: 'Buscar tus copias en Google Drive',
    parts: [
      (
        'Para qué',
        'Para mostrarte las copias que Hoymoni guardó antes en tu Drive y '
            'restaurar la que elijas.',
      ),
      (
        'Qué se ve',
        'Solo la carpeta oculta de Hoymoni en tu Google Drive. La app no puede '
            'ver tus demás archivos, y nosotros no vemos nada.',
      ),
      (
        'Qué necesitas',
        'La contraseña que creaste para las copias. Sin ella no se pueden '
            'abrir.',
      ),
      (
        'Tú decides',
        'Esto no activa las copias automáticas. Cuando termines, puedes quitar '
            'el acceso desde la misma pantalla.',
      ),
    ],
  );

  /// Dijo que no, y el teléfono ya no vuelve a preguntar.
  static const smsBlocked = PermissionText(
    icon: Icons.sms_failed_outlined,
    title: 'El teléfono ya no pregunta por los SMS',
    purpose:
        'Para activarlo, abre los ajustes de Hoymoni, toca Permisos, luego SMS, '
        'y elige Permitir.',
    refusal:
        'La app funciona igual: registras tus gastos a mano o pegas el mensaje '
        'de tu banco.',
    action: 'Abrir ajustes',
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

  /// La cámara para el escáner de facturas (D102).
  static const cameraForScan = PermissionText(
    icon: Icons.qr_code_scanner,
    title: 'Usar la cámara para leer tus facturas',
    purpose:
        'Para leer el código QR de una factura electrónica y llenar el gasto '
        'por ti: el valor, la fecha y el comercio.',
    limits:
        'La imagen se analiza en tu teléfono, en el momento. Hoymoni no graba '
        'ni guarda lo que ve la cámara al escanear, y nada sale del teléfono.',
    refusal:
        'Puedes elegir una imagen o el PDF de la factura, o escribir el gasto '
        'a mano.',
  );

  /// La cámara para la foto de un comprobante (D102).
  static const cameraForPhoto = PermissionText(
    icon: Icons.photo_camera_outlined,
    title: 'Usar la cámara para tus comprobantes',
    purpose:
        'Para tomar la foto de un recibo o una factura y guardarla con el '
        'movimiento.',
    limits:
        'La foto se guarda solo en tu teléfono y en tus copias cifradas, si '
        'las activas. Hoymoni no usa la cámara para nada más.',
    refusal: 'Puedes elegir fotos de la galería o un archivo.',
  );

  static const cameraBlocked = PermissionText(
    icon: Icons.no_photography_outlined,
    title: 'El teléfono ya no pregunta por la cámara',
    purpose:
        'Para activarla, abre los ajustes de Hoymoni, toca Permisos, luego '
        'Cámara, y elige Permitir.',
    refusal: 'Puedes elegir una imagen o un archivo en su lugar.',
    action: 'Abrir ajustes',
  );

  static const cameraDenied =
      'Sin permiso de cámara. Puedes elegir una imagen o un archivo.';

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
  static const smsDenied =
      'No se activó: falta el permiso de SMS. Puedes darlo cuando quieras desde '
      'aquí.';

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

  static const PermissionNote smsNote = (
    icon: Icons.sms_outlined,
    title: 'Mensajes SMS',
    use:
        'Registrar las compras que tu banco te avisa. Los mensajes que no son '
        'de bancos se descartan.',
  );

  static const PermissionNote captureNote = (
    icon: Icons.contactless_outlined,
    title: 'Acceso a notificaciones',
    use:
        'Detectar tus pagos en Google Wallet y en las apps de bancos que '
        'elijas.',
  );

  /// Ajuste de algunos teléfonos, como los Xiaomi (D69).
  static const PermissionNote autoStartNote = (
    icon: Icons.rocket_launch_outlined,
    title: 'Autoinicio',
    use: 'Que el teléfono no detenga la detección de pagos al cerrar la app.',
  );

  static const PermissionNote cameraNote = (
    icon: Icons.photo_camera_outlined,
    title: 'Cámara',
    use:
        'Leer el QR de tus facturas y tomar la foto de un comprobante. Las '
        'imágenes se leen en el teléfono.',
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
          'Entrar con Google, descargar los formatos de los mensajes de los '
          'bancos y subir tus copias a Drive si las activas.',
    ),
    'ACCESS_NETWORK_STATE': (
      icon: Icons.wifi_outlined,
      title: 'Estado de la conexión',
      use: 'Saber si hay internet, al entrar con Google o subir una copia.',
    ),
    'RECEIVE_BOOT_COMPLETED': (
      icon: Icons.restart_alt_outlined,
      title: 'Saber que el teléfono se reinició',
      use: 'Volver a programar tus recordatorios y tus copias.',
    ),
    'WAKE_LOCK': (
      icon: Icons.hourglass_bottom_outlined,
      title: 'Terminar lo que empezó',
      use:
          'Acabar de leer un SMS o de subir una copia aunque la pantalla esté '
          'apagada.',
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
        'Para leer el QR de tus facturas y tomar la foto de un comprobante. '
        'Las imágenes se leen en tu iPhone y no las enviamos a ningún '
        'servidor.',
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
      use:
          'Leer el QR de tus facturas y tomar la foto de un comprobante. El '
          'iPhone te pregunta al usarla.',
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
      icon: Icons.send_outlined,
      title: 'Enviar SMS o leer otros chats',
      use:
          'No envía mensajes ni lee los avisos de las apps de mensajes, como '
          'WhatsApp.',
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
