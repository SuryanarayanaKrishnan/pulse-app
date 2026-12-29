// On-device capture for iOS. UNCOMPILED: written without Xcode, review before shipping.
//
// iOS cannot read SMS or notifications, so a Shortcuts Wallet automation
// ("When I tap any of my Wallet passes or payment cards") runs the "Record Payment" action
// below every time a card is tapped. The action only appends the payment to a
// small file inbox on this phone; no server is involved. Flutter drains the
// inbox (channel `pulse/shortcut_inbox`) when the app starts or returns to the
// foreground and feeds each item to the on-device pipeline.
//
// Setup is documented in docs/SHORTCUT_LINKS.md and the in-app guided screens.

import AppIntents
import Flutter
import Foundation
import AVFoundation
import Photos
import Speech
import Vision

// MARK: - Inbox

/// One JSON file per payment in Application Support/PulseInbox. Files are
/// written atomically and stay readable after the first unlock, so the intent
/// also works while the phone is locked.
enum ShortcutInbox {
  private static let lock = NSLock()

  /// Second store, used only when the file cannot be written. iOS keeps
  /// UserDefaults through its own preferences service, so a file-system
  /// error in this process (tester report 2026-12-06: "file couldn't be
  /// created" on a bank text) does not lose the text.
  static var fallbackDefaults: UserDefaults = .standard
  static let fallbackKey = "pulse.inbox.fallback.v1"

  /// Test hook: the folder items are written to.
  static var directoryOverride: URL?

  private static var directory: URL {
    if let d = directoryOverride { return d }
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("PulseInbox", isDirectory: true)
  }

  /// Writes one item. Tries the inbox file first; if that fails for any
  /// reason the item goes to UserDefaults with the error text attached, so
  /// the app still gets it and can show what went wrong. Throws only when
  /// both stores fail.
  @discardableResult
  static func store(_ item: [String: Any]) throws -> String {
    var item = item
    let id = UUID().uuidString
    item["id"] = id
    item["ts"] = Int(Date().timeIntervalSince1970)
    lock.lock()
    defer { lock.unlock() }
    do {
      var dir = directory
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      // Items wait here only until Pulse opens; they are kept out of iCloud
      // and computer backups (the app also marks the folder on start).
      var noBackup = URLResourceValues()
      noBackup.isExcludedFromBackup = true
      try? dir.setResourceValues(noBackup)
      let data = try JSONSerialization.data(withJSONObject: item)
      // Not .atomic: an atomic write first creates a temporary file
      // elsewhere and moves it in, one more file to create while the phone
      // may be locked. One small file is written in one go.
      try data.write(
        to: dir.appendingPathComponent("\(id).json"),
        options: [.completeFileProtectionUntilFirstUserAuthentication]
      )
    } catch {
      item["store_error"] = String(describing: error).prefix(300).description
      let data = try JSONSerialization.data(withJSONObject: item)
      var list = fallbackDefaults.array(forKey: fallbackKey) as? [Data] ?? []
      list.append(data)
      fallbackDefaults.set(list, forKey: fallbackKey)
      guard (fallbackDefaults.array(forKey: fallbackKey) as? [Data])?.contains(data) == true
      else { throw error }
    }
    // Tell a running Pulse to read it now (see ShortcutInboxPlugin).
    NotificationCenter.default.post(name: changed, object: nil)
    return id
  }

  /// Posted after every stored item.
  static let changed = Notification.Name("PulseInboxChanged")

  /// Appends one payment. `amount` is the raw text from Shortcuts ("AED 45.50");
  /// Dart parses it.
  @discardableResult
  static func append(
    amount: String, merchant: String, card: String?, raw: String? = nil,
    diag: String? = nil
  ) throws -> String {
    var item: [String: Any] = ["amount": amount, "merchant": merchant]
    // What the automation passed when it passed nothing usable, so the app
    // can say exactly what to fix (never the payment itself).
    if let diag = diag { item["diag"] = diag }
    // The whole Shortcut Input as text, for when no field was mapped.
    if let raw = raw, !raw.isEmpty { item["raw"] = raw }
    if let card = card, !card.isEmpty { item["card"] = card }
    return try store(item)
  }

