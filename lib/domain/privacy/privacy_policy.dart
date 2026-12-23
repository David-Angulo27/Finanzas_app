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
  static const version = '1.14';

  /// Qué cambió frente a la versión anterior. Vacío en la primera.
  static const changes = <String>[
    'Si un recibo no tiene QR, puedes tomarle una foto o elegir un pantallazo '
        '(por ejemplo, de Nequi o Daviplata) o un PDF para llenar el '
        'movimiento. La app lee el texto de esa imagen en tu teléfono, sin '
        'internet, y no guarda ese texto: solo los datos que revises y guardes.',
    'La foto o el archivo queda como comprobante del movimiento, y lo puedes '
        'quitar. Si el recibo trae un NIT, la app recuerda el nombre y la '
        'categoría que le pones, como con las facturas electrónicas.',
  ];

  static const title = 'Política de privacidad';

  static const consent =
      'Acepto la Política de privacidad y autorizo el tratamiento de mis '
      'datos personales.';

  /// Lo esencial, en pocas líneas.
  static const summary = [
    'Tus cuentas, gastos, tarjetas y comprobantes se guardan en tu teléfono. '
        'No los recibimos ni podemos verlos.',
    'Si lo activas, se guarda una copia cifrada en tu propio Google Drive. No '
        'tenemos acceso a ella.',
    'Si la activas, tus movimientos van también a una hoja de Google Sheets '
        'en tu Drive, sin pasar por nosotros.',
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
              'pagos recurrentes y aportes a ahorros (con lo que confirmaste u '
              'omitiste de cada uno). De una tarjeta o cuenta solo se guardan los '
              'últimos 4 dígitos; nunca pedimos el número completo ni claves '
              'bancarias. Si quieres, la llave Bre-B de una cuenta, que sirve '
              'para recibir dinero.',
        ),
        _t(
          'Otras personas',
          'los nombres y notas que escribas al anotar deudas o gastos '
              'compartidos.',
        ),
        _t(
          'Comprobantes',
          'las fotos y los archivos que adjuntes (PDF, Word, Excel, texto, XML '
              'o ZIP). A las fotos se les quita la ubicación; los archivos se '
              'guardan tal como están.',
        ),
        _t(
          'Facturas electrónicas',
          'si escaneas el código QR de una factura: el CUFE (su código único), '
              'el NIT del comercio y el número de la factura, junto al gasto. '
              'El QR se lee en tu teléfono, sin internet.',
        ),
        _t(
          'Recibos y pantallazos',
          'si eliges leer uno: el texto de la imagen se lee en tu teléfono, '
              'sin internet, para llenar el valor, la fecha, el comercio y el '
              'NIT. El lector lo instala Google Play una sola vez; la imagen no '
              'se le envía. Ese texto no se guarda; solo lo que revises y '
              'guardes, y la imagen como comprobante si la dejas.',
        ),
        _t(
          'Pagos detectados',
          'el tipo, el valor, la moneda, el comercio, la fecha y los últimos 4 '
              'dígitos. Pueden venir de los SMS de tu banco, si das el permiso '
              'de SMS; de los avisos de Google Wallet y de las apps de bancos '
              'que elijas; o de un mensaje que pegues o compartas. El mensaje '
              'completo no se guarda; si no se entiende bien, queda un '
              'fragmento con los datos sensibles tapados hasta que lo revises.',
        ),
        _t(
          'Lo que la app recuerda',
          'el nombre, la categoría y la cuenta que le pones a un comercio (o '
              'al NIT de una factura), y los formatos de mensajes que le '
              'enseñas, para leer mejor el siguiente pago.',
        ),
        _t(
          'Copias antes de restaurar',
          'cada vez que restauras una copia de seguridad, la app guarda antes '
              'una de lo que tenías, para que puedas deshacerlo.',
        ),
        _t(
          'Copias automáticas en Drive (si las activas)',
          'una copia de tus finanzas, tus ajustes y, si no los dejas por '
              'fuera, tus comprobantes, sin el PIN. Se cifra en tu teléfono con una contraseña que solo tú '
              'conoces y se guarda en una carpeta oculta de tu propio Google '
              'Drive. En el teléfono queda el correo de la cuenta donde se '
              'guardan.',
        ),
        _t(
          'Seguridad y ajustes',
          'tu PIN, protegido para que no se pueda leer, tus preferencias y la '
              'fecha y la versión de esta política que aceptaste. Tu huella y '
              'tu rostro los comprueba el teléfono: la app nunca los recibe.',
        ),
        _t(
          'Tu teléfono',
          'la marca y si le ahorra batería a Hoymoni. Solo se miran para '
              'mostrarte los pasos que evitan que la captura automática se '
              'detenga: no se guardan ni se envían.',
        ),
      ]),
      const PolicyText(
        'En tu Google Drive, solo si activas la exportación a Google Sheets:',
      ),
      PolicyList([
        _t(
          'Exportación a Google Sheets (opcional)',
          'si la activas, Hoymoni crea en tu Google Drive una carpeta llamada '
              '"Hoymoni" y, dentro, una hoja de cálculo llamada "Hoymoni", donde '
              'guarda tus movimientos: fecha, tipo, categoría, descripción, '
              'cuenta, destino, tarjeta débito (su nombre y los últimos 4 '
              'dígitos), cuotas, monto, moneda, un identificador del '
              'movimiento, lo pagado en otra divisa y la tasa de cambio, más un '
              'resumen por mes y por categoría. La hoja se actualiza cuando '
              'tocas "Exportar ahora" y una vez por semana, con la app cerrada, '
              'si dejas activa esa opción. La app solo puede ver y modificar '
              'los archivos que ella misma crea; no tiene acceso al resto de tu '
              'Drive. Los datos van directamente de tu teléfono a tu cuenta de '
              'Google: Hoymoni no tiene servidores, no recibe copia, no los usa '
              'para publicidad, no los vende y no los comparte con terceros. '
              'La hoja no va cifrada: la puede leer quien entre a tu Drive o a '
              'quien se la compartas. En el teléfono quedan el correo de la '
              'cuenta y el identificador de la hoja. Puedes desconectar esta '
              'función en Ajustes › Google Sheets o quitar el acceso en '
              'myaccount.google.com/permissions; la hoja seguirá en tu Drive '
              'hasta que la borres. El uso que Hoymoni hace de la información '
              'recibida de las API de Google cumple con la Política de datos '
              'de usuario de los servicios de API de Google, incluidos los '
              'requisitos de Uso Limitado.',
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
        _p(
          'Guardar tus copias y exportar tus movimientos a Google Sheets, en '
          'tu propio Drive, si los activas.',
        ),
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
          'entrega los formatos para entender los mensajes de los bancos. Al '
              'descargarlos ve tu dirección IP, pero no recibe tus mensajes ni '
              'datos tuyos.',
        ),
        _t(
          'Google Drive y Google Sheets (si activas las copias automáticas o '
              'la exportación)',
          'guarda la copia y los comprobantes, cifrados, en una carpeta oculta '
              'de tu Drive, a la que solo accede Hoymoni con tu autorización; '
              'y, si activas la exportación, la hoja "Hoymoni", sin cifrar, en '
              'la carpeta "Hoymoni" de tu Drive. El uso y la '
              'transferencia de la información recibida de las APIs de Google '
              'se ajustan a la Política de datos de usuario de los servicios '
              'de API de Google (Google API Services User Data Policy), '
              'incluidos los requisitos de uso limitado.',
        ),
        _t(
          'Compartir',
          'puedes compartir una deuda, un préstamo, un gasto compartido, un '
              'movimiento o una compra a cuotas con la aplicación que elijas '
              '(por ejemplo, WhatsApp o correo). Antes '
              'de enviar, verás una vista previa con exactamente lo que se '
              'compartirá. Hoymoni no agrega saldos de cuentas, bancos ni datos '
              'de tarjetas a lo que compartes, y no recibe copia de lo que '
              'compartes. Los comprobantes (fotos o archivos) solo se envían si '
              'tú los incluyes en la vista previa, y van tal como los guardaste, '
              'con lo que contengan. Lo que envíes queda sujeto a las políticas '
              'de la aplicación que uses.',
        ),
        _t(
          'Frankfurter (tasas de cambio de referencia, si están encendidas)',
          'una vez al día, Hoymoni pide a Frankfurter (frankfurter.dev) las '
              'tasas oficiales de los bancos centrales. Solo envía los códigos '
              'de las monedas, los mismos para todas las personas; nunca tus '
              'montos, cuentas, movimientos ni datos de tu cuenta. Como '
              'cualquier sitio web, Frankfurter ve la dirección IP de tu '
              'conexión. Se apagan en Ajustes › Tasas guardadas.',
        ),
        _t(
          'Google Forms (si nos envías una sugerencia)',
          'Ajustes › Envíanos tus sugerencias abre un formulario de Google '
              'Forms en tu navegador. Hoymoni no le pasa ningún dato tuyo: solo '
              'recibimos, por medio de Google, lo que tú escribas en él. No pide '
              'tu nombre ni tu correo; no escribas montos ni datos de tus '
              'cuentas o tarjetas. Lo que envíes queda también sujeto a la '
              'política de privacidad de Google.',
        ),
        _t(
          'Quien tú elijas',
          'cuando guardas tú una copia en Google Drive o en otro lugar, '
              'exportas un archivo o lo compartes, rige la política de ese '
              'servicio.',
        ),
        _t(
          'Autoridades',
          'solo si la ley nos obliga, y solo lo que tengamos: los datos de tu '
              'cuenta y lo que nos hayas escrito.',
        ),
      ]),
      const PolicyText(
        'Para leer un mensaje, la app usa primero plantillas y reglas propias. '
        'Si no alcanzan, y solo en teléfonos compatibles, usa Gemini Nano, la '
        'inteligencia artificial de Google, por medio de ML Kit. Funciona en '
        'tu teléfono y sin internet: recibe el texto con los datos sensibles '
        'tapados y no se entrena con tus mensajes. El modelo se descarga solo '
        'si tú lo pides. La app desactiva el envío de estadísticas de ML Kit.',
      ),
      const PolicyText(
        'También puedes enseñarle un formato: señalas en un mensaje cuál es el '
        'valor o el comercio, y la app guarda en tu teléfono solo las palabras '
        'que rodean cada dato, no el mensaje.',
      ),
    ]),
    PolicySection('5. Permisos del teléfono y por qué los usamos', [
      const PolicyText(
        'Tú decides si das estos. Sin ellos la app sigue funcionando:',
      ),
      PolicyList([
        _t(
          'Mensajes SMS (recibir y leer)',
          'para registrar automáticamente las compras que te notifica tu '
              'banco, incluso cuando la app está cerrada o no la estás usando. '
              'Los mensajes se revisan en tu teléfono y se guardan solo el '
              'tipo, el valor, la moneda, el comercio, los últimos 4 dígitos y '
              'la fecha; el texto completo no se guarda. La app descarta los '
              'códigos de verificación y los mensajes que no son de bancos. Si '
              'lo pides, importa los mensajes bancarios de los últimos '
              '90 días. Sin este permiso, registras tus gastos a mano o pegas '
              'el mensaje.',
        ),
        _t(
          'Acceso a notificaciones',
          'para detectar tus pagos, incluso cuando la app está cerrada o no la '
              'estás usando. Solo lee los avisos de Google Wallet y de las apps '
              'de bancos que elijas, nunca los de las apps de mensajes. Los '
              'revisa en tu teléfono y descarta los que no son pagos. Si no lo '
              'das, registras tus gastos a mano.',
        ),
        _t(
          'Google Drive (carpeta de la app)',
          'para guardar, mostrarte y borrar tus copias automáticas, si las '
              'activas o si quieres restaurar una. Solo permite usar la '
              'carpeta oculta de Hoymoni: la app no puede ver tus demás '
              'archivos. Te lo pide Google, no el teléfono. Si no lo das, '
              'puedes hacer copias a mano.',
        ),
        _t(
          'Google Drive (archivos que crea la app)',
          'para crear y actualizar la carpeta y la hoja "Hoymoni", si activas '
              'la exportación a Google Sheets. Solo permite usar los archivos '
              'que la app misma crea: no puede ver tus demás archivos. Te lo '
              'pide Google, no el teléfono. Si no lo das, puedes exportar a '
              'Excel o CSV.',
        ),
        _t(
          'Notificaciones',
          'para recordarte pagos y copias, avisarte si tu hoja de Google Sheets '
              'no se pudo actualizar o si llegas al límite de un '
              'presupuesto y mostrarte los pagos detectados. Si no lo das, no '
              'recibes avisos.',
        ),
        _t(
          'Cámara',
          'para leer el código QR de una factura y tomar la foto de un recibo '
              'o de un comprobante. Se pide al usar una de ellas, solo si '
              'falta. Lo que ve la cámara al escanear se analiza en tu teléfono '
              'y no se guarda; una foto, solo si la dejas como comprobante. Si '
              'no lo das, eliges una imagen o un archivo.',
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
          'para entrar con Google, descargar los formatos de los mensajes de '
              'los bancos y las tasas de cambio de referencia, subir tus copias '
              'a Drive y actualizar tu hoja de Google Sheets, si las activas.',
        ),
        _t(
          'Estado de la conexión',
          'para saber si hay internet, al entrar con Google, subir una copia o '
              'actualizar tu hoja.',
        ),
        _t(
          'Saber que el teléfono se reinició',
          'para volver a programar tus recordatorios, tus copias y tu hoja.',
        ),
        _t(
          'Terminar lo que empezó',
          'para acabar de leer un SMS, de subir una copia o de actualizar tu '
              'hoja aunque la pantalla esté apagada.',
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
        'La app no pide ubicación, contactos, calendario, micrófono ni acceso a '
        'tus archivos, y no puede enviar SMS: para un comprobante o una '
        'factura se abre el selector del teléfono y solo recibe lo que elijas. '
        'Tampoco cambia por su cuenta el ahorro de batería: te muestra los '
        'pasos y tú decides. En iPhone, el sistema sí te pide permiso para '
        'usar la cámara y para guardar un comprobante en tus fotos. '
        'Los permisos se explican y se cambian en Ajustes › Privacidad y '
        'seguridad › Permisos.',
      ),
      PolicyList([
        _t(
          'Recordatorios en el calendario',
          'Hoymoni no lee ni modifica tu calendario y no pide permiso para '
              'acceder a él. Al tocar "Agregar al calendario" en un pago '
              'recurrente, en un préstamo, en una tarjeta de crédito o en un '
              'avance, la app '
              'abre tu aplicación de calendario con los datos del pago: el '
              'nombre que le diste, la fecha y, si lo activas, el monto (en '
              'las tarjetas nunca, porque cambia cada mes). '
              'Tú decides si lo guardas. Lo que guardes queda en tu calendario '
              'y se rige por la política de tu proveedor, como Google Calendar '
              'o iCloud.',
        ),
      ]),
    ]),
    PolicySection('6. Cómo se protegen', [
      PolicyList([
        _p(
          'Tus finanzas están en una carpeta privada que las demás apps no '
          'pueden abrir. Ahí no llevan un cifrado propio: las protegen el '
          'cifrado y el bloqueo de pantalla de tu teléfono.',
        ),
        _p('Puedes bloquear la app con PIN, huella o rostro.'),
        _p('Puedes ocultar tus cifras y la vista previa de la app.'),
        _p(
          'Las copias de seguridad que guardas fuera de la app van cifradas '
          'con tu contraseña. Los archivos de Excel o CSV que exportas no van '
          'cifrados: cualquiera que los tenga puede leerlos.',
        ),
        _p(
          'Las copias automáticas en Drive, si las activas, también van '
          'cifradas con tu contraseña antes de salir del teléfono, y cada '
          'comprobante igual. Google ve cuántos archivos hay, cuánto pesan y '
          'cuándo se subieron, pero no lo que contienen. La contraseña no se '
          'guarda; la clave que sale de ella queda protegida en el almacén '
          'seguro de tu teléfono.',
        ),
        _p(
          'La hoja de Google Sheets, si la activas, no va cifrada: la protege '
          'tu cuenta de Google. Hoymoni escribe los textos tal como están, '
          'nunca como fórmulas.',
        ),
        _p(
          'Las copias que la app hace antes de restaurar no llevan contraseña. '
          'Quedan en esa misma carpeta privada y no salen de tu teléfono.',
        ),
        _p(
          'Al exportar un archivo, compartir un comprobante o guardar una '
          'copia fuera, la app deja uno temporal en su carpeta privada, que '
          'después se limpia. También se '
          'borra con "Borrar todos mis datos".',
        ),
        _p(
          'El respaldo automático de Android en la nube está apagado para '
          'Hoymoni. Es distinto de las copias de Hoymoni en Drive, que son '
          'opcionales y van cifradas.',
        ),
        _p(
          'Si pasas tus apps directamente de un Android a otro, tus finanzas '
          'pueden pasar también, pero no el PIN: créalo de nuevo.',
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
          'hasta que los borres o desinstales la app. Los movimientos que '
              'elimines dejan de verse y de contar enseguida, y se borran del '
              'todo a los 30 días, con sus comprobantes. Los pagos detectados '
              'que descartes también se borran a los 30 días.',
        ),
        _t(
          'Las copias antes de restaurar',
          'quedan las últimas 3, hasta que otras las reemplacen, borres todos '
              'tus datos o desinstales la app.',
        ),
        _t(
          'En tu Google Drive',
          'se guardan las últimas 5 copias automáticas, hasta que las borres, '
              'y los comprobantes que usa alguna de ellas. '
              'Al desactivar la función dejan de hacerse y puedes borrar '
              'también las que ya están. La hoja "Hoymoni" de Google Sheets, '
              'si la activas, queda hasta que la borres: al desconectarla, la '
              'app deja de actualizarla, pero no la borra.',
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
        'Una copia de seguridad guarda lo que había ese día: lo que elimines '
        'después puede seguir dentro de ella hasta que se borre esa copia.',
      ),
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
              'todos mis datos". Ahí mismo puedes borrar también tus copias '
              'automáticas de Drive y quitar el acceso.',
        ),
        _t(
          'Tus copias automáticas de Drive',
          'en Ajustes › Copias de seguridad puedes borrarlas, desactivarlas y '
              'quitar el acceso de Hoymoni. También desde tu cuenta de Google: '
              'Drive › Configuración › Administrar apps.',
        ),
        _t(
          'Tu hoja de Google Sheets',
          'en Ajustes › Google Sheets puedes desconectarla. La hoja y la '
              'carpeta "Hoymoni" las borras tú desde tu Google Drive. Al borrar '
              'todos tus datos, la app también la desconecta, pero no la borra.',
        ),
        _t(
          'Sin la app',
          'sigue los pasos de ${LegalInfo.deletePage} o escríbenos a '
              '${LegalInfo.email} desde el correo de tu cuenta y la '
              'eliminaremos. Al desinstalar Hoymoni se borra lo que había en '
              'el teléfono; las copias de Drive las borras desde tu cuenta de '
              'Google.',
        ),
      ]),
      const PolicyText(
        'Las copias que guardaste tú en Drive o en otro lugar son tuyas: '
        'bórralas allí.',
      ),
    ]),
    const PolicySection('10. En iPhone', [
      PolicyText(
        'La captura automática de pagos todavía no está disponible en iPhone: '
        'ahí registras tus gastos a mano o pegas el mensaje de tu banco. Las '
        'copias automáticas en Google Drive y la exportación a Google Sheets '
        'tampoco están disponibles todavía; puedes hacer copias a mano y '
        'exportar a Excel o CSV.',
      ),
    ]),
    const PolicySection('11. Menores de edad', [
      PolicyText(
        'Hoymoni es para mayores de 18 años. Si crees que un menor creó una '
        'cuenta, escríbenos y la eliminaremos.',
      ),
    ]),
    const PolicySection('12. Cambios en esta política', [
      PolicyText(
        'Si cambia, la app te mostrará un resumen y te pedirá aceptarla para '
        'continuar. Si no estás de acuerdo, podrás hacer una copia de tus '
        'datos o borrarlos.',
      ),
    ]),
    const PolicySection('13. Vigencia', [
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
