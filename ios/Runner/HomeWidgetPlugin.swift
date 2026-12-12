import Flutter
import UIKit
import WidgetKit

/// `MethodChannel("pulse/home_widget")`: `update(json)` stores the widget's
/// text in the App Group and asks iOS to redraw the Pulse widget. Same
/// contract as the Android widget (HomeWidgetChannel.kt).
final class HomeWidgetPlugin: NSObject, FlutterPlugin {
  static let fallbackGroup = "group.com.pulse.pulse"
  static let snapshotKey = "pulse.widget.snapshot"

  /// AltStore and SideStore give a free Apple ID its own group id and list
  /// it in Info.plist; the widget reads the same key.
  static var groupId: String {
    if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
      let first = groups.first(where: { $0.hasPrefix("group.") })
    {
      return first
    }
    return fallbackGroup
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
