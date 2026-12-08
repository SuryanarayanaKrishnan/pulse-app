import Foundation
import Testing
import Flutter
import UIKit

@testable import Runner

/// The iPhone capture actions, run the way a Shortcuts automation runs them:
/// set the parameters, call perform(), then read the inbox the app drains.
/// Runs on an iOS simulator in CI (ios-intents.yml). A simulator has no
/// Wallet or Message automations, so what iOS itself passes as Shortcut
/// Input is not covered here; everything from the action onwards is.
@Suite(.serialized)
struct CaptureIntentTests {

  init() {
    // Start every test from an empty inbox, in the real folder.
    ShortcutInbox.directoryOverride = nil
    UserDefaults.standard.removeObject(forKey: ShortcutInbox.fallbackKey)
    ShortcutInbox.ack(ShortcutInbox.peek().compactMap { $0["id"] as? String })
  }

  @available(iOS 16.0, *)
  @Test func walletTextFromShortcutInputIsStored() async throws {
    var intent = RecordPaymentIntent()
    intent.input = "Apple Pay\nCarrefour\nAED 45.50\nENBD Visa •• 1234"
    _ = try await intent.perform()
    let items = ShortcutInbox.peek()
    #expect(items.count == 1)
    #expect(items.first?["raw"] as? String == intent.input)
    #expect(items.first?["diag"] == nil)
    print("PROOF wallet_text_stored raw=\(items.first?["raw"] ?? "nil")")
  }

