import Flutter
import PDFKit
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let files = FilesChannel()
  private let attachments = AttachmentChannel()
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

    // Canal "finanzas/attachments" (D84): como AttachmentChannel.kt.
    FlutterMethodChannel(name: "finanzas/attachments", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        self?.attachments.handle(call, result: result)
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

/// Selector de documentos y copias de seguridad. Los comprobantes van aparte
/// (AttachmentChannel).
private final class FilesChannel: NSObject, UIDocumentPickerDelegate {
  private static let maxBytes = 20 * 1024 * 1024

  private var pending: FlutterResult?
  private var method = ""

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let known = ["pickFile", "pickBackup"]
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
}

/// Comprobantes (D84): cámara, selector de fotos, documentos, miniaturas y
/// páginas de un PDF. Lo elegido queda en cachés/comprobantes-nuevos, con las
/// fotos comprimidas, como en Android. Solo la cámara pide permiso.
private final class AttachmentChannel: NSObject, UIDocumentPickerDelegate,
  PHPickerViewControllerDelegate, UIImagePickerControllerDelegate,
  UINavigationControllerDelegate
{
  private static let maxBytes = 10 * 1024 * 1024
  private static let maxItems = 10
  private static let longSide: CGFloat = 1600
  private static let shortSide: CGFloat = 1080
  private static let maxPixels: CGFloat = 12_000_000
  private static let quality: CGFloat = 0.8
  private static let thumbnailSide: CGFloat = 320

  private var pending: FlutterResult?
  private var preview: UIDocumentInteractionController?
  private let work = DispatchQueue(label: "comprobantes")

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let path = args["path"] as? String ?? ""
    switch call.method {
    case "takePhoto":
      guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
        result(FlutterError(code: "unavailable", message: "No hay cámara disponible", details: nil))
        return
      }
      let picker = UIImagePickerController()
      picker.sourceType = .camera
      picker.delegate = self
      present(picker, result)
    case "pickPhotos":
      var options = PHPickerConfiguration()
      options.filter = .images
      options.selectionLimit = AttachmentChannel.maxItems
      let picker = PHPickerViewController(configuration: options)
      picker.delegate = self
      present(picker, result)
    case "pickFiles":
      let mimes = args["mimeTypes"] as? [String] ?? []
      var types: [UTType] = mimes.compactMap { $0 == "image/*" ? .image : UTType(mimeType: $0) }
      if types.isEmpty { types = [.item] }
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
      picker.delegate = self
      picker.allowsMultipleSelection = true
      present(picker, result)
    case "takeLost":
      // iOS no cierra la app mientras se usa su cámara.
      result(nil)
    case "thumbnail":
      let target = URL(fileURLWithPath: args["target"] as? String ?? "")
      let isPdf = args["pdf"] as? Bool ?? false
      inBackground(result) {
        let side = AttachmentChannel.thumbnailSide
        let image =
          isPdf
          ? PDFDocument(url: URL(fileURLWithPath: path))?.page(at: 0)
            .map { AttachmentChannel.render($0, width: side) }
          : UIImage(contentsOfFile: path)
        guard let image = image else { return false }
        let scale = min(1, side / min(image.size.width, image.size.height))
        try FileManager.default.createDirectory(
          at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try AttachmentChannel.jpeg(image, scale: scale, quality: 0.75)?.write(to: target)
        return true
      }
    case "pdfCount":
      inBackground(result) {
        guard let pdf = PDFDocument(url: URL(fileURLWithPath: path)), !pdf.isLocked else {
          throw CocoaError(.fileReadNoPermission)
        }
        return pdf.pageCount
      }
    case "pdfPage":
      let index = args["page"] as? Int ?? 0
      let width = args["width"] as? Int ?? 1080
      inBackground(result) {
        guard let page = PDFDocument(url: URL(fileURLWithPath: path))?.page(at: index),
          let data = AttachmentChannel.render(page, width: CGFloat(width))
            .jpegData(compressionQuality: 0.9)
        else { throw CocoaError(.fileReadCorruptFile) }
        return FlutterStandardTypedData(bytes: data)
      }
    case "open":
      open(URL(fileURLWithPath: path), name: args["name"] as? String ?? "archivo", result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func present(_ picker: UIViewController, _ result: @escaping FlutterResult) {
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "Ya hay un selector abierto", details: nil))
      return
    }
    guard let host = topViewController() else {
      result(FlutterError(code: "unavailable", message: "No hay una pantalla activa", details: nil))
      return
    }
    pending = result
    host.present(picker, animated: true)
  }

  private func finish(_ files: [[String: Any]], skipped: [[String: Any]] = []) {
    DispatchQueue.main.async {
      let result = self.pending
      self.pending = nil
      result?(["files": files, "skipped": skipped])
    }
  }

  private func inBackground(_ result: @escaping FlutterResult, _ action: @escaping () throws -> Any?)
  {
    work.async {
      let value: Any?
      do { value = try action() } catch {
        value = FlutterError(code: "read", message: "No se pudo leer", details: nil)
      }
      DispatchQueue.main.async { result(value) }
    }
  }

  // MARK: cámara y fotos

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    finish([])
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    picker.dismiss(animated: true)
    let image = info[.originalImage] as? UIImage
    work.async {
      let name = "foto-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
      if let image = image, let file = self.saveImage(image, name: name) {
        self.finish([file])
      } else {
        self.finish([], skipped: [["name": name]])
      }
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    var files = [Int: [String: Any]]()
    var skipped = [[String: Any]]()
    let group = DispatchGroup()
    for (index, item) in results.enumerated() {
      group.enter()
      let name = (item.itemProvider.suggestedName ?? "foto") + ".jpg"
      item.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
        self.work.async {
          if let image = object as? UIImage, let file = self.saveImage(image, name: name) {
            files[index] = file
          } else {
            skipped.append(["name": name])
          }
          group.leave()
        }
      }
    }
    group.notify(queue: work) {
      self.finish(files.keys.sorted().compactMap { files[$0] }, skipped: skipped)
    }
  }

  // MARK: documentos

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    work.async {
      var files = [[String: Any]]()
      var skipped = [[String: Any]]()
      for url in urls {
        let name = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true {
          let jpgName = url.deletingPathExtension().lastPathComponent + ".jpg"
          if let image = UIImage(contentsOfFile: url.path),
            let file = self.saveImage(image, name: jpgName)
          {
            files.append(file)
          } else {
            skipped.append(["name": name])
          }
          continue
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        if size > AttachmentChannel.maxBytes {
          skipped.append(["name": name, "size": size])
          continue
        }
        do {
          let target = try self.newFile()
          try FileManager.default.copyItem(at: url, to: target)
          files.append([
            "name": name, "mimeType": type?.preferredMIMEType ?? "application/octet-stream",
            "path": target.path, "size": size,
          ])
        } catch {
          skipped.append(["name": name])
        }
      }
      self.finish(files, skipped: skipped)
    }
  }

  private func newFile() throws -> URL {
    let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("comprobantes-nuevos", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent(UUID().uuidString)
  }

  /// Lado mayor de 1600 px; en una imagen alargada, el ancho no baja de 1080.
  private func saveImage(_ image: UIImage, name: String) -> [String: Any]? {
    // En píxeles: `size` viene en puntos.
    let width = image.size.width * image.scale
    let height = image.size.height * image.scale
    var scale = min(
      1,
      max(
        AttachmentChannel.longSide / max(width, height),
        AttachmentChannel.shortSide / min(width, height)))
    let pixels = width * scale * height * scale
    if pixels > AttachmentChannel.maxPixels {
      scale *= (AttachmentChannel.maxPixels / pixels).squareRoot()
    }
    guard
      let data = AttachmentChannel.jpeg(
        image, scale: scale * image.scale, quality: AttachmentChannel.quality),
      let target = try? newFile(), (try? data.write(to: target)) != nil
    else { return nil }
    return ["name": name, "mimeType": "image/jpeg", "path": target.path, "size": data.count]
  }

  /// Con la orientación aplicada, fondo blanco y sin datos de la cámara.
  private static func jpeg(_ image: UIImage, scale: CGFloat, quality: CGFloat) -> Data? {
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      image.draw(in: CGRect(origin: .zero, size: size))
    }.jpegData(compressionQuality: quality)
  }

  private static func render(_ page: PDFPage, width: CGFloat) -> UIImage {
    let bounds = page.bounds(for: .cropBox)
    let scale = width / bounds.width
    let size = CGSize(width: width, height: bounds.height * scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      context.cgContext.translateBy(x: 0, y: size.height)
      context.cgContext.scaleBy(x: scale, y: -scale)
      page.draw(with: .cropBox, to: context.cgContext)
    }
  }

  // MARK: abrir

  private func open(_ source: URL, name: String, _ result: @escaping FlutterResult) {
    let failed = FlutterError(
      code: "unavailable", message: "No hay una app para abrir este archivo", details: nil)
    guard let host = topViewController() else {
      result(failed)
      return
    }
    do {
      let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("compartir", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let copy = folder.appendingPathComponent(name)
      try? FileManager.default.removeItem(at: copy)
      try FileManager.default.copyItem(at: source, to: copy)
      let controller = UIDocumentInteractionController(url: copy)
      preview = controller
      let opened = controller.presentOpenInMenu(from: host.view.bounds, in: host.view, animated: true)
      result(opened ? nil : failed)
    } catch {
      result(failed)
    }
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
