import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CastDiscoveryPlugin") {
      CastDiscoveryPlugin.register(with: registrar)
    }
  }
}

/// Finds Google Cast receivers (`_googlecast._tcp`, listed in Info.plist
/// NSBonjourServices) with Bonjour and reports them to Dart
/// (lib/services/cast/cast_discovery.dart) as `devices` calls carrying the
/// full list. The Cast protocol itself runs in Dart, so no Cast SDK is needed.
final class CastDiscoveryPlugin: NSObject, FlutterPlugin, NetServiceBrowserDelegate,
  NetServiceDelegate
{
  private let channel: FlutterMethodChannel
  private var browser: NetServiceBrowser?
  private var services: [String: NetService] = [:]  // retained while resolving
  private var devices: [String: [String: Any]] = [:]  // by service name

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "game_night/cast_discovery", binaryMessenger: registrar.messenger())
    let instance = CastDiscoveryPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      start()
      result(nil)
    case "stop":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() {
    guard browser == nil else { return }
    devices.removeAll()
    publish()
    let b = NetServiceBrowser()
    b.delegate = self
    browser = b
    b.searchForServices(ofType: "_googlecast._tcp.", inDomain: "local.")
  }

  private func stop() {
    browser?.stop()
    browser = nil
    for s in services.values {
      s.stop()
      s.delegate = nil
    }
    services.removeAll()
    devices.removeAll()
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool
  ) {
    services[service.name] = service
    service.delegate = self
    service.resolve(withTimeout: 5)
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool
  ) {
    services.removeValue(forKey: service.name)?.stop()
    if devices.removeValue(forKey: service.name) != nil { publish() }
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]
  ) {
    // Usually local network permission was denied; the list stays empty.
    self.browser = nil
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    guard browser != nil, let host = Self.ipv4(sender.addresses) else { return }
    var txt: [String: String] = [:]
    if let data = sender.txtRecordData() {
      for (key, value) in NetService.dictionary(fromTXTRecord: data) {
        txt[key] = String(data: value, encoding: .utf8)
      }
    }
    var device: [String: Any] = [
      "id": txt["id"] ?? sender.name,
      "name": txt["fn"] ?? sender.name,
      "model": txt["md"] ?? "",
      "host": host,
      "port": sender.port,
    ]
    if let ca = txt["ca"].flatMap({ Int($0) }) { device["ca"] = ca }
    devices[sender.name] = device
    publish()
  }

  func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {}

  private static func ipv4(_ addresses: [Data]?) -> String? {
    for data in addresses ?? [] {
      let found: String? = data.withUnsafeBytes { raw in
        guard raw.count >= MemoryLayout<sockaddr_in>.size else { return nil }
        var addr = raw.loadUnaligned(as: sockaddr_in.self)
        guard addr.sin_family == sa_family_t(AF_INET) else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil
        else { return nil }
        return String(cString: buffer)
      }
      if let found { return found }
    }
    return nil
  }

  private func publish() {
    channel.invokeMethod("devices", arguments: Array(devices.values))
  }
}