  /// Appends one bank SMS forwarded by a Shortcuts "Message" automation. The
  /// text is parsed on the phone like an Android SMS.
  @discardableResult
  static func appendSms(body: String, sender: String?, diag: String? = nil) throws -> String {
    var item: [String: Any] = ["kind": "sms", "body": body]
    if let diag = diag { item["diag"] = diag }
    if let sender = sender, !sender.isEmpty { item["sender"] = sender }
    return try store(item)
  }

  /// Appends text recognised on a screenshot. Only the text is kept.
  @discardableResult
  static func appendOcr(text: String, nudge: Bool = false) throws -> String {
    var item: [String: Any] = ["kind": "ocr", "body": text]
    // Lets the setup screen tell the shopping-app nudge from Back Tap.
    if nudge { item["src"] = "nudge" }
    return try store(item)
  }

  /// Everything waiting in both stores, oldest first.
  static func peek() -> [[String: Any]] {
    lock.lock()
    defer { lock.unlock() }
    let files = (try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)) ?? []
    let fromFiles = files
      .filter { $0.pathExtension == "json" }
      .compactMap { try? Data(contentsOf: $0) }
    let fromDefaults = fallbackDefaults.array(forKey: fallbackKey) as? [Data] ?? []
    return (fromFiles + fromDefaults)
      .compactMap { data -> (Int, [String: Any])? in
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return ((obj["ts"] as? Int) ?? 0, obj)
      }
      .sorted { $0.0 < $1.0 }
      .map { $0.1 }
  }

  /// Removes items Flutter has taken over, from both stores.
  static func ack(_ ids: [String]) {
    lock.lock()
    defer { lock.unlock() }
    let gone = Set(ids)
    for id in ids {
      // Ids are UUIDs we generated; refuse anything that could leave the folder.
      guard !id.contains("/"), !id.contains("..") else { continue }
      try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(id).json"))
    }
    if let list = fallbackDefaults.array(forKey: fallbackKey) as? [Data], !list.isEmpty {
      let keep = list.filter { data in
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return !gone.contains(obj?["id"] as? String ?? "")
      }
      fallbackDefaults.set(keep, forKey: fallbackKey)
    }
  }
}

// MARK: - Flutter channel

