import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let bonjour = BonjourAdvertiser()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OpenzclickBonjour") {
      bonjour.attach(to: registrar.messenger())
    }
  }
}

/// Publishes the bridge's service with the system's Bonjour publisher.
///
/// iOS does not let an application open a multicast socket without Apple's
/// multicast entitlement, but it does announce a service on its behalf: the
/// system daemon emits the multicast, and the application only names the service,
/// the port and the TXT records. No entitlement is involved, which is why the
/// announcement is possible at all.
///
/// `NetService` rather than `NWListener`: a listener owns its TCP port, and this
/// port is already open in Dart. Publishing a service on a port one does not own
/// is exactly what `NetService` is for.
final class BonjourAdvertiser: NSObject, NetServiceDelegate {
  private var service: NetService?
  private var channel: FlutterMethodChannel?

  func attach(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "openzclick/bonjour",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "unavailable", message: "advertiser released", details: nil))
        return
      }
      switch call.method {
      case "register":
        guard let arguments = call.arguments as? [String: Any],
              let name = arguments["name"] as? String,
              let port = arguments["port"] as? Int else {
          result(FlutterError(
            code: "bad-arguments",
            message: "name and port are required",
            details: nil
          ))
          return
        }
        let type = arguments["type"] as? String ?? "_openbikecontrol._tcp"
        let txt = arguments["txt"] as? [String: String] ?? [:]
        self.publish(name: name, type: type, port: port, txt: txt)
        result(true)
      case "unregister":
        self.stop()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  private func publish(name: String, type: String, port: Int, txt: [String: String]) {
    stop()
    let service = NetService(
      domain: "local.",
      type: type.hasSuffix(".") ? type : "\(type).",
      name: name,
      port: Int32(port)
    )
    let record = txt.mapValues { Data($0.utf8) }
    service.setTXTRecord(NetService.data(fromTXTRecord: record))
    service.delegate = self
    self.service = service
    service.publish()
  }

  private func stop() {
    service?.stop()
    service = nil
  }

  func netServiceDidPublish(_ sender: NetService) {}

  func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
    // The interface shows the state of the bridge, not a publication failure of
    // the system daemon: nothing to report beyond releasing the object.
    service = nil
  }
}
