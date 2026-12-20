import 'dart:io';

import 'package:finanzas_app/domain/privacy/legal_info.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';

/// Hace las páginas web con la misma política que muestra la app (D73). Las
/// que valen son las de `docs/` (GitHub Pages); las de `legal/` son las
/// direcciones de antes, iguales. Correrla al cambiar la política o los marcadores:
///
///     dart run tool/legal_pages.dart
///
/// `test/domain/privacy_policy_test.dart` comprueba que estén al día.
void main() {
  legalPages().forEach((path, html) {
    File(path).writeAsStringSync(html);
    stdout.writeln('Hecha: $path');
  });
  final pending = LegalInfo.pendingIn(legalPages().values.join());
  if (pending.isNotEmpty) {
    stdout.writeln('Faltan por llenar: ${pending.join(', ')}');
  }
}

Map<String, String> legalPages() => {
  'docs/index.html': _home(),
  'docs/privacy.html': _policy('delete-account.html'),
  'docs/delete-account.html': _deleteAccount('privacy.html'),
  'legal/politica-privacidad.html': _policy('eliminar-cuenta.html'),
  'legal/eliminar-cuenta.html': _deleteAccount('politica-privacidad.html'),
};

/// La portada: Google la pide para la pantalla de permiso de Drive.
String _home() => _page(LegalInfo.app, '''
<h1>${LegalInfo.app}: tus finanzas personales, en tu teléfono</h1>
<p>${LegalInfo.app} registra tus gastos, ingresos, tarjetas, préstamos y presupuestos. Si lo activas, detecta tus compras en los SMS de tu banco y las deja listas para que las confirmes.</p>
<div class="resumen">
<h2>Para qué usa tu cuenta de Google</h2>
<ul>
  <li><strong>Entrar (opcional):</strong> tu nombre y tu correo, solo para identificarte.</li>
  <li><strong>Copias automáticas en Drive (opcional):</strong> guarda una copia cifrada en una carpeta oculta de tu propio Drive. No puede ver tus demás archivos, y nosotros no tenemos acceso a la copia.</li>
</ul>
</div>
<p><a href="privacy.html">${PrivacyPolicy.title}</a> · <a href="delete-account.html">Cómo eliminar tu cuenta y tus datos</a></p>
<p>Contacto: <a href="mailto:${_e(LegalInfo.email)}">${_e(LegalInfo.email)}</a></p>
''');

