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

// MARK: - Pulse Plus billing on StoreKit, no store account (#698, #655)

#if canImport(StoreKitTest)
import StoreKit
import StoreKitTest

/// Pulse Plus bought, renewed, expired and refunded on the simulator with
/// the local configuration ios/Runner/Pulse.storekit, through Apple's own
/// StoreKit test session. A scheme's StoreKit file only reaches an app that
/// Xcode launches, so these tests load the file themselves.
///
/// Off unless the test runner has PULSE_STOREKIT_TESTS=1 (ios-billing.yml
/// sets TEST_RUNNER_PULSE_STOREKIT_TESTS=1), so ios-intents.yml is
/// unaffected. Product ids must match lib/core/billing/products.dart
/// (test/billing/products_match_test.dart checks the file).
// No @available here: Swift Testing refuses it on a suite, and the app's
// deployment target (iOS 16) already covers every API used.
@Suite(
  .serialized,
  .enabled(if: ProcessInfo.processInfo.environment["PULSE_STOREKIT_TESTS"] == "1")
)
struct StoreKitBillingTests {
  static let yearly = "pulse_pro_yearly"
  static let monthly = "pulse_pro_monthly"

  /// The configuration, from PULSE_STOREKIT_FILE or next to this source.
  static func configURL() -> URL {
    if let p = ProcessInfo.processInfo.environment["PULSE_STOREKIT_FILE"], !p.isEmpty {
      return URL(fileURLWithPath: p)
    }
    return URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Runner/Pulse.storekit")
  }

  /// A fresh session: no purchases, no dialogs, default storefront.
  func freshSession() throws -> SKTestSession {
    let url = Self.configURL()
    print("PROOF storekit_config path=\(url.path) exists=\(FileManager.default.fileExists(atPath: url.path))")
    let session = try SKTestSession(contentsOf: url)
    session.resetToDefaultState()
    session.disableDialogs = true
    session.clearTransactions()
    return session
  }

  func product(_ id: String) async throws -> Product {
    let found = try await Product.products(for: [id])
    return try #require(found.first, "StoreKit did not return \(id)")
  }

  /// Buys [p] and returns the verified transaction, finished.
  func buy(_ p: Product) async throws -> (Transaction, String) {
    let result = try await p.purchase()
    guard case .success(let verification) = result else {
      Issue.record("Purchase of \(p.id) did not succeed: \(result)")
      throw CancellationError()
    }
    let checked = await verifiedCopy(of: verification, for: p.id)
    guard case .verified(let tx) = checked else {
      Issue.record("StoreKit could not verify the \(p.id) transaction")
      throw CancellationError()
    }
    await tx.finish()
    return (tx, checked.jwsRepresentation)
  }

  /// On a freshly booted simulator the first signed transaction can arrive
  /// before Xcode's local "StoreKit Testing in Xcode" certificate is valid
  /// ("not temporally valid", seen on CI Dec 24). The transaction is real;
  /// only the local check ran too early. Look the same transaction up again
  /// (StoreKit checks it afresh each time) for up to six seconds. Anything
  /// still unverified after that, or unverified for another reason, fails.
  func verifiedCopy(
    of first: VerificationResult<Transaction>, for id: String
  ) async -> VerificationResult<Transaction> {
    guard case .unverified(let tx, let error) = first,
          case .invalidCertificateChain = error else { return first }
    for attempt in 1...3 {
      print("PROOF storekit_cert_recheck attempt=\(attempt) id=\(id)")
      try? await Task.sleep(nanoseconds: 2_000_000_000)
      if let again = await Transaction.latest(for: id),
         case .verified(let t) = again, t.id == tx.id {
        return again
      }
    }
    return first
  }

  func activePlusProducts() async -> Set<String> {
    var ids = Set<String>()
    for await e in Transaction.currentEntitlements {
      if case .verified(let t) = e, t.revocationDate == nil { ids.insert(t.productID) }
    }
    return ids
  }

