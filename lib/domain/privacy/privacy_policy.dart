import 'legal_info.dart';

/// Un trozo de la política.
sealed class PolicyBlock {
  const PolicyBlock();
}

final class PolicyText extends PolicyBlock {
  const PolicyText(this.text);

  final String text;
}

/// Lista. Cada punto puede empezar con un título en negrilla.
final class PolicyList extends PolicyBlock {
  const PolicyList(this.items);

  final List<({String? title, String text})> items;
}

final class PolicySection {
  const PolicySection(this.title, this.blocks, {this.id});

  final String title;
  final List<PolicyBlock> blocks;

  /// Para enlazarla en la página web.
  final String? id;
}

({String? title, String text}) _p(String text) => (title: null, text: text);
({String? title, String text}) _t(String title, String text) =>
    (title: title, text: text);

/// Política de privacidad y tratamiento de datos personales (D73), según la
/// Ley 1581 de 2012 y el Decreto 1377 de 2013 de Colombia.
///
/// Es la única fuente: la pantalla de la app la muestra y
/// `tool/legal_pages.dart` hace con ella la página web. Solo puede decir lo
/// que la app hace de verdad: si cambia qué datos se usan, cambiarla aquí,
/// subir [version] y escribir [changes].
abstract final class PrivacyPolicy {
  /// Al subirla, la app pide aceptar la nueva antes de continuar.
  static const version = '1.0';

  /// Qué cambió frente a la versión anterior. Vacío en la primera.
  static const changes = <String>[];

  static const title = 'Política de privacidad';

  static const consent =
      'Acepto la Política de privacidad y autorizo el tratamiento de mis '
      'datos personales.';

  /// Lo esencial, en pocas líneas.
  static const summary = [
    'Tus cuentas, gastos, tarjetas y comprobantes se guardan en tu teléfono. '
        'No los recibimos ni podemos verlos.',
    'Entrar con Google es opcional. Si lo haces, Google guarda tu nombre, tu '
        'correo y los datos de tu cuenta de Hoymoni.',
    'No vendemos tus datos, no mostramos publicidad y no medimos cómo usas '
        'la app.',
    'Puedes borrar tus datos y tu cuenta desde la app cuando quieras.',
  ];

