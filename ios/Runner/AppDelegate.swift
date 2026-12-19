import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let files = FilesChannel()
  private let privacy = PrivacyCover()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    keepOutOfICloud()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Saca de la copia de iCloud las finanzas, los comprobantes y las copias
  /// internas, como en Android (D73, D76). Se marca la carpeta: vale para todo
  /// lo que SQLite cree adentro. Las mismas carpetas que `AppPaths` en Dart.
  /// Escrito pero no compilado ni probado.
  private func keepOutOfICloud() {
    let files = FileManager.default
    guard let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { return }
    for name in ["datos", "comprobantes", "respaldos"] {
      var folder = support.appendingPathComponent(name, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try folder.setResourceValues(values)
      } catch {
        NSLog("No se pudo excluir %@ de la copia de iCloud", name)
      }
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FinanzasChannels")
    else { return }
    let messenger = registrar.messenger()

    // Canal "finanzas/files" (D34, D42, D45): mismos métodos y respuestas que
    // en Android (MainActivity.kt).
    FlutterMethodChannel(name: "finanzas/files", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        self?.files.handle(call, result: result)
      }

    // Canal "finanzas/security" (D46): en iOS no se pueden bloquear las
    // capturas; se tapa el contenido en el selector de apps.
    FlutterMethodChannel(name: "finanzas/security", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "setSecure" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let args = call.arguments as? [String: Any]
        self?.privacy.enabled = (args?["enabled"] as? Bool) ?? false
        result(nil)
      }
  }
}

/// Ventana activa, para presentar los selectores del sistema.
private func topViewController() -> UIViewController? {
  let scene = UIApplication.shared.connectedScenes
    .compactMap { $0 as? UIWindowScene }
    .first { $0.activationState == .foregroundActive }
  var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
  while let presented = top?.presentedViewController { top = presented }
  return top
}

/// Selector de documentos, cámara y copias de seguridad.
/// No pide permisos de fotos: el usuario elige un archivo o toma una foto.
private final class FilesChannel: NSObject, UIDocumentPickerDelegate,
  UIImagePickerControllerDelegate, UINavigationControllerDelegate
{
  private static let maxBytes = 20 * 1024 * 1024
  private static let maxSide: CGFloat = 1600
  private static let jpegQuality: CGFloat = 0.8

  private var pending: FlutterResult?
  private var method = ""

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let known = ["pickFile", "pickAttachment", "takePhoto", "pickBackup"]
    guard known.contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "Ya hay un selector abierto", details: nil))
      return
    }
    guard let host = topViewController() else {
      result(FlutterError(code: "unavailable", message: "No hay una pantalla activa", details: nil))
      return
    }
    method = call.method
    if call.method == "takePhoto" {
      guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
        result(FlutterError(code: "unavailable", message: "No hay cámara disponible", details: nil))
        return
      }
      let picker = UIImagePickerController()
      picker.sourceType = .camera
      picker.delegate = self
      pending = result
      host.present(picker, animated: true)
      return
    }
    let args = call.arguments as? [String: Any]
    let mimes = (args?["mimeTypes"] as? [String]) ?? ["*/*"]
    // Los comodines ("image/*") no tienen UTType propio.
    var types: [UTType] = mimes.compactMap { mime in
      switch mime {
      case "*/*": return .item
      case "image/*": return .image
      default: return UTType(mimeType: mime)
      }
    }
    if call.method == "pickBackup" || types.isEmpty { types = [.item] }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    pending = result
    host.present(picker, animated: true)
  }

  private func finish(_ value: Any?) {
    let result = pending
    pending = nil
    result?(value)
  }

  // MARK: documentos

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if method == "pickBackup" { clearIncomingBackup() }
    finish(nil)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    guard let url = urls.first else {
      finish(nil)
      return
    }
    do {
      if method == "pickBackup" {
        finish(try copyBackup(url))
        return
      }
      let data = try Data(contentsOf: url)
      let type = UTType(filenameExtension: url.pathExtension)
      let mime = type?.preferredMIMEType ?? "application/octet-stream"
      if method == "pickAttachment", type?.conforms(to: .image) == true {
        guard let image = UIImage(data: data), let jpeg = compress(image) else {
          finish(FlutterError(code: "read", message: "No se pudo leer la imagen", details: nil))
          return
        }
        let name = url.deletingPathExtension().lastPathComponent + ".jpg"
        finish(["name": name, "mimeType": "image/jpeg", "bytes": FlutterStandardTypedData(bytes: jpeg)])
        return
      }
      guard data.count <= FilesChannel.maxBytes else {
        finish(FlutterError(code: "size", message: "El archivo es demasiado grande (máx. 20 MB)", details: nil))
        return
      }
      finish(["name": url.lastPathComponent, "mimeType": mime, "bytes": FlutterStandardTypedData(bytes: data)])
    } catch {
      finish(FlutterError(code: "read", message: error.localizedDescription, details: nil))
    }
  }

  /// La copia elegida se copia a la caché de la app (puede pesar decenas de
  /// MB) y se devuelve su ruta, como en Android.
  private func incomingBackupFolder() -> URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("respaldo-entrante", isDirectory: true)
  }

  private func clearIncomingBackup() {
    try? FileManager.default.removeItem(at: incomingBackupFolder())
  }

  private func copyBackup(_ url: URL) throws -> String {
    clearIncomingBackup()
    let folder = incomingBackupFolder()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let target = folder.appendingPathComponent(url.lastPathComponent)
    try FileManager.default.copyItem(at: url, to: target)
    return target.path
  }

  // MARK: cámara

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    finish(nil)
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    picker.dismiss(animated: true)
    guard let image = info[.originalImage] as? UIImage, let jpeg = compress(image) else {
      finish(FlutterError(code: "read", message: "No se pudo leer la foto", details: nil))
      return
    }
    let name = "foto-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
    finish(["name": name, "mimeType": "image/jpeg", "bytes": FlutterStandardTypedData(bytes: jpeg)])
  }

  /// Reduce la imagen a maxSide px en su lado mayor (con la orientación ya
  /// aplicada) y la guarda como JPEG.
  private func compress(_ image: UIImage) -> Data? {
    let side = max(image.size.width, image.size.height)
    let scale = side > FilesChannel.maxSide ? FilesChannel.maxSide / side : 1
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    return resized.jpegData(compressionQuality: FilesChannel.jpegQuality)
  }
}

/// "Ocultar en apps recientes": tapa la ventana cuando la app deja de estar
/// activa, para que el selector de apps no muestre saldos.
private final class PrivacyCover {
  var enabled = false {
    didSet { if !enabled { remove() } }
  }

  private var cover: UIView?

  init() {
    let center = NotificationCenter.default
    center.addObserver(
      forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.show() }
    center.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.remove() }
  }

  private func show() {
    guard enabled, cover == nil else { return }
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    guard let window else { return }
    let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    view.frame = window.bounds
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(view)
    cover = view
  }

  private func remove() {
    cover?.removeFromSuperview()
    cover = nil
  }
}