  // What iOS really passes when Shortcut Input (a Wallet transaction) goes
  // into a text field: only its name. Must leave the "map Amount" marker.
  @available(iOS 16.0, *)
  @Test func walletNameOnlyLeavesMarker() async throws {
    var intent = RecordPaymentIntent()
    intent.input = "Carrefour"
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["amount"] as? String == "")
    #expect(item["diag"] as? String == "payment_name_only;amount_unset")
    print("PROOF wallet_name_only diag=\(item["diag"] ?? "nil")")
  }

  // Fields mapped the way the guide now says, with the name in Payment too.
  @available(iOS 16.0, *)
  @Test func walletFieldsWithNameAreStored() async throws {
    var intent = RecordPaymentIntent()
    intent.input = "Carrefour"
    intent.amount = "AED 25.00"
    intent.merchant = "Carrefour"
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["amount"] as? String == "AED 25.00")
    #expect(item["diag"] == nil)
    print("PROOF wallet_fields_with_name amount=\(item["amount"] ?? "nil")")
  }

  @available(iOS 16.0, *)
  @Test func walletMappedFieldsAreStored() async throws {
    var intent = RecordPaymentIntent()
    intent.amount = "AED 12.00"
    intent.merchant = "Starbucks"
    intent.card = "1234"
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["amount"] as? String == "AED 12.00")
    #expect(item["merchant"] as? String == "Starbucks")
    #expect(item["card"] as? String == "1234")
    print("PROOF wallet_fields_stored amount=\(item["amount"] ?? "nil")")
  }

  @available(iOS 16.0, *)
  @Test func walletEmptyRunLeavesAMarkerAndNoDialog() async throws {
    let intent = RecordPaymentIntent()
    // Must not throw or ask anything: a tap with nothing mapped.
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["amount"] as? String == "")
    #expect(item["diag"] as? String == "payment_unset;amount_unset")
    print("PROOF wallet_empty_marker diag=\(item["diag"] ?? "nil")")
  }

  @available(iOS 16.0, *)
  @Test func bankTextIsStored() async throws {
    var intent = RecordBankSmsIntent()
    intent.message = "Purchase of AED 12.00 at TEST using card ending 0000"
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["kind"] as? String == "sms")
    #expect(item["body"] as? String == intent.message)
    print("PROOF bank_sms_stored body=\(item["body"] ?? "nil")")
  }

  /// Tester report 2026-12-06: a bank text arrived but the action failed
  /// with "file couldn't be created". Force the inbox folder to be
  /// impossible to create (a plain file sits where the folder should be):
  /// the text must still reach the app, with the error attached, and the
  /// action must not fail.
  @available(iOS 16.0, *)
  @Test func bankTextSurvivesAFileWriteFailure() async throws {
    let blocker = FileManager.default.temporaryDirectory
      .appendingPathComponent("PulseInboxBlocked-\(UUID().uuidString)")
    try Data("x".utf8).write(to: blocker)
    ShortcutInbox.directoryOverride = blocker.appendingPathComponent("PulseInbox")
    defer {
      ShortcutInbox.directoryOverride = nil
      try? FileManager.default.removeItem(at: blocker)
    }
    var intent = RecordBankSmsIntent()
    intent.message = "Purchase of AED 34.00 at TEST using card ending 0000"
    _ = try await intent.perform()  // must not throw
    let items = ShortcutInbox.peek()
    #expect(items.count == 1)
    let item = try #require(items.first)
    #expect(item["body"] as? String == intent.message)
    let err = try #require(item["store_error"] as? String)
    print("PROOF bank_sms_file_failure_fallback body=\(item["body"] ?? "nil") store_error=\(err)")
    ShortcutInbox.ack([item["id"] as! String])
    #expect(ShortcutInbox.peek().isEmpty, "ack must clear the second store too")
    print("PROOF fallback_acked")
  }

  @available(iOS 16.0, *)
  @Test func walletPaymentSurvivesAFileWriteFailure() async throws {
    let blocker = FileManager.default.temporaryDirectory
      .appendingPathComponent("PulseInboxBlocked-\(UUID().uuidString)")
    try Data("x".utf8).write(to: blocker)
    ShortcutInbox.directoryOverride = blocker.appendingPathComponent("PulseInbox")
    defer {
      ShortcutInbox.directoryOverride = nil
      try? FileManager.default.removeItem(at: blocker)
    }
    var intent = RecordPaymentIntent()
    intent.input = "Apple Pay\nCarrefour\nAED 45.50"
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["raw"] as? String == intent.input)
    #expect(item["store_error"] != nil)
    print("PROOF wallet_file_failure_fallback raw_stored=\(item["raw"] != nil)")
  }

  @available(iOS 16.0, *)
  @Test func bankTextNormalWriteHasNoError() async throws {
    var intent = RecordBankSmsIntent()
    intent.message = "Purchase of AED 1.00 at TEST using card ending 0000"
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["store_error"] == nil)
    print("PROOF bank_sms_file_write_ok")
  }

  @available(iOS 16.0, *)
  @Test func bankTextEmptyRunLeavesAMarker() async throws {
    let intent = RecordBankSmsIntent()
    _ = try await intent.perform()
    let item = try #require(ShortcutInbox.peek().first)
    #expect(item["body"] as? String == "")
    #expect(item["diag"] as? String == "message_unset")
    print("PROOF bank_sms_empty_marker diag=\(item["diag"] ?? "nil")")
  }

  @available(iOS 16.0, *)
  @Test func inputLessTilesAreNotOffered() {
    // Record Payment and Record Bank SMS need the automation's input, which
    // an App Shortcut tile can never receive. Only the two screenshot
    // actions and Log by voice, which need no input, are offered as tiles.
    #expect(PulseShortcuts.appShortcuts.count == 3)
    print("PROOF app_shortcuts=\(PulseShortcuts.appShortcuts.count)")
  }

  /// "Log by voice" opens the app and tells it. In the running app the
  /// voice plugin takes the request straight away (that is the live path),
  /// so this listens for the same notification the plugin does.
  @available(iOS 16.0, *)
  @MainActor
  @Test func logByVoiceTellsTheApp() async throws {
    #expect(LogByVoiceIntent.openAppWhenRun == true)
    final class Count: @unchecked Sendable { var n = 0 }
    let heard = Count()
    let token = NotificationCenter.default.addObserver(
      forName: VoiceRequest.notification, object: nil, queue: nil
    ) { _ in heard.n += 1 }
    defer { NotificationCenter.default.removeObserver(token) }
    _ = try await LogByVoiceIntent().perform()
    #expect(heard.n == 1)
    print("PROOF log_by_voice_notified=\(heard.n)")
  }

  /// A request left while Flutter was not running is taken once, and only
  /// when fresh.
  @Test func voiceRequestIsTakenOnceAndOnlyWhenFresh() {
    let d = UserDefaults(suiteName: "pulse.voice.test")!
    d.removePersistentDomain(forName: "pulse.voice.test")
    VoiceRequest.post(defaults: d, center: NotificationCenter())
    #expect(VoiceRequest.take(defaults: d) == true)
    #expect(VoiceRequest.take(defaults: d) == false, "a request opens the sheet once")
    d.set(Date().timeIntervalSince1970 - 600, forKey: VoiceRequest.key)
    #expect(VoiceRequest.take(defaults: d) == false, "an old request must not open the mic later")
    print("PROOF voice_request_once_fresh_only")
  }

  /// What Flutter asks on start and on resume: the waiting request, once.
  @Test func voiceChannelHandsTheRequestToFlutterOnce() async throws {
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: VoiceRequest.key)
    let plugin = VoicePlugin()
    func ask() async -> Any? {
      await withCheckedContinuation { cont in
        plugin.handle(FlutterMethodCall(methodName: "takeRequest", arguments: nil)) {
          cont.resume(returning: $0)
        }
      }
    }
    #expect(await ask() as? Bool == true)
    #expect(await ask() as? Bool == false)
    print("PROOF voice_channel_take_once")
  }

  /// The app icon's long-press "Log by voice": Dart registers it at launch.
  /// The test host runs the real app, so after start-up iOS must list it.
  @MainActor
  @Test func appIconOffersLogByVoice() async throws {
    var items: [UIApplicationShortcutItem] = []
    for _ in 0..<90 {
      items = UIApplication.shared.shortcutItems ?? []
      if items.contains(where: { $0.type == "voice" }) { break }
      try await Task.sleep(nanoseconds: 500_000_000)
    }
    let voice = items.first { $0.type == "voice" }
    #expect(voice?.localizedTitle == "Log by voice", "app icon items: \(items.map { $0.type })")
    print("PROOF app_icon_items=\(items.map { $0.type }) title=\(voice?.localizedTitle ?? "nil")")
  }
}

