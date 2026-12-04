import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var export: (folder: URL, result: FlutterResult)?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IndexPrivatePdf") else { return }
    FlutterMethodChannel(name: "index_logistics/private_pdf", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "save" || call.method == "saveReceipt" else { result(FlutterMethodNotImplemented); return }
        guard let self = self else { result(FlutterError(code: "EXPORT_UNAVAILABLE", message: nil, details: nil)); return }
        self.savePrivatePdf(call.arguments, receipt: call.method == "saveReceipt", result: result)
      }
  }

  private func savePrivatePdf(_ arguments: Any?, receipt: Bool, result: @escaping FlutterResult) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    guard export == nil, let data = (arguments as? FlutterStandardTypedData)?.data,
          (10...2097152).contains(data.count),
          var presenter = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
      result(FlutterError(code: "EXPORT_UNAVAILABLE", message: nil, details: nil))
      return
    }
    while let presented = presenter.presentedViewController { presenter = presented }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("index-private-pdf", isDirectory: true)
    let file = folder.appendingPathComponent(receipt ? "index-payment-receipt.csv" : "claim-evidence.pdf")
    do {
      if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      try data.write(to: file, options: [.atomic, .completeFileProtection])
      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      } else {
        picker = UIDocumentPickerViewController(url: file, in: .exportToService)
      }
      picker.delegate = self
      export = (folder, result)
      presenter.present(picker, animated: true)
    } catch {
      try? FileManager.default.removeItem(at: folder)
      result(FlutterError(code: "EXPORT_UNAVAILABLE", message: nil, details: nil))
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finishExport(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishExport(false)
  }

  private func finishExport(_ saved: Bool) {
    guard let current = export else { return }
    export = nil
    try? FileManager.default.removeItem(at: current.folder)
    current.result(saved)
  }
}
