import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Two channels that make macOS a first-class host: key and pointer
    // injection, and the menu bar item that keeps the bridge reachable when the
    // window is closed.
    let messenger = flutterViewController.engine.binaryMessenger
    MacKeyInjection.shared.attach(to: messenger)
    MacMenuBar.shared.attach(to: messenger)

    super.awakeFromNib()
  }
}
