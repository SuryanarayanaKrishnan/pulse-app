import Foundation
import Testing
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
    // Start every test from an empty inbox.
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

  @available(iOS 16.0, *)
  @Test func logByVoiceLeavesOneRequest() async throws {
    _ = VoiceRequest.take()
    _ = try await LogByVoiceIntent().perform()
    #expect(VoiceRequest.take() == true)
    #expect(VoiceRequest.take() == false, "a request opens the sheet once")
    #expect(LogByVoiceIntent.openAppWhenRun == true)
    print("PROOF log_by_voice_request_taken_once")
  }

  @Test func staleVoiceRequestIsIgnored() {
    UserDefaults.standard.set(Date().timeIntervalSince1970 - 600, forKey: VoiceRequest.key)
    #expect(VoiceRequest.take() == false, "an old request must not open the mic later")
    print("PROOF stale_voice_request_ignored")
  }
}
