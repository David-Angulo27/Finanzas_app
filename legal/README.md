# Páginas legales de Hoymoni

> **Desde la versión 1.1 (19-dic-2026) las páginas que valen son `docs/privacy.html` y `docs/delete-account.html`.** Las de esta
> carpeta son iguales y sirven hasta que GitHub Pages publique desde `/docs`. Pasos: [google-cloud-oauth.md](../docs/google-cloud-oauth.md).

| Archivo | Qué es | Dónde la pide Google Play |
|---|---|---|
| `politica-privacidad.html` | Política de privacidad y tratamiento de datos | Contenido de la app › Política de privacidad |
| `eliminar-cuenta.html` | Cómo eliminar la cuenta sin tener la app | Seguridad de los datos › URL para eliminar la cuenta |

**No se editan a mano.** Salen del mismo texto que muestra la app (`lib/domain/privacy/`).

## 1. Datos del responsable

Ya están puestos (11-dic-2026). Para cambiarlos:

En `lib/domain/privacy/legal_info.dart`:

| Dato | Qué poner |
|---|---|
| `responsible` | Tu nombre completo, o el de tu empresa. El mismo que verá la gente como desarrollador en Google Play |
| `address` | Dirección de contacto |
| `city` | Ciudad, por ejemplo: Bogotá |
| `email` | Correo que revises seguido. Mejor uno solo para Hoymoni |
| `phone` | Teléfono |
| `effectiveDate` | Día en que se publica, por ejemplo: 15 de enero de 2027 |

La ley colombiana exige esos datos (Decreto 1377 de 2013, artículo 13). **Serán públicos** en la web, en la app y en
este repositorio.

Luego, en la carpeta del proyecto:

```
dart run tool/legal_pages.dart
```

Rehace todas las páginas y dice si falta algún dato.

## 2. Publicarlas gratis con GitHub Pages

Las viejas ya están publicadas; para publicar las nuevas hay que pasar a **/docs**. Cada vez que se suben a `main`, GitHub las actualiza en unos minutos. Así se configuró:

1. Sube los cambios a la rama `main` de GitHub.
2. En github.com, abre el repositorio y entra en **Settings › Pages**.
3. En **Source** elige **Deploy from a branch**. En **Branch** elige **main** y **/docs**. Toca **Save**.
4. Espera unos minutos y abre estas direcciones en el celular:
   - Política: <https://david-angulo27.github.io/Finanzas_app/privacy.html>
   - Eliminar cuenta: <https://david-angulo27.github.io/Finanzas_app/delete-account.html>

El archivo `.nojekyll` de `docs/` hace que GitHub las publique tal cual.

## 3. Cuando cambie la política

1. Cambia el texto en `lib/domain/privacy/privacy_policy.dart`.
2. Sube `version` (de `1.0` a `1.1`) y escribe en `changes` qué cambió, en frases cortas.
3. Actualiza `effectiveDate` y corre `dart run tool/legal_pages.dart`.
4. Publica la app y las páginas. Al abrir la app, cada persona verá el resumen y deberá aceptarla para seguir.

Para corregir una falta de ortografía o un teléfono no hace falta subir la versión.
