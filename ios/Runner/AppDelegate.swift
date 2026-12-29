import Flutter
import UIKit
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets scheduled reminders show while the app is open (flutter_local_notifications).
    UNUserNotificationCenter.current().delegate = self
    // Blurs the app in the app switcher (SceneDelegate.swift).
    PrivacyCover.shared.install()
    // Daily encrypted backup (see docs/BACKUP.md; not verified without Xcode).
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "pulse.backup.daily", earliestBeginInSeconds: 86400)
    // Reads connected mailboxes while closed, every 6 hours at most (#428;
    // lib/data/mail_background.dart). iOS decides when it actually runs.
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "pulse.mail.refresh", earliestBeginInSeconds: 21600)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PulseFiles") {
      registerFilesChannel(registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ShortcutInboxPlugin") {
      ShortcutInboxPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VoicePlugin") {
      VoicePlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SpeechPlugin") {
      SpeechPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HomeWidgetPlugin") {
      HomeWidgetPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PulsePrivacy") {
      PrivacyChannel.register(registrar.messenger())
    }
  }

  /// "pulse/files": keeps a folder out of iCloud and computer backups. Locked
  /// statement PDFs wait in one until their password arrives (Muse #261).
  private func registerFilesChannel(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "pulse/files", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "excludeFromBackup",
            let path = (call.arguments as? [String: Any])?["path"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      var url = URL(fileURLWithPath: path, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(true)
      } catch {
        result(FlutterError(code: "exclude_failed", message: error.localizedDescription, details: nil))
      }
    }
  }
}
