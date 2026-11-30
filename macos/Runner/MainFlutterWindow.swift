import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  @IBAction func openArchiveSettings(_ sender: Any?) {
    guard let controller = contentViewController as? FlutterViewController else { return }
    FlutterMethodChannel(name: "record_everything/settings", binaryMessenger: controller.engine.binaryMessenger)
      .invokeMethod("open", arguments: nil)
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