  static final sections = <PolicySection>[
    const PolicySection('1. Quién responde por tus datos', [
      PolicyText(
        '${LegalInfo.responsible}, con domicilio en ${LegalInfo.city}, '
        'Colombia, es la persona responsable del tratamiento de los datos '
        'personales de ${LegalInfo.app} y quien atiende tus peticiones, '
        'consultas y reclamos.',
      ),
      PolicyList([
        (title: 'Dirección', text: LegalInfo.address),
        (title: 'Correo', text: LegalInfo.email),
        (title: 'Teléfono', text: LegalInfo.phone),
      ]),
    ]),
    PolicySection('2. Qué datos se usan y dónde están', [
      const PolicyText('En tu teléfono. No los recibimos ni podemos verlos:'),
      PolicyList([
        _t('Tu perfil', 'el nombre y el avatar que elijas.'),
        _t(
          'Tus finanzas',
          'cuentas, saldos, movimientos, tarjetas, préstamos, presupuestos y '
              'pagos recurrentes. De una tarjeta o cuenta solo se guardan los '
              'últimos 4 dígitos; nunca pedimos el número completo ni claves '
              'bancarias.',
        ),
        _t(
          'Otras personas',
          'los nombres y notas que escribas al anotar deudas o gastos '
              'compartidos.',
        ),
        _t(
          'Comprobantes',
          'las fotos y los PDF que adjuntes. A las fotos se les quita la '
              'ubicación.',
        ),
        _t(
          'Pagos detectados',
          'si activas la captura automática, o pegas o compartes un mensaje: '
              'el valor, el comercio, la fecha y los últimos 4 dígitos. El '
              'mensaje completo no se guarda; si no se entiende bien, queda un '
              'fragmento con los datos sensibles tapados hasta que lo revises.',
        ),
        _t(
          'Seguridad y ajustes',
          'tu PIN, protegido para que no se pueda leer, tus preferencias y la '
              'fecha y la versión de esta política que aceptaste. Tu huella y '
              'tu rostro los comprueba el teléfono: la app nunca los recibe.',
        ),
      ]),
      const PolicyText('En Google, solo si entras con tu cuenta de Google:'),
      PolicyList([
        _t(
          'Tu cuenta de Hoymoni',
          'nombre, correo, enlace a tu foto de perfil, un identificador y las '
              'fechas en que la creaste y en que entraste. No podemos ver tu '
              'contraseña de Google.',
        ),
        _t(
          'Datos técnicos',
          'la dirección IP, el sistema de tu teléfono y la versión del '
              'programa de Google que usa la app, para evitar abusos.',
        ),
      ]),
      const PolicyText('En otros casos:'),
      PolicyList([
        _t(
          'Si usas la captura automática',
          'la app descarga de GitHub formatos para entender los mensajes de '
              'los bancos. GitHub puede ver tu dirección IP, pero no recibe '
              'tus mensajes ni tus datos.',
        ),
        _t(
          'Si nos escribes',
          'recibimos tu correo y lo que nos cuentes, para responderte.',
        ),
      ]),
    ]),
    PolicySection('3. Para qué se usan', [
      PolicyList([
        _p('Registrar y mostrarte tus finanzas.'),
        _p('Identificarte y administrar tu cuenta, si entras con Google.'),
        _p('Detectar tus pagos, si activas la captura automática.'),
        _p('Enviarte recordatorios, si los permites.'),
        _p('Proteger el acceso a la app.'),
        _p('Responder tus solicitudes y cumplir la ley.'),
      ]),
      const PolicyText(
        'No los usamos para publicidad ni para crear perfiles, y no los '
        'vendemos ni los alquilamos.',
      ),
    ]),
    PolicySection('4. Con quién se comparten', [
      PolicyList([
        _t(
          'Google (Firebase Authentication e inicio de sesión)',
          'guarda los datos de tu cuenta por encargo nuestro, en Estados '
              'Unidos. Al aceptar esta política y entrar con Google, autorizas '
              'ese tratamiento. Los datos viajan y se guardan cifrados.',
        ),
        _t(
          'GitHub',
          'entrega los formatos de mensajes de los bancos, como se explica '
              'arriba.',
        ),
        _t(
          'Quien tú elijas',
          'cuando guardas una copia en Google Drive, exportas un archivo o lo '
              'compartes, rige la política de ese servicio.',
        ),
        _t(
          'Autoridades',
          'solo si la ley nos obliga, y solo lo que tengamos: los datos de tu '
              'cuenta y lo que nos hayas escrito.',
        ),
      ]),
      const PolicyText(
        'Cuando la app usa la inteligencia artificial de tu teléfono para leer '
        'un mensaje, lo hace en el propio teléfono.',
      ),
    ]),
    PolicySection('5. Permisos del teléfono y por qué los usamos', [
      const PolicyText(
        'Tú decides si das estos. Sin ellos la app sigue funcionando:',
      ),
      PolicyList([
        _t(
          'Acceso a notificaciones',
          'para detectar tus pagos en los avisos de Google Wallet y de las '
              'apps de mensajes que elijas, incluso cuando la app está cerrada '
              'o no la estás usando. Para saber cuáles son pagos, los revisa '
              'en tu teléfono; los códigos, las claves y los mensajes '
              'personales se descartan sin guardarlos. El contenido de los '
              'avisos de otras apps no se lee. Si no lo das, registras tus '
              'gastos a mano.',
        ),
        _t(
          'Notificaciones',
          'para recordarte pagos y copias, avisarte si llegas al límite de un '
              'presupuesto y mostrarte los pagos detectados. Si no lo das, no '
              'recibes avisos.',
        ),
        _t(
          'Huella o rostro',
          'para abrir la app más rápido. Si no lo usas, entras con tu PIN.',
        ),
        _t(
          'Autoinicio',
          'solo en algunos teléfonos, como los Xiaomi: para que el teléfono no '
              'detenga la detección de pagos al cerrar la app.',
        ),
      ]),
      const PolicyText(
        'Estos los da el teléfono al instalar la app, sin preguntarte:',
      ),
      PolicyList([
        _t(
          'Internet',
          'para entrar con Google y descargar los formatos de los mensajes de '
              'los bancos.',
        ),
        _t(
          'Estado de la conexión',
          'para saber si hay internet al entrar con Google.',
        ),
        _t(
          'Saber que el teléfono se reinició',
          'para volver a programar tus recordatorios.',
        ),
        _t('Vibración', 'para vibrar cuando llega un aviso.'),
        _t(
          'Sensor de huella o rostro',
          'para preguntarle al teléfono si eres tú.',
        ),
        _t(
          'Inteligencia artificial del teléfono',
          'para leer mensajes de bancos que la app no conoce, sin enviarlos '
              'por internet.',
        ),
      ]),
      const PolicyText(
        'La app no pide ubicación, contactos, micrófono, SMS, cámara ni acceso '
        'a tus archivos: para un comprobante se abre la cámara o el selector '
        'del teléfono y solo recibe lo que elijas. En iPhone, el sistema sí te '
        'pide permiso para usar la cámara y para guardar un comprobante en tus '
        'fotos. Los permisos se explican y se cambian en Ajustes › Privacidad y '
        'seguridad › Permisos.',
      ),
    ]),
    PolicySection('6. Cómo se protegen', [
      PolicyList([
        _p(
          'Tus finanzas están en una carpeta privada que las demás apps no '
          'pueden abrir.',
        ),
        _p('Puedes bloquear la app con PIN, huella o rostro.'),
        _p('Puedes ocultar tus cifras y la vista previa de la app.'),
        _p(
          'Las copias de seguridad que guardas fuera de la app van cifradas '
          'con tu contraseña. Los archivos de Excel o CSV que exportas no van '
          'cifrados: cualquiera que los tenga puede leerlos.',
        ),
        _p(
          'El respaldo automático de Android en la nube está apagado para '
          'Hoymoni.',
        ),
        _p('Las conexiones a internet van cifradas.'),
      ]),
      const PolicyText(
        'Ten en cuenta que el widget "Gastos de hoy" y los avisos pueden verse '
        'sin abrir la app. Con el ojo del inicio ocultas los valores del '
        'widget; los avisos se ocultan en los ajustes de tu teléfono.',
      ),
      const PolicyText(
        'Ninguna medida es infalible. Usa también el bloqueo de pantalla de tu '
        'teléfono y no compartas tu PIN.',
      ),
    ]),
    PolicySection('7. Cuánto tiempo se conservan', [
      PolicyList([
        _t(
          'En tu teléfono',
          'hasta que los borres o desinstales la app. Los pagos detectados que '
              'descartes se borran a los 30 días.',
        ),
        _t(
          'Tu cuenta',
          'hasta que la elimines. Después, Google puede tardar hasta 180 días '
              'en borrarla también de sus copias. Las direcciones IP las '
              'conserva unas semanas.',
        ),
        _t(
          'Tus mensajes',
          'el tiempo necesario para responderte y demostrar que lo hicimos.',
        ),
      ]),
      const PolicyText(
        'La base de datos de cuentas estará vigente mientras Hoymoni siga '
        'funcionando.',
      ),
    ]),
    PolicySection('8. Tus derechos', id: 'derechos', [
      const PolicyText('Según la Ley 1581 de 2012, puedes:'),
      PolicyList([
        _p('Conocer, actualizar y corregir tus datos.'),
        _p('Pedir prueba de la autorización que diste.'),
        _p('Saber qué uso se les ha dado.'),
        _p('Pedir que se borren o retirar tu autorización.'),
        _p('Consultar tus datos gratis.'),
        _p(
          'Presentar una queja ante la Superintendencia de Industria y '
          'Comercio (SIC), en www.sic.gov.co, después de habernos hecho '
          'primero la consulta o el reclamo.',
        ),
      ]),
      const PolicyText(
        'Los datos de tu teléfono los ves, corriges y borras tú mismo en la '
        'app. Para lo demás escríbenos a ${LegalInfo.email}; pueden hacerlo '
        'tú, tus herederos o quien te represente.',
      ),
      PolicyList([
        _t(
          'Consultas',
          'respondemos en máximo 10 días hábiles. Si necesitamos más tiempo, '
              'te diremos por qué y cuándo responderemos: máximo 5 días '
              'hábiles más.',
        ),
        _t(
          'Reclamos',
          'para corregir, actualizar o borrar datos, o retirar tu '
              'autorización. Dinos quién eres, qué pasó, dónde responderte y '
              'adjunta lo que quieras mostrar. Si falta algo, te lo pediremos '
              'en 5 días; si no lo envías en 2 meses, se entiende que '
              'desistes. Con el reclamo completo, en 2 días hábiles lo '
              'marcamos "en trámite" y respondemos en máximo 15 días hábiles, '
              'que pueden ampliarse 8 más explicándote por qué.',
        ),
      ]),
    ]),
    PolicySection('9. Cómo eliminar tus datos', id: 'eliminar', [
      PolicyList([
        _t(
          'En la app',
          'Ajustes › Privacidad y seguridad › "Eliminar mi cuenta" o "Borrar '
              'todos mis datos".',
        ),
        _t(
          'Sin la app',
          'escríbenos a ${LegalInfo.email} desde el correo de tu cuenta y la '
              'eliminaremos. Al desinstalar Hoymoni se borra lo que había en '
              'el teléfono.',
        ),
      ]),
      const PolicyText(
        'Las copias que guardaste en Drive o en otro lugar son tuyas: bórralas '
        'allí.',
      ),
    ]),
    const PolicySection('10. Menores de edad', [
      PolicyText(
        'Hoymoni es para mayores de 18 años. Si crees que un menor creó una '
        'cuenta, escríbenos y la eliminaremos.',
      ),
    ]),
    const PolicySection('11. Cambios en esta política', [
      PolicyText(
        'Si cambia, la app te mostrará un resumen y te pedirá aceptarla para '
        'continuar. Si no estás de acuerdo, podrás hacer una copia de tus '
        'datos o borrarlos.',
      ),
    ]),
    const PolicySection('12. Vigencia', [
      PolicyText(
        'Versión $version, vigente desde el ${LegalInfo.effectiveDate}. Se rige '
        'por la Ley 1581 de 2012 y el Decreto 1377 de 2013 de Colombia.',
      ),
    ]),
  ];
}

/// La autorización que dio el usuario: qué versión y cuándo.
final class PrivacyConsent {
  const PrivacyConsent({required this.version, required this.acceptedAt});

  final String version;
  final DateTime acceptedAt;

  bool get isCurrent => version == PrivacyPolicy.version;
}