  @Test func bothProductsLoadAsSubscriptionsWithPrices() async throws {
    let session = try freshSession()
    let products = try await Product.products(for: [Self.yearly, Self.monthly])
    #expect(Set(products.map(\.id)) == [Self.yearly, Self.monthly])
    for p in products {
      #expect(p.type == .autoRenewable)
      #expect(p.subscription != nil)
      print("PROOF storekit_product id=\(p.id) price=\(p.displayPrice) period=\(String(describing: p.subscription?.subscriptionPeriod.unit))")
    }
    let yearly = try #require(products.first { $0.id == Self.yearly })
    #expect(yearly.subscription?.subscriptionPeriod.unit == .year)
    #expect(yearly.subscription?.introductoryOffer?.paymentMode == .freeTrial)
    #expect(await yearly.subscription?.isEligibleForIntroOffer == true)
    let monthly = try #require(products.first { $0.id == Self.monthly })
    #expect(monthly.subscription?.subscriptionPeriod.unit == .month)
    #expect(yearly.subscription?.subscriptionGroupID == monthly.subscription?.subscriptionGroupID)
    _ = session
    print("PROOF storekit_products PASS")
  }

  @Test func buyingYearlyStartsTheFreeWeekAndUnlocks() async throws {
    let session = try freshSession()
    let yearly = try await product(Self.yearly)
    let (tx, jws) = try await buy(yearly)
    #expect(tx.productID == Self.yearly)
    #expect(tx.offerType == .introductory)
    #expect(tx.environment == .xcode)
    #expect(tx.revocationDate == nil)
    #expect((tx.expirationDate ?? .distantPast) > Date())
    #expect(await activePlusProducts() == [Self.yearly])
    // The trial is used: the next look says not eligible.
    #expect(await yearly.subscription?.isEligibleForIntroOffer == false)
    // A real signed transaction for the Dart verifier's fixtures (#698).
    print("PROOF storekit_jws_yearly \(jws)")
    _ = session
    print("PROOF storekit_buy_yearly PASS")
  }

  @Test func askToBuyStaysPendingWithoutUnlocking() async throws {
    let session = try freshSession()
    session.askToBuyEnabled = true
    let monthly = try await product(Self.monthly)
    let result = try await monthly.purchase()
    if case .pending = result {} else { Issue.record("Expected pending, got \(result)") }
    #expect(await activePlusProducts().isEmpty)
    print("PROOF storekit_pending PASS")
  }

  @Test func expiryEndsPlus() async throws {
    let session = try freshSession()
    let monthly = try await product(Self.monthly)
    _ = try await buy(monthly)
    #expect(await activePlusProducts() == [Self.monthly])
    try session.expireSubscription(productIdentifier: Self.monthly)
    try await Task.sleep(nanoseconds: 1_000_000_000)
    #expect(await activePlusProducts().isEmpty)
    print("PROOF storekit_expiry PASS")
  }

  @Test func refundRevokesPlus() async throws {
    let session = try freshSession()
    let monthly = try await product(Self.monthly)
    let (tx, _) = try await buy(monthly)
    try session.refundTransaction(identifier: UInt(tx.id))
    try await Task.sleep(nanoseconds: 1_000_000_000)
    #expect(await activePlusProducts().isEmpty)
    if case .verified(let latest)? = await Transaction.latest(for: Self.monthly) {
      #expect(latest.revocationDate != nil)
    } else {
      Issue.record("No verified latest transaction for \(Self.monthly) after the refund")
    }
    print("PROOF storekit_refund PASS")
  }

  /// Monthly and yearly sit at the same level of one group, as Apple
  /// recommends for the same service at different lengths. Switching is
  /// then a crossgrade: the paid month runs out first, and the next renewal
  /// is yearly. Nothing is charged twice and Pro never lapses.
  @Test func switchingMonthlyToYearlyRenewsIntoYearly() async throws {
    let session = try freshSession()
    _ = try await buy(try await product(Self.monthly))
    let yearly = try await product(Self.yearly)
    let result = try await yearly.purchase()
    guard case .success(let v) = result else {
      Issue.record("The switch to \(Self.yearly) did not succeed: \(result)")
      throw CancellationError()
    }
    if case .verified(let tx) = v { await tx.finish() }
    // StoreKit updates the renewal preference a moment after the purchase
    // returns: one CI run read it at once and still saw monthly (Dec 25).
    // Look again for up to five seconds before deciding.
    var next: String?
    for _ in 0..<10 {
      next = nil
      for status in try await yearly.subscription?.status ?? [] {
        if case .verified(let info) = status.renewalInfo { next = info.autoRenewPreference }
      }
      if next == Self.yearly { break }
      try await Task.sleep(nanoseconds: 500_000_000)
    }
    let active = await activePlusProducts()
    let ok = active == [Self.monthly] && next == Self.yearly
    #expect(active == [Self.monthly], "Pro stays on monthly until it renews")
    #expect(next == Self.yearly, "the next renewal is yearly")
    _ = session
    if ok { print("PROOF storekit_upgrade PASS") }
  }

}
#endif