String _e(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _list(Iterable<({String? title, String text})> items) =>
    '<ul>\n${[for (final (:title, :text) in items) '  <li>${title == null ? '' : '<strong>${_e(title)}:</strong> '}${_e(text)}</li>'].join('\n')}\n</ul>';

String _policy(String deletePage) {
  final body = StringBuffer()
    ..writeln('<h1>${PrivacyPolicy.title} de ${LegalInfo.app}</h1>')
    ..writeln(
      '<p class="meta">Versión ${PrivacyPolicy.version} · Vigente desde el '
      '${_e(LegalInfo.effectiveDate)}</p>',
    )
    ..writeln('<div class="resumen">')
    ..writeln('<h2>En pocas palabras</h2>')
    ..writeln(
      _list([for (final t in PrivacyPolicy.summary) (title: null, text: t)]),
    )
    ..writeln('</div>');
  for (final section in PrivacyPolicy.sections) {
    final id = section.id;
    body.writeln(
      '<section${id == null ? '' : ' id="$id"'}>\n<h2>${_e(section.title)}</h2>',
    );
    for (final block in section.blocks) {
      body.writeln(switch (block) {
        PolicyText(:final text) => '<p>${_e(text)}</p>',
        PolicyList(:final items) => _list(items),
      });
    }
    body.writeln('</section>');
  }
  body.writeln(
    '<p class="pie"><a href="$deletePage">Cómo eliminar tu cuenta y '
    'tus datos</a></p>',
  );
  return _page('${PrivacyPolicy.title} — ${LegalInfo.app}', body.toString());
}

String _deleteAccount(String policyPage) {
  final email = _e(LegalInfo.email);
  return _page('Eliminar tu cuenta — ${LegalInfo.app}', '''
<h1>Eliminar tu cuenta de ${LegalInfo.app}</h1>
<p>Puedes eliminar tu cuenta y tus datos cuando quieras, gratis y sin dar explicaciones. ${LegalInfo.app} es publicada por ${_e(LegalInfo.responsible)}.</p>
<div class="resumen">
<h2>Desde la app</h2>
<ol>
  <li>Abre <strong>${LegalInfo.app}</strong> y toca <strong>Ajustes</strong>, abajo.</li>
  <li>En <strong>Privacidad y seguridad</strong>, toca <strong>Eliminar mi cuenta</strong>. Si no entraste con Google, toca <strong>Borrar todos mis datos</strong>.</li>
  <li>Si quieres conservar tus finanzas, toca <strong>Hacer copia primero</strong>.</li>
  <li>Si tienes activas las copias automáticas, marca <strong>Borrar también mis copias automáticas de Drive</strong>.</li>
  <li>Escribe <strong>BORRAR</strong> y confirma. Si usas PIN, te lo pedirá.</li>
</ol>
<p>La cuenta se elimina de inmediato y necesitas internet.</p>
</div>
<section>
<h2>Si ya no tienes la app</h2>
<p>Escríbenos a <a href="mailto:$email?subject=Eliminar%20mi%20cuenta%20de%20${LegalInfo.app}">$email</a> desde el correo de tu cuenta, con el asunto «Eliminar mi cuenta de ${LegalInfo.app}». La eliminaremos en máximo 15 días hábiles y te avisaremos.</p>
</section>
<section>
<h2>Tus copias automáticas de Google Drive</h2>
<p>Están en una carpeta oculta de tu propio Drive y solo tú puedes borrarlas: nosotros no tenemos acceso.</p>
<ul>
  <li><strong>Con la app:</strong> Ajustes › Copias de seguridad › <strong>Desactivar las copias automáticas</strong>, y marca <strong>Borrar también mis copias de Drive</strong>. También se quita el acceso de ${LegalInfo.app}.</li>
  <li><strong>Sin la app:</strong> en un computador abre <a href="https://drive.google.com">drive.google.com</a>, entra a <strong>Configuración › Administrar apps</strong>, busca ${LegalInfo.app} y elige <strong>Borrar los datos ocultos de la app</strong> y <strong>Desconectar de Drive</strong>.</li>
</ul>
</section>
<section>
<h2>Qué se borra</h2>
<ul>
  <li><strong>En internet:</strong> tu cuenta de ${LegalInfo.app}: nombre, correo, enlace a tu foto e identificador. Tu cuenta de Google sigue igual.</li>
  <li><strong>En tu teléfono:</strong> cuentas, movimientos, tarjetas, préstamos, presupuestos, comprobantes, PIN, ajustes y las copias que la app guardó antes de restaurar. Solo existen ahí: no tenemos una copia y no podemos recuperarlos. Si nos escribes por correo, bórralos tú desde la app o desinstalándola.</li>
</ul>
</section>
<section>
<h2>Qué se conserva</h2>
<ul>
  <li><strong>Copias internas de Google:</strong> puede tardar hasta 180 días en borrar tu cuenta también de ellas. Las direcciones IP las conserva unas semanas.</li>
  <li><strong>Tu solicitud:</strong> si nos escribes, guardamos el mensaje el tiempo necesario para demostrar que la atendimos.</li>
  <li><strong>Lo que tú guardaste:</strong> las copias y archivos que dejaste tú en Google Drive o en otro lugar. Bórralos allí.</li>
</ul>
</section>
<p class="pie"><a href="$policyPage">${PrivacyPolicy.title}</a></p>
''');
}

/// Los colores son los de la app (`AppPalette`).
String _page(String title, String body) =>
    '''
<!DOCTYPE html>
<!-- Hecha con tool/legal_pages.dart: no editar a mano. -->
<html lang="es-CO">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>${_e(title)}</title>
<style>
:root { --fondo: #fff; --tarjeta: #f4f4f6; --linea: #dddde2; --texto: #1c1c1e; --suave: #5f5f66; --marca: #14561a; }
@media (prefers-color-scheme: dark) {
  :root { --fondo: #131413; --tarjeta: #242320; --linea: #3a3935; --texto: #f2f1ec; --suave: #b3afa6; --marca: #95f347; }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--fondo); color: var(--texto); font: 1.0625rem/1.6 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; overflow-wrap: break-word; }
header { padding: 20px 20px 0; max-width: 46rem; margin: 0 auto; font-weight: 800; font-size: 1.25rem; color: var(--marca); }
main { max-width: 46rem; margin: 0 auto; padding: 8px 20px 56px; }
h1 { font-size: clamp(1.75rem, 6vw, 2.375rem); line-height: 1.15; margin: 20px 0 8px; text-wrap: balance; }
h2 { font-size: 1.25rem; line-height: 1.3; margin: 32px 0 8px; }
p { margin: 8px 0; }
ul, ol { margin: 8px 0; padding-left: 1.375rem; }
li { margin: 6px 0; }
a { color: var(--marca); text-underline-offset: 3px; }
a:focus-visible { outline: 3px solid var(--marca); outline-offset: 3px; border-radius: 4px; }
.meta { color: var(--suave); }
.resumen { background: var(--tarjeta); border-radius: 20px; padding: 16px 20px; margin: 20px 0; }
.resumen h2 { margin-top: 0; }
.pie { margin-top: 40px; padding-top: 20px; border-top: 1px solid var(--linea); }
</style>
</head>
<body>
<header>${LegalInfo.app}</header>
<main>
${body.trim()}
</main>
</body>
</html>
''';
