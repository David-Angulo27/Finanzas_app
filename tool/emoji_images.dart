// Convierte los dibujos SVG de Hoymoni en las imágenes de la app (D83):
//
//   dart run tool/emoji_images.dart <carpeta con los .svg>
//
// Deja dos juegos en assets/emojis/: `light` y `dark`, iguales salvo un borde
// muy fino que los separa del fondo de cada tema. Usa Chrome, que debe estar
// instalado. Para cambiar un dibujo: reemplazar su .svg y volver a correrlo.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Lado de la imagen: alcanza para el tamaño más grande en que se muestra.
const _side = 192;

/// Espacio alrededor, para que el borde no se corte.
const _margin = 5;

/// Grosor del borde.
const _outline = 3;

/// Los mismos de la paleta: `inkSoft` en claro, `chalk` en oscuro.
const _themes = {
  'light': 'rgba(95,95,102,.35)',
  'dark': 'rgba(242,241,236,.55)',
};

const _chromes = [
  r'C:\Program Files\Google\Chrome\Application\chrome.exe',
  r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome',
];

Future<void> main(List<String> args) async {
  if (args.length != 1 || !Directory(args.single).existsSync()) {
    stderr.writeln('Uso: dart run tool/emoji_images.dart <carpeta de .svg>');
    exit(64);
  }
  final chrome = _chromes.where((p) => File(p).existsSync()).firstOrNull;
  if (chrome == null) {
    stderr.writeln('No encontré Chrome.');
    exit(69);
  }
  final svgs = {
    for (final f in Directory(args.single).listSync().whereType<File>())
      if (f.path.endsWith('.svg'))
        f.uri.pathSegments.last.replaceAll('.svg', ''): base64Encode(
          f.readAsBytesSync(),
        ),
  };

  // Chrome abre la página desde aquí y devuelve las imágenes al terminar.
  final temp = Directory.systemTemp.createTempSync('hoymoni_emojis');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final done = Completer<Map<String, dynamic>>();
  server.listen((request) async {
    if (request.method == 'POST') {
      final body = await utf8.decodeStream(request);
      done.complete(jsonDecode(body) as Map<String, dynamic>);
    } else if (request.uri.path == '/') {
      request.response
        ..headers.contentType = ContentType.html
        ..write(_page(svgs));
    } else {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  });
  final profile = '${temp.path}${Platform.pathSeparator}profile';
  await Process.start(chrome, [
    '--headless=new',
    '--disable-gpu',
    '--no-first-run',
    '--remote-debugging-port=0',
    '--user-data-dir=$profile',
    'http://127.0.0.1:${server.port}/',
  ], mode: ProcessStartMode.detached);
  try {
    final images = await done.future.timeout(const Duration(minutes: 2));
    var bytes = 0;
    for (final MapEntry(:key, :value) in images.entries) {
      final data = base64Decode((value as String).split(',').last);
      bytes += data.length;
      File('assets/emojis/$key.webp')
        ..createSync(recursive: true)
        ..writeAsBytesSync(data);
    }
    stdout.writeln('${images.length} imágenes, ${bytes ~/ 1024} KB.');
  } finally {
    await _close(profile);
    await server.close(force: true);
    await Future<void>.delayed(const Duration(seconds: 1));
    try {
      temp.deleteSync(recursive: true);
    } on FileSystemException {
      // Chrome a veces tarda en soltar su carpeta temporal.
    }
  }
}

/// Chrome se separa del proceso que lo abre: se le pide que se cierre.
Future<void> _close(String profile) async {
  final port = File('$profile${Platform.pathSeparator}DevToolsActivePort');
  if (!port.existsSync()) return;
  final [number, path, ...] = port.readAsLinesSync();
  final socket = await WebSocket.connect('ws://127.0.0.1:$number$path');
  socket.add(jsonEncode({'id': 1, 'method': 'Browser.close'}));
  await socket.drain<void>().timeout(
    const Duration(seconds: 10),
    onTimeout: () {},
  );
}

String _page(Map<String, String> svgs) =>
    '''
<!doctype html><meta charset="utf-8"><body><script>
const out = {}, svgs = ${jsonEncode(svgs)}, themes = ${jsonEncode(_themes)};
(async () => {
  for (const [name, data] of Object.entries(svgs)) {
    const img = new Image();
    img.src = 'data:image/svg+xml;base64,' + data;
    await img.decode();
    for (const [theme, color] of Object.entries(themes)) {
      const c = document.createElement('canvas');
      c.width = c.height = $_side;
      const g = c.getContext('2d');
      g.filter = [[$_outline, 0], [-$_outline, 0], [0, $_outline], [0, -$_outline]]
        .map(([x, y]) => `drop-shadow(\${x}px \${y}px 0 \${color})`).join(' ');
      g.drawImage(img, $_margin, $_margin, ${_side - 2 * _margin}, ${_side - 2 * _margin});
      out[theme + '/' + name] = c.toDataURL('image/webp', 0.92);
    }
  }
  await fetch('/', {method: 'POST', body: JSON.stringify(out)});
})();
</script></body>
''';
