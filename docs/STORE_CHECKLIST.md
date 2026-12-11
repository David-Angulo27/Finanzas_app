# Lista de revisión para Google Play

Antes de cada publicación. La app no tiene licencia de ninguna marca de terceros (D63).

Qué responder en Play Console: [guia-play-console.md](guia-play-console.md).

## Ícono y nombre
- [ ] El ícono y el nombre son 100 % de Hoymoni. No aparecen nombres ni colores de bancos.

## Textos de la ficha
- [ ] El título y la descripción corta no mencionan bancos, billeteras ni franquicias.
- [ ] La descripción larga usa términos genéricos: "registra tus cuentas de ahorro, billeteras digitales y
      tarjetas de crédito".
- [ ] No se usan "oficial", "partner", "conectado a" ni "integración con" referidas a entidades.
- [ ] El aviso legal va al final de la descripción larga:

> Hoymoni es una app independiente para registrar tus finanzas. Los nombres de bancos, billeteras y
> franquicias se muestran solo como referencia para que identifiques tus cuentas, y pertenecen a sus
> respectivos titulares. Hoymoni no está afiliada, patrocinada ni respaldada por ninguna entidad financiera,
> y no se conecta con tus cuentas reales.

## Capturas y video
- [ ] Solo con el modo demo, que usa entidades ficticias: `flutter run -t lib/main_demo.dart`. No abre los
      datos reales del teléfono, pero se instala sobre la app: al terminar, volver a instalar la versión
      release (los datos se conservan).
- [ ] No usar como captura el paso "cuentas" del recorrido inicial ni los formularios de cuenta o tarjeta
      (muestran nombres reales como ejemplo), ni el selector de entidades.

## En la app
- [ ] Los nombres del catálogo (`lib/domain/institutions/institution.dart`) siguen vigentes.
- [ ] El aviso legal se ve en Ajustes › Acerca de.
- [ ] `flutter test test/app/third_party_brands_test.dart` pasa: sin archivos con nombres de marcas.
- [ ] La "G" de Google solo aparece en el inicio de sesión con Google.
