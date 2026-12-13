import Flutter
import UIKit
import WidgetKit

/// `MethodChannel("pulse/home_widget")`: `update(json)` stores the widget's
/// text in the App Group and asks iOS to redraw the Pulse widget. Same
/// contract as the Android widget (HomeWidgetChannel.kt).
final class HomeWidgetPlugin: NSObject, FlutterPlugin {
  static let fallbackGroup = "group.com.pulse.pulse"
  static let snapshotKey = "pulse.widget.snapshot"

  /// Which App Group to use, in order:
  /// 1. ALTAppGroups in Info.plist (AltStore and SideStore write the group
  ///    they registered for a free Apple ID there);
  /// 2. the groups in this bundle's embedded provisioning profile (Xcode's
  ///    automatic signing and Sideloadly can register a renamed group, which
  ///    only the profile names);
  /// 3. the fixed name in our entitlements.
  /// The first one iOS actually grants a container for wins, so the app and
  /// the widget land on the same group whichever tool signed them.
  static let groupId: String = resolveGroup(fallback: fallbackGroup)

  static func resolveGroup(fallback: String) -> String {
    var candidates: [String] = []
    if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
      candidates += groups.filter { $0.hasPrefix("group.") }
    }
    candidates += profileGroups()
    candidates.append(fallback)
    for group in candidates
    where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
      return group
    }
    return candidates.first ?? fallback
  }

  /// `com.apple.security.application-groups` from embedded.mobileprovision.
  /// The profile is a signed envelope around a plain XML plist; we only read
  /// the plist part, and skip wildcard entries.
  static func profileGroups() -> [String] {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
      let data = try? Data(contentsOf: url),
      let start = data.range(of: Data("<?xml".utf8)),
      let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
      let plist = try? PropertyListSerialization.propertyList(
        from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
      let entitlements = plist["Entitlements"] as? [String: Any],
      let groups = entitlements["com.apple.security.application-groups"] as? [String]
    else { return [] }
    return groups.filter { $0.hasPrefix("group.") && !$0.contains("*") }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "pulse/home_widget", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(HomeWidgetPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "update":
      guard let json = call.arguments as? String else {
        result(FlutterError(code: "bad_args", message: "update expects a JSON string", details: nil))
        return
      }
      guard let defaults = UserDefaults(suiteName: HomeWidgetPlugin.groupId) else {
        // Signed without the App Group: the widget shows "Open Pulse".
        result(FlutterError(code: "no_group", message: "App Group not available", details: nil))
        return
      }
      defaults.set(json, forKey: HomeWidgetPlugin.snapshotKey)
      WidgetCenter.shared.reloadAllTimelines()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