import Speech

/// Apple's recogniser on a recorded sentence (made by the CI step with the
/// Mac's `say`), set up exactly as the app's microphone is. A simulator has
/// no microphone, so a clip stands in for the voice; everything after the
/// audio is the app's own path.
@Suite(.serialized)
struct SpeechClipTests {
  static let dir = "/Users/Shared/pulse-voice"

  final class Once: @unchecked Sendable { var done = false }

  func recognize(_ name: String, hints: [String]) async throws -> String {
    let url = URL(fileURLWithPath: "\(Self.dir)/\(name).wav")
    let r = try #require(SpeechSetup.recognizer(locale: "en-AE"))
    let req = SFSpeechURLRecognitionRequest(url: url)
    SpeechSetup.configure(
      req, hints: hints, onDevice: SpeechSetup.useOnDevice(r, preferServer: true))
    req.shouldReportPartialResults = false
    let once = Once()
    return try await withCheckedThrowingContinuation { cont in
      r.recognitionTask(with: req) { result, error in
        if once.done { return }
        if let result = result, result.isFinal {
          once.done = true
          cont.resume(returning: result.bestTranscription.formattedString)
        } else if let error = error {
          once.done = true
          cont.resume(throwing: error)
        }
      }
    }
  }

  static var haveClips: Bool {
    FileManager.default.fileExists(atPath: "\(dir)/carrefour.wav")
  }

  @Test(.enabled(if: SpeechClipTests.haveClips))
  /// Apple Speech is only the backup now (Pulse's own model reads first).
  /// Even with hints it hears "car four" (7 Dec run); the app's parser turns
  /// that and "k4" into Carrefour (voice_entry_test "Apple's backup").
  func carrefourIsHeardAsCarrefour() async throws {
    print("PROOF speech_auth=\(SFSpeechRecognizer.authorizationStatus().rawValue)")
    let hints = ["Carrefour", "Lulu", "VOX Cinemas", "KP", "AED", "dirhams", "split"]
    let withHints = try await recognize("carrefour", hints: hints)
    print("PROOF speech_carrefour_with_hints=\"\(withHints)\"")
    let plain = try? await recognize("carrefour", hints: [])
    print("PROOF speech_carrefour_no_hints=\"\(plain ?? "error")\"")
    let low = withHints.lowercased()
    #expect(low.contains("50") || low.contains("fifty"), "heard: \(withHints)")
    #expect(
      ["carrefour", "car four", "k4", "car for", "carfour"].contains { low.contains($0) },
      "heard: \(withHints)")
  }

  @Test(.enabled(if: SpeechClipTests.haveClips))
  func splitSentenceIsHeardWhole() async throws {
    let hints = ["Carrefour", "VOX Cinemas", "KP", "AED", "dirhams", "split"]
    let heard = try await recognize("vox_split", hints: hints)
    print("PROOF speech_vox_split=\"\(heard)\"")
    let low = heard.lowercased()
    #expect(low.contains("vox"), "heard: \(heard)")
    #expect(low.contains("split"), "heard: \(heard)")
    #expect(low.contains("kp") || low.contains("k p") || low.contains("k.p"), "heard: \(heard)")
  }
}
