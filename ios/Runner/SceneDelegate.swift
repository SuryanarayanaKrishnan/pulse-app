import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {

}

/// `MethodChannel("pulse/privacy")` (lib/core/privacy/screen_privacy.dart).
/// `configure` keeps the app switcher choice where [PrivacyCover] reads it,
/// also before Flutter starts. `setSecure` is for Android and does nothing
/// here: on iOS the cover below does that job.
enum PrivacyChannel {
  static let coverKey = "pulse.privacy.coverInSwitcher"

  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "pulse/privacy", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "configure":
        if let cover = (call.arguments as? [String: Any])?["coverInSwitcher"] as? Bool {
          UserDefaults.standard.set(cover, forKey: coverKey)
        }
        result(nil)
      case "setSecure":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Blurs Pulse's windows whenever it stops being the active app (the app
/// switcher, Control Center, a system prompt), so the switcher's picture
/// shows no balance. Drawn natively because iOS can take that picture before
/// Flutter paints its own cover. It watches the scene notifications instead
/// of overriding FlutterSceneDelegate, so Flutter's lifecycle handling stays
/// exactly as it was.
final class PrivacyCover {
  static let shared = PrivacyCover()
  private static let tag = 0x5055_4C53
  private var observers: [NSObjectProtocol] = []

  /// On unless the person turned it off in Settings > Privacy.
  var enabled: Bool {
    UserDefaults.standard.object(forKey: PrivacyChannel.coverKey) as? Bool ?? true
  }

  func install() {
    guard observers.isEmpty else { return }
    let center = NotificationCenter.default
    observers.append(
      center.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) {
        [weak self] note in
        self?.show(in: note.object as? UIWindowScene)
      })
    observers.append(
      center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) {
        [weak self] note in
        self?.hide(in: note.object as? UIWindowScene)
      })
  }

  private func show(in scene: UIWindowScene?) {
    guard enabled, let scene = scene else { return }
    for window in scene.windows where window.viewWithTag(Self.tag) == nil {
      let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
      blur.contentView.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.6)
      blur.frame = window.bounds
      blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      blur.tag = Self.tag
      blur.accessibilityElementsHidden = true
      window.addSubview(blur)
    }
  }

  /// Always runs, so a cover never stays up after the setting is turned off.
  private func hide(in scene: UIWindowScene?) {
    guard let scene = scene else { return }
    for window in scene.windows {
      window.viewWithTag(Self.tag)?.removeFromSuperview()
    }
  }
}
