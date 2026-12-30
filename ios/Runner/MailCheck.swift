// "An email just arrived" on iPhone (#754).
//
// iOS lets no app watch mail, but a Shortcuts automation can run an action when
// the Gmail app posts its alert (iOS 27) or when Apple Mail gets an email. The
// action below only starts a check: nothing from the email or the alert is
// passed to Pulse, which then reads the connected Gmail itself. Setup is in the
// app (Connections) and docs/CAPTURE.md.

import AppIntents
import Flutter
import Foundation
import UIKit

/// Runs one check of the connected mailbox: in the running app when there is
/// one, otherwise in an engine without a screen that is thrown away after.
@MainActor
final class MailCheck: NSObject {
  static let shared = MailCheck()

  /// Same name in lib/data/mail_trigger.dart and MailAlerts.kt.
  static let channelName = "pulse/mail_check"
  static let entrypoint = "mailCheckMain"
  static let library = "package:pulse/data/mail_trigger.dart"
  static let connectedKey = "pulse.mail.connected"

  /// iOS gives an action about 30 seconds. A check cut short loses nothing:
  /// the mailbox mark only moves once everything new was read.
  static let limit: TimeInterval = 25

  /// The running app's channel, once Flutter set it up.
  private var live: FlutterMethodChannel?
  private var running: Task<Bool, Never>?

  /// A second alert during a check waits for one more check, so an email that
  /// came a moment too late for the first is still seen.
  private var again = false

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "setConnected" {
        UserDefaults.standard.set(call.arguments as? Bool ?? false, forKey: Self.connectedKey)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    live = channel
  }

  /// True when a check ran to the end.
  func run() async -> Bool {
    guard UserDefaults.standard.bool(forKey: Self.connectedKey) else { return true }
    if let current = running {
      again = true
      return await current.value
    }
    let task = Task { @MainActor () -> Bool in
      var ok = false
      repeat {
        self.again = false
        ok = await self.once()
      } while self.again
      self.running = nil
      return ok
    }
    running = task
    return await task.value
  }

  private func once() async -> Bool {
    // One time limit for both ways together: iOS counts from the start.
    let end = Date().addingTimeInterval(Self.limit)
    if let live, let ok = await checkInApp(live) { return ok }
    return await checkHeadless(limit: max(1, end.timeIntervalSinceNow))
  }

  /// Nil when the app cannot check: it is still starting, could not start, or
  /// was started only for this action, so its screens and code are not up.
  private func checkInApp(_ channel: FlutterMethodChannel) async -> Bool? {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool?, Never>) in
      let once = Once<Bool?>(cont)
      channel.invokeMethod("check", arguments: nil) { answer in
        if let o = answer as? NSObject, o === FlutterMethodNotImplemented {
          once.resume(nil)
        } else if let checked = answer as? Bool, !checked {
          once.resume(nil)
        } else {
          once.resume(!(answer is FlutterError))
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.limit) { once.resume(false) }
    }
  }

  /// Also what the simulator test runs. [register] is replaced there to show
  /// what happens to an engine without its plugins (#756).
  func checkHeadless(
    limit: TimeInterval = MailCheck.limit,
    register: (FlutterEngine) -> Void = { GeneratedPluginRegistrant.register(with: $0) }
  ) async -> Bool {
    let engine = FlutterEngine(name: "pulse.mail.check", project: nil, allowHeadlessExecution: true)
    guard engine.run(withEntrypoint: Self.entrypoint, libraryURI: Self.library) else { return false }
    register(engine)
    let channel = FlutterMethodChannel(
      name: Self.channelName, binaryMessenger: engine.binaryMessenger)
    let ok = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
      let once = Once<Bool>(cont)
      channel.setMethodCallHandler { call, result in
        result(nil)
        if call.method == "done" { once.resume(call.arguments as? Bool ?? false) }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + limit) { once.resume(false) }
    }
    channel.setMethodCallHandler(nil)
    engine.destroyContext()
    return ok
  }
}

/// Resumes a continuation the first time only: the answer or the time limit.
@MainActor
private final class Once<T> {
  private var cont: CheckedContinuation<T, Never>?
  init(_ cont: CheckedContinuation<T, Never>) { self.cont = cont }
  nonisolated func resume(_ value: T) {
    MainActor.assumeIsolated {
      cont?.resume(returning: value)
      cont = nil
    }
  }
}

/// The action the automation runs. No input to map, no dialog, no screen.
@available(iOS 16.0, *)
struct CheckMailIntent: AppIntent {
  static let title: LocalizedStringResource = "Check for new mail"
  static let description = IntentDescription(
    "Looks in the Gmail you connected to Pulse for a new payment email. Pulse reads the mailbox itself; nothing from the alert is used.",
    categoryName: "Capture")
  static let openAppWhenRun: Bool = false

  func perform() async throws -> some IntentResult {
    // Never an error to the person: the next open reads the mailbox anyway.
    _ = await MailCheck.shared.run()
    return .result()
  }
}