final class ShortcutInboxPlugin: NSObject, FlutterPlugin {
  private var channel: FlutterMethodChannel?
  private var observer: NSObjectProtocol?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "pulse/shortcut_inbox", binaryMessenger: registrar.messenger())
    let instance = ShortcutInboxPlugin()
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    // A capture action ran while Pulse is open: let Flutter read it now.
    instance.observer = NotificationCenter.default.addObserver(
      forName: ShortcutInbox.changed, object: nil, queue: .main
    ) { [weak instance] _ in
      instance?.channel?.invokeMethod("pending", arguments: nil)
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "peekPending":
      result(ShortcutInbox.peek())
    case "ackPending":
      let ids = (call.arguments as? [String: Any])?["ids"] as? [String] ?? []
      ShortcutInbox.ack(ids)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

// MARK: - App Intent

/// The action a Shortcuts Wallet automation runs. It does not open the app
/// and does not touch the network. `input` connects to the previous result,
/// which for the first action of an automation is the Shortcut Input (the
/// Wallet transaction as text), so the user maps nothing and the iOS app
/// picker's one-action automation works. Amount, Merchant and Card are
/// optional extras for anyone who maps them by hand; Pulse reads the amount,
/// merchant and card from the input text when they are empty.
@available(iOS 16.0, *)
struct RecordPaymentIntent: AppIntent {
  static let title: LocalizedStringResource = "Record Payment"
  static let description = IntentDescription(
    "Adds a card payment to Pulse on this phone. Nothing is sent to a server.")
  static let openAppWhenRun: Bool = false

  static var parameterSummary: some ParameterSummary {
    // Laid out as on surya's working iPhone (8 Dec): "Record payment Shortcut
    // Input" with Amount, Merchant and Card under the arrow. iOS hands the
    // whole Wallet transaction over as only its NAME, so the three fields must
    // be mapped to Shortcut Input > Amount / Merchant / Card or Pass.
    Summary("Record payment \(\.$input)") {
      \.$amount
      \.$merchant
      \.$card
    }
  }

  // Optional on purpose: a required parameter that is not wired to anything
  // makes Shortcuts ask the person to type it every time the automation runs.
  @Parameter(title: "Payment", inputConnectionBehavior: .connectToPreviousIntentResult)
  var input: String?

  @Parameter(title: "Amount")
  var amount: String?

  @Parameter(title: "Merchant")
  var merchant: String?

  @Parameter(title: "Card")
  var card: String?

  // Never shows a dialog: a pop-up on every Apple Pay tap is worse than a
  // missed payment. When nothing usable arrives, a marker is stored instead
  // and the Pulse Home card explains the one-time fix.
  func perform() async throws -> some IntentResult {
    let raw = (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let amt = (amount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    // Only the transaction's name came (the shop): iOS turned the whole
    // transaction into its name, the amount is lost. Kept as a marker so Home
    // shows how to map Amount; the name is never a payment on its own.
    if amt.isEmpty && !raw.isEmpty && raw.rangeOfCharacter(from: .decimalDigits) == nil {
      try ShortcutInbox.append(
        amount: "", merchant: "", card: nil, raw: nil,
        diag: "payment_name_only;amount_\(amount == nil ? "unset" : "empty")")
      return .result()
    }
    if raw.isEmpty && amt.isEmpty {
      let what = input == nil ? "payment_unset" : "payment_empty"
      try ShortcutInbox.append(
        amount: "", merchant: "", card: nil, raw: nil,
        diag: "\(what);amount_\(amount == nil ? "unset" : "empty")")
      return .result()
    }
    try ShortcutInbox.append(
      amount: amt, merchant: merchant ?? "", card: card, raw: raw.isEmpty ? nil : raw)
    return .result()
  }
}

/// The action a Shortcuts "Message" automation runs for a bank SMS. Message
/// connects to the previous action's output, which for the first action of an
/// automation is the Shortcut Input, so the user maps nothing. Sender is
/// optional: the bank is recognised from the text.
@available(iOS 16.0, *)
struct RecordBankSmsIntent: AppIntent {
  static let title: LocalizedStringResource = "Record Bank SMS"
  static let description = IntentDescription(
    "Adds a bank text message to Pulse on this phone. Nothing is sent to a server.",
    categoryName: "Capture")
  static let openAppWhenRun: Bool = false

  static var parameterSummary: some ParameterSummary {
    Summary("Record bank text \(\.$message)") {
      \.$sender
    }
  }

  // Optional on purpose, like Record Payment: a required String makes
  // Shortcuts stop and ask the person to type the message every time the
  // automation runs (tester report: "it asks for message"). It is filled from
  // the Shortcut Input (the bank text) without any setup.
  @Parameter(title: "Message", inputConnectionBehavior: .connectToPreviousIntentResult)
  var message: String?

  @Parameter(title: "Sender")
  var sender: String?

  // Never shows a dialog, like Record Payment.
  func perform() async throws -> some IntentResult {
    let body = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if body.isEmpty {
      try ShortcutInbox.appendSms(
        body: "", sender: sender, diag: message == nil ? "message_unset" : "message_empty")
      return .result()
    }
    try ShortcutInbox.appendSms(body: body, sender: sender)
    return .result()
  }

}

/// Reads a screenshot with Apple Vision on this phone and returns only the
/// recognised text. The image is never saved or sent anywhere.
@available(iOS 16.0, *)
enum ScreenshotReader {
  /// Cheap check that recognised text carries an amount, so the gesture can
  /// answer straight away. Pulse still does the real parsing.
  static func looksLikePayment(_ text: String) -> Bool {
    text.range(
      of: #"(AED|Dhs?\.?)\s?\d|\d\s?(AED|Dhs?\b)"#,
      options: [.regularExpression, .caseInsensitive]) != nil
  }

  static func text(from file: IntentFile) throws -> String {
    try text(fromData: file.data)
  }

  /// The newest screenshot in Photos taken in the last [maxAge] seconds, or
  /// nil without photo access or when there is none. Asks for access the
  /// first time. The image is read here and never saved or sent anywhere.
  static func latestScreenshotData(maxAge: TimeInterval = 300) async -> Data? {
    var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    if status == .notDetermined {
      status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }
    guard status == .authorized || status == .limited else { return nil }
    let options = PHFetchOptions()
    options.predicate = NSPredicate(
      format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    options.fetchLimit = 1
    guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject,
      let taken = asset.creationDate, Date().timeIntervalSince(taken) < maxAge
    else { return nil }
    return await withCheckedContinuation { cont in
      let request = PHImageRequestOptions()
      request.deliveryMode = .highQualityFormat
      request.isNetworkAccessAllowed = true
      PHImageManager.default().requestImageDataAndOrientation(for: asset, options: request) {
        data, _, _, _ in cont.resume(returning: data)
      }
    }
  }

  static func text(fromData data: Data) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    let handler = VNImageRequestHandler(data: data, options: [:])
    try handler.perform([request])
    return (request.results ?? [])
      .compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n")
  }
}

/// "Capture to Pulse". The screenshot connects to the previous action's
/// output (Take Screenshot, or the image from the share sheet), so no field is
/// mapped. An App Intent cannot take the screenshot itself: iOS offers no API
/// for that, so the shortcut starts with Take Screenshot.
@available(iOS 16.0, *)
struct CaptureScreenshotIntent: AppIntent {
  static let title: LocalizedStringResource = "Capture to Pulse"
  static let description = IntentDescription(
    "Reads a screenshot on this phone and adds the payment it shows to Pulse.",
    categoryName: "Capture")
  static let openAppWhenRun: Bool = false

  /// Optional: run on its own (Back Tap, Action Button, Siri), it reads the
  /// newest screenshot in Photos itself, so nothing has to be built.
  @Parameter(title: "Screenshot", supportedTypeIdentifiers: ["public.image"])
  var screenshot: IntentFile?

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let text: String
    if let file = screenshot {
      text = try ScreenshotReader.text(from: file)
    } else if let data = await ScreenshotReader.latestScreenshotData() {
      text = try ScreenshotReader.text(fromData: data)
    } else {
      return .result(
        dialog:
          "No new screenshot. Take one first (side button + volume up), then try again. Allow Photos access if asked.")
    }
    // Back Tap and the Action Button run with the screen still showing the
    // other app, so say in one line whether anything was found. The real
    // parsing and the Undo/Edit prompt happen in Pulse.
    guard ScreenshotReader.looksLikePayment(text) else {
      return .result(dialog: "No amount on screen. Open the payment or alert and try again.")
    }
    try ShortcutInbox.appendOcr(text: text)
    return .result(dialog: "Sent to Pulse. Open Pulse to confirm.")
  }
}

/// "Ask then Capture": the action behind the shopping-app nudge. It asks "Log
/// that order?" itself, so the shortcut needs no Show Alert action: Get Latest
/// Screenshots, then this. Cancel leaves nothing stored.
@available(iOS 16.0, *)
struct AskThenCaptureIntent: AppIntent {
  static let title: LocalizedStringResource = "Ask then Capture"
  static let description = IntentDescription(
    "Asks to log the order you just screenshotted, then adds it to Pulse.",
    categoryName: "Capture")
  static let openAppWhenRun: Bool = false

  @Parameter(
    title: "Screenshot", supportedTypeIdentifiers: ["public.image"],
    inputConnectionBehavior: .connectToPreviousIntentResult)
  var screenshot: IntentFile

  func perform() async throws -> some IntentResult {
    // Throws when the user taps Cancel, which ends the run without storing.
    try await requestConfirmation(result: .result(dialog: "Log that order?"))
    let text = try ScreenshotReader.text(from: screenshot)
    if !text.isEmpty { try ShortcutInbox.appendOcr(text: text, nudge: true) }
    return .result()
  }
}

// MARK: - Log by voice

/// A "Log by voice" request from Siri, Spotlight or the Action button. The
/// intent opens the app; Flutter is told straight away when it is running
/// (notification below) and otherwise picks the request up on start.
enum VoiceRequest {
  static let key = "pulse.voice.request"
  static let notification = Notification.Name("PulseOpenVoice")

  /// Leaves the request and tells a running Flutter.
  static func post(
    defaults: UserDefaults = .standard, center: NotificationCenter = .default
  ) {
    defaults.set(Date().timeIntervalSince1970, forKey: key)
    center.post(name: notification, object: nil)
  }

  /// True once for a request made in the last minute; clears it.
  static func take(defaults: UserDefaults = .standard) -> Bool {
    let ts = defaults.double(forKey: key)
    defaults.removeObject(forKey: key)
    return ts > 0 && Date().timeIntervalSince1970 - ts < 60
  }
}

final class VoicePlugin: NSObject, FlutterPlugin {
  private var channel: FlutterMethodChannel?
  private var observer: NSObjectProtocol?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = VoicePlugin()
    let channel = FlutterMethodChannel(
      name: "pulse/voice", binaryMessenger: registrar.messenger())
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    instance.observer = NotificationCenter.default.addObserver(
      forName: VoiceRequest.notification, object: nil, queue: .main
    ) { [weak instance] _ in
      // Taken here so the check on resume does not open it a second time.
      if VoiceRequest.take() { instance?.channel?.invokeMethod("openVoice", arguments: nil) }
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "takeRequest":
      result(VoiceRequest.take())
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// "Log by voice": opens Pulse listening. No input, so it is safe as an
/// Action button, Siri phrase or Spotlight tile.
@available(iOS 16.0, *)
struct LogByVoiceIntent: AppIntent {
  static let title: LocalizedStringResource = "Log by voice"
  static let description = IntentDescription(
    "Opens Pulse listening. Say what you spent, like “50 at Carrefour”.",
    categoryName: "Capture")
  static let openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    VoiceRequest.post()
    return .result()
  }
}

/// Everything here appears automatically in Shortcuts, Spotlight, Siri and the
/// Action Button picker, with no shortcut to build.
@available(iOS 16.0, *)
struct PulseShortcuts: AppShortcutsProvider {
  static var shortcutTileColor: ShortcutTileColor = .teal

  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: LogByVoiceIntent(),
      phrases: [
        "Log by voice in \(.applicationName)",
        "Log a payment in \(.applicationName)",
        "Log spending in \(.applicationName)",
      ],
      shortTitle: "Log by voice",
      systemImageName: "mic"
    )
    // Record Payment and Record Bank SMS are not offered as tiles: a tile
    // picked from the automation's app list cannot receive the payment or
    // the text (no Shortcut Input), so it always ran empty. They are added
    // with Add Action in a blank automation instead (see the in-app guide).
    AppShortcut(
      intent: CheckMailIntent(),
      phrases: ["Check for new mail in \(.applicationName)"],
      shortTitle: "Check for new mail",
      systemImageName: "envelope"
    )
    AppShortcut(
      intent: CaptureScreenshotIntent(),
      phrases: [
        "Capture a screenshot to \(.applicationName)",
        "Capture to \(.applicationName)",
      ],
      shortTitle: "Capture to Pulse",
      systemImageName: "camera.viewfinder"
    )
    AppShortcut(
      intent: AskThenCaptureIntent(),
      phrases: ["Log my last order in \(.applicationName)"],
      shortTitle: "Ask then Capture",
      systemImageName: "questionmark.bubble"
    )
  }
}

// MARK: - Speech for Log by voice

/// How every recognition request is set up, shared by the live microphone and
/// the simulator test that recognises a recorded clip, so the test checks what
/// the app really sends to Apple's recogniser.
enum SpeechSetup {
  /// Apple caps contextual strings; the first ones matter most.
  static let maxHints = 100

  static func configure(
    _ request: SFSpeechRecognitionRequest, hints: [String], onDevice: Bool
  ) {
    request.shouldReportPartialResults = true
    request.taskHint = .dictation
    // Merchants and the people you split with, so "Carrefour" and "KP" are
    // spelled right instead of guessed ("k4").
    request.contextualStrings = Array(hints.prefix(maxHints))
    request.addsPunctuation = false
    request.requiresOnDeviceRecognition = onDevice
  }

  /// English as spoken in the UAE when the phone has it, else the closest.
  static func recognizer(locale: String?) -> SFSpeechRecognizer? {
    for id in [locale, "en-AE", "en-IN", "en-GB", "en-US"].compactMap({ $0 }) {
      if let r = SFSpeechRecognizer(locale: Locale(identifier: id)) { return r }
    }
    return SFSpeechRecognizer()
  }

  /// Apple's full model (better with names) when it is reachable; the
  /// on-device one only offline.
  static func useOnDevice(_ r: SFSpeechRecognizer, preferServer: Bool) -> Bool {
    if !r.supportsOnDeviceRecognition { return false }
    return !preferServer || !r.isAvailable
  }

  /// Best reading first, then up to two others.
  static func readings(_ result: SFSpeechRecognitionResult) -> [String] {
    var out = [result.bestTranscription.formattedString]
    for t in result.transcriptions where out.count < 3 {
      if !out.contains(t.formattedString) { out.append(t.formattedString) }
    }
    return out
  }
}

/// The microphone side of Log by voice on iPhone (channel `pulse/speech`,
/// events on `pulse/speech/events`). Dart decides when the person has
/// finished (it knows whether the sentence is complete) and calls stop.
final class SpeechPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private let engine = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var lastText = ""
  private var finished = true
  private var hints: [String] = []
  private var locale: String?
  private var triedOnDevice = false
  /// Bumped on every start, so a late timer never ends a newer session.
  private var generation = 0

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = SpeechPlugin()
    let methods = FlutterMethodChannel(
      name: "pulse/speech", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)
    FlutterEventChannel(name: "pulse/speech/events", binaryMessenger: registrar.messenger())
      .setStreamHandler(instance)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      hints = args["hints"] as? [String] ?? []
      locale = args["locale"] as? String
      triedOnDevice = false
      authorize { ok in
        if ok { self.begin(preferServer: true) } else { self.emit(["type": "error", "code": "denied"]) }
        result(nil)
      }
    case "stop":
      request?.endAudio()
      stopAudio()
      // The final reading normally follows endAudio; never leave Dart waiting.
      let gen = generation
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
        if self?.generation == gen { self?.finish(text: nil) }
      }
      result(nil)
    case "cancel":
      finished = true
      task?.cancel()
      teardown()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func authorize(_ done: @escaping (Bool) -> Void) {
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else {
        DispatchQueue.main.async { done(false) }
        return
      }
      AVAudioSession.sharedInstance().requestRecordPermission { granted in
        DispatchQueue.main.async { done(granted) }
      }
    }
  }

  private func begin(preferServer: Bool) {
    teardown()
    guard let recognizer = SpeechSetup.recognizer(locale: locale) else {
      emit(["type": "error", "code": "unavailable"])
      return
    }
    let onDevice = SpeechSetup.useOnDevice(recognizer, preferServer: preferServer)
    if !onDevice && !recognizer.isAvailable {
      emit(["type": "error", "code": "unavailable"])
      return
    }
    triedOnDevice = triedOnDevice || onDevice
    generation += 1
    let req = SFSpeechAudioBufferRecognitionRequest()
    SpeechSetup.configure(req, hints: hints, onDevice: onDevice)
    request = req
    lastText = ""
    finished = false
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: .duckOthers)
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      input.removeTap(onBus: 0)
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        req.append(buffer)
      }
      engine.prepare()
      try engine.start()
    } catch {
      emit(["type": "error", "code": "audio"])
      teardown()
      return
    }
    emit(["type": "listening", "onDevice": onDevice])
    task = recognizer.recognitionTask(with: req) { [weak self] result, error in
      DispatchQueue.main.async { self?.onResult(result, error, recognizer: recognizer) }
    }
  }

  private func onResult(
    _ result: SFSpeechRecognitionResult?, _ error: Error?, recognizer: SFSpeechRecognizer
  ) {
    if finished { return }
    if let result = result {
      let readings = SpeechSetup.readings(result)
      lastText = readings.first ?? lastText
      if result.isFinal {
        finish(text: lastText, alternatives: Array(readings.dropFirst()))
      } else {
        emit(["type": "partial", "text": lastText, "alternatives": Array(readings.dropFirst())])
      }
      return
    }
    guard let error = error as NSError? else { return }
    if !lastText.isEmpty {
      finish(text: lastText)
      return
    }
    // Apple's server could not be reached: try once on the phone.
    if !triedOnDevice && recognizer.supportsOnDeviceRecognition && error.code != 1110 {
      begin(preferServer: false)
      return
    }
    finished = true
    teardown()
    emit(["type": "error", "code": error.code == 1110 ? "silence" : "failed:\(error.domain):\(error.code)"])
  }

  private func finish(text: String?, alternatives: [String] = []) {
    if finished { return }
    finished = true
    emit(["type": "final", "text": text ?? lastText, "alternatives": alternatives])
    teardown()
  }

  private func stopAudio() {
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
  }

  private func teardown() {
    stopAudio()
    task = nil
    request = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func emit(_ event: [String: Any]) {
    sink?(event)
  }
}
