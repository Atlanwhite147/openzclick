import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // Closing the window keeps the application alive: it lives in the menu bar,
  // and a rider who closes the window still wants the bridge running.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

/// Keyboard and pointer injection with `CGEvent`.
///
/// `CGEvent.post` needs the Accessibility permission, granted once by the rider
/// in System Settings. The first press asks for it instead of failing silently:
/// an event posted without the permission is dropped by the window server and
/// nothing says so, which is why `AXIsProcessTrusted` is checked first and the
/// call answers an error the interface can show.
final class MacKeyInjection: NSObject {
  static let shared = MacKeyInjection()

  private var channel: FlutterMethodChannel?

  func attach(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "openzclick/injection",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "available":
        result(MacKeyInjection.trusted(prompt: false))
      case "key":
        guard let arguments = call.arguments as? [String: Any],
              let name = arguments["name"] as? String else {
          result(FlutterError(code: "bad-arguments", message: "name is required", details: nil))
          return
        }
        do {
          try MacKeyInjection.press(name: name)
          result(true)
        } catch let error as InjectionError {
          result(FlutterError(code: error.code, message: error.message, details: nil))
        } catch {
          result(FlutterError(code: "injection-failed", message: "\(error)", details: nil))
        }
      case "tap":
        guard let arguments = call.arguments as? [String: Any],
              let x = arguments["x"] as? Double,
              let y = arguments["y"] as? Double else {
          result(FlutterError(code: "bad-arguments", message: "x and y are required", details: nil))
          return
        }
        do {
          try MacKeyInjection.tap(x: x, y: y)
          result(true)
        } catch let error as InjectionError {
          result(FlutterError(code: error.code, message: error.message, details: nil))
        } catch {
          result(FlutterError(code: "injection-failed", message: "\(error)", details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  struct InjectionError: Error {
    let code: String
    let message: String
  }

  /// Whether the application may post events, asking the system once.
  static func trusted(prompt: Bool) -> Bool {
    if AXIsProcessTrusted() { return true }
    if prompt {
      let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(options)
    }
    return false
  }

  /// Posts a key press and its release, the pair the applications poll for.
  static func press(name: String) throws {
    guard trusted(prompt: true) else {
      throw InjectionError(
        code: "not-trusted",
        message: "openzclick needs the Accessibility permission: System Settings, "
          + "Privacy and Security, Accessibility"
      )
    }
    guard let code = virtualKey(for: name) else {
      throw InjectionError(code: "unknown-key", message: "unknown key: \(name)")
    }
    let source = CGEventSource(stateID: .hidSystemState)
    guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else {
      throw InjectionError(code: "injection-failed", message: "the event could not be created")
    }
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }

  /// Clicks at a fraction of the screen, the coordinates the interface stores.
  static func tap(x: Double, y: Double) throws {
    guard trusted(prompt: true) else {
      throw InjectionError(
        code: "not-trusted",
        message: "openzclick needs the Accessibility permission: System Settings, "
          + "Privacy and Security, Accessibility"
      )
    }
    guard let screen = NSScreen.main else {
      throw InjectionError(code: "injection-failed", message: "no screen to click on")
    }
    let frame = screen.frame
    let point = CGPoint(
      x: frame.origin.x + min(max(x, 0), 1) * frame.width,
      y: frame.origin.y + (1 - min(max(y, 0), 1)) * frame.height
    )
    let source = CGEventSource(stateID: .hidSystemState)
    let down = CGEvent(
      mouseEventSource: source,
      mouseType: .leftMouseDown,
      mouseCursorPosition: point,
      mouseButton: .left
    )
    let up = CGEvent(
      mouseEventSource: source,
      mouseType: .leftMouseUp,
      mouseCursorPosition: point,
      mouseButton: .left
    )
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
  }

  /// Virtual key codes of a US layout, plus the arrows.
  ///
  /// The codes are the hardware ones: the name comes from the key profile of the
  /// application being driven, and every application in the profiles uses
  /// printable Latin keys or an arrow.
  static func virtualKey(for name: String) -> CGKeyCode? {
    let lower = name.lowercased()
    let table: [String: CGKeyCode] = [
      "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8,
      "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
      "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
      "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33,
      "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
      ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
      "space": 49, "return": 36, "tab": 48, "escape": 53,
      "left": 123, "right": 124, "down": 125, "up": 126,
    ]
    return table[lower]
  }
}

/// The status item: state and one button, without a window in front.
///
/// The window is still there for the rider who wants it; the menu bar item is
/// what makes the bridge usable as a background application, which is what a
/// rider mid-ride needs. The state comes from Dart (`openzclick/menubar`), and
/// the two commands go back the same way.
final class MacMenuBar: NSObject {
  static let shared = MacMenuBar()

  private var statusItem: NSStatusItem?
  private var channel: FlutterMethodChannel?
  private var running = false
  private var connected = false
  private var detail = ""

  func attach(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "openzclick/menubar",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "state":
        let arguments = call.arguments as? [String: Any] ?? [:]
        self.running = arguments["running"] as? Bool ?? false
        self.connected = arguments["connected"] as? Bool ?? false
        self.detail = arguments["detail"] as? String ?? ""
        self.refresh()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    install()
  }

  private func install() {
    if statusItem != nil { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.title = "oz"
    item.menu = buildMenu()
    statusItem = item
    refresh()
  }

  private func buildMenu() -> NSMenu {
    let menu = NSMenu()
    let state = NSMenuItem(title: "Bridge stopped", action: nil, keyEquivalent: "")
    state.tag = 1
    state.isEnabled = false
    menu.addItem(state)
    let toggle = NSMenuItem(
      title: "Start bridge",
      action: #selector(toggleBridge),
      keyEquivalent: ""
    )
    toggle.target = self
    menu.addItem(toggle)
    menu.addItem(NSMenuItem.separator())
    let show = NSMenuItem(title: "Show openzclick", action: #selector(showWindow), keyEquivalent: "")
    show.target = self
    menu.addItem(show)
    let quit = NSMenuItem(title: "Quit openzclick", action: #selector(quit), keyEquivalent: "q")
    quit.target = self
    menu.addItem(quit)
    return menu
  }

  private func refresh() {
    guard let item = statusItem else { return }
    item.button?.title = connected ? "oz +" : (running ? "oz" : "oz -")
    item.button?.toolTip = connected
      ? "An application is connected"
      : (running ? "Bridge running" : "Bridge stopped")
    guard let menu = item.menu else { return }
    let state = menu.item(withTag: 1)
    state?.title = connected
      ? "Connected\(detail.isEmpty ? "" : " - \(detail)")"
      : (running ? "Waiting for an application" : "Bridge stopped")
    menu.item(at: 1)?.title = running ? "Stop bridge" : "Start bridge"
  }

  @objc private func toggleBridge() {
    running.toggle()
    refresh()
    channel?.invokeMethod("toggle", arguments: nil)
  }

  @objc private func showWindow() {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first?.makeKeyAndOrderFront(nil)
  }

  @objc private func quit() {
    NSApp.terminate(nil)
  }
}
