import AppKit
import ApplicationServices
import Combine
import OSBCore
import SwiftUI

/// Owns the pipeline and turns engine events into HUD state and side effects.
@MainActor
final class AppModel: ObservableObject {
    enum Phase: String {
        case off = "Off"
        case watching = "Watching"
        case signing = "Signing"
        case recording = "Recording"
        case pending = "Waiting for confirm"
    }

    struct Note: Identifiable, Equatable {
        enum Kind { case info, success, warning, error }
        let id = UUID()
        let text: String
        let kind: Kind
        let at = Date()
    }

    // Live state
    @Published private(set) var isActive = false
    @Published private(set) var phase: Phase = .off
    @Published private(set) var lastFrame: HandFrame?
    @Published private(set) var stopProgress = 0.0
    @Published private(set) var pending: PendingUtterance?
    @Published private(set) var lastRecognition: Recognition?
    @Published private(set) var note: Note?
    @Published private(set) var log: [Note] = []
    @Published private(set) var recordingLabel: String?
    @Published private(set) var evaluation: TemplateRecognizer.Evaluation?
    /// Pack signs the pretrained ASL model can recognize without recordings (empty if it's off).
    @Published var useBuiltIns = UserDefaults.standard.object(forKey: "webcamASL") as? Bool ?? true {
        didSet {
            defaults.set(useBuiltIns, forKey: "webcamASL")
            apply(engine.cancel())
            rebuildRecognizer()
            if useBuiltIns && aslModel == nil { loadASLModel() }
        }
    }
    var aslEnabled: Bool { replay == nil && useBuiltIns && vocabulary.language == SignLanguagePack.asl.id }
    @Published private(set) var modelLabels: [String] = []
    private var aslModel: ASLModel?
    @Published private(set) var accessibilityTrusted = AXIsProcessTrusted()
    @Published private(set) var cameraStatus = CameraPipeline.authorization

    // Data
    @Published var vocabulary: Vocabulary {
        didSet {
            guard vocabulary != oldValue else { return }
            evaluation = nil
            if replay == nil { try? vocabularyStore.save(vocabulary) }
            rebuildRecognizer()
        }
    }
    @Published private(set) var isCapturingSession = false
    @Published private(set) var targets: [TargetConfig]

    // Settings (persisted)
    @Published var targetID: String { didSet { defaults.set(targetID, forKey: "targetID") } }
    @Published var mode: SegmentationMode {
        didSet { defaults.set(mode.rawValue, forKey: "mode"); engine.segmenter.mode = mode }
    }
    @Published var autoSend: Bool { didSet { defaults.set(autoSend, forKey: "autoSend"); applyPolicy() } }
    @Published var autoSendDelay: Double { didSet { defaults.set(autoSendDelay, forKey: "autoSendDelay"); applyPolicy() } }
    @Published var compose: ComposeMode {
        didSet { defaults.set(compose.rawValue, forKey: "compose"); engine.compose = compose; scheduleRewrite() }
    }
    /// Sentence mode: rewrite the word-by-word reading into natural English with the on-device model.
    @Published var rewriteSentences: Bool {
        didSet { defaults.set(rewriteSentences, forKey: "rewriteSentences"); scheduleRewrite() }
    }
    @Published private(set) var isRewriting = false
    private var rewriteTask: Task<Void, Never>?
    private let rewriter: GlossRewriter = OnDeviceGlossRewriter()

    @Published var zoneMinY: Double {
        didSet { defaults.set(zoneMinY, forKey: "zoneMinY"); engine.zone.minY = zoneMinY }
    }

    let engine: BridgeEngine
    private let camera = CameraPipeline()
    private let defaults = UserDefaults.standard
    private let vocabularyStore = JSONStore<Vocabulary>(url: OSBPaths.vocabulary)
    private let targetStore = JSONStore<[TargetConfig]>(url: OSBPaths.targets)
    private var ticker: Timer?
    private var hud: HUDController?
    private var lastFramePublish: TimeInterval = 0
    private let framing = FramingCheck()

    // Debug-session capture (menu › Capture debug session)
    private var captureFrames: [HandFrame] = []
    private var captureInputs: [TimedInput] = []
    private static let captureLimit = 30 * 60 * 5 // ~5 minutes at 30 fps

    // Headless replay (`--replay <session.json> --events-out <file>`), used by the app-level E2E test.
    struct ReplayLaunch {
        let session: ReplaySession
        let eventsOut: URL
    }
    private let replay: ReplayLaunch?
    /// `--ax-selftest <report-file>`: type into TextEdit using this app's own Accessibility permission.
    private let axSelfTestOut: URL? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--ax-selftest"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }()
    private var replayLog: [String] = []

    var target: TargetConfig { targets.first { $0.id == targetID } ?? .dryRunTarget }
    var recognizerReadyLabels: [String] { (engine.recognizer as? CombinedRecognizer)?.personal.readyLabels ?? [] }

    init() {
        replay = Self.parseReplayLaunch()
        let d = UserDefaults.standard

        if let replay {
            // Isolated: the session's vocabulary and settings, dry-run only, nothing persisted.
            let s = replay.session.settings
            vocabulary = replay.session.vocabulary
            targets = [.dryRunTarget]
            targetID = TargetConfig.dryRunTarget.id
            mode = s.mode
            if case .autoSend(let delay) = s.policy { autoSend = true; autoSendDelay = delay } else { autoSend = false; autoSendDelay = 3 }
            zoneMinY = s.zone.minY
            compose = s.compose ?? .single
            rewriteSentences = false // replays stay deterministic
            engine = BridgeEngine(mode: s.mode, policy: s.policy, zone: s.zone)
            engine.compose = s.compose ?? .single
        } else {
            vocabulary = (try? vocabularyStore.load()) ?? .starter

            // Seed targets.json with the presets the first time, then respect the user's edits.
            let loaded = TargetConfig.merged(withSaved: (try? targetStore.load()) ?? [])
            targets = loaded
            try? targetStore.save(loaded)

            let savedMode = SegmentationMode(rawValue: d.string(forKey: "mode") ?? "") ?? .presence
            // Low by default: on a laptop the camera frames the face, so signs at chest height sit
            // near the bottom of the image, and resting hands are usually out of view anyway.
            let savedZone = d.object(forKey: "zoneMinY") as? Double ?? 0.15
            targetID = d.string(forKey: "targetID") ?? TargetConfig.dryRunTarget.id
            mode = savedMode
            autoSend = d.bool(forKey: "autoSend")
            autoSendDelay = max(SendPolicy.minimumAutoDelay, d.object(forKey: "autoSendDelay") as? Double ?? 3)
            zoneMinY = savedZone
            let savedCompose = ComposeMode(rawValue: d.string(forKey: "compose") ?? "") ?? .single
            compose = savedCompose
            rewriteSentences = d.object(forKey: "rewriteSentences") as? Bool ?? true
            engine = BridgeEngine(mode: savedMode, zone: SigningZone(minY: savedZone))
            engine.compose = savedCompose
            applyPolicy()
        }
        rebuildRecognizer()

        camera.onFrame = { [weak self] frame in self?.handle(frame) }
        hud = HUDController(model: self)
        if let i = CommandLine.arguments.firstIndex(of: "--check-skydive-draft"), i + 1 < CommandLine.arguments.count {
            let out = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            Task { @MainActor in
                let result: String
                do { result = try await TargetDriver.checkSkydiveDraft() ? "draft protected" : "check failed" }
                catch { result = error.localizedDescription }
                try? result.write(to: out, atomically: true, encoding: .utf8)
                exit(0)
            }
        } else if let i = CommandLine.arguments.firstIndex(of: "--deliver"), i + 3 < CommandLine.arguments.count {
            // Developer check: deliver one message to a target exactly as a confirmed sign would.
            let id = CommandLine.arguments[i + 1], text = CommandLine.arguments[i + 2]
            let out = URL(fileURLWithPath: CommandLine.arguments[i + 3])
            Task { @MainActor in
                var result: String
                if let target = self.targets.first(where: { $0.id == id }) {
                    do { result = "ok: " + (try await TargetDriver.deliver(text, to: target)) }
                    catch { result = "error: \(error.localizedDescription)" }
                } else { result = "error: no target \(id)" }
                try? (result + "\n").write(to: out, atomically: true, encoding: .utf8)
                exit(0)
            }
        } else if let i = CommandLine.arguments.firstIndex(of: "--probe-invoke"), i + 2 < CommandLine.arguments.count {
            let id = CommandLine.arguments[i + 1], out = URL(fileURLWithPath: CommandLine.arguments[i + 2])
            Task { @MainActor in
                let lines = await TargetDriver.probeInvoke(self.targets.first { $0.id == id } ?? .skydive)
                try? (lines.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8)
                exit(0)
            }
        } else if let out = axSelfTestOut {
            Task { @MainActor in await self.runAXSelfTest(writingTo: out) }
        } else if let replay {
            Task { @MainActor in self.runReplay(replay) }
        } else {
            registerHotKeys()
            loadASLModel()
        }
    }

    // MARK: - Activation

    func setActive(_ on: Bool) {
        Task { await (on ? activate() : deactivate()) }
    }

    private func activate() async {
        guard !isActive else { return }
        if CameraPipeline.authorization == .notDetermined { _ = await CameraPipeline.requestAccess() }
        cameraStatus = CameraPipeline.authorization
        guard cameraStatus == .authorized else {
            post("Camera access is off. Allow it in System Settings › Privacy & Security › Camera.", .error)
            return
        }
        do {
            try camera.start()
        } catch {
            post(error.localizedDescription, .error)
            return
        }
        isActive = true
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        refreshPermissions()
        updatePhase()
        hud?.show()
        if !engine.recognizerIsReady && !aslEnabled {
            post("No signs recorded yet. Open Vocabulary to record some.", .warning)
        }
    }

    private func deactivate() async {
        delivery.cancel()
        camera.stop()
        ticker?.invalidate()
        ticker = nil
        apply(engine.cancel())
        engine.stopRecording()
        recordingLabel = nil
        isActive = false
        lastFrame = nil
        stopProgress = 0
        updatePhase()
        hud?.hide()
    }

    // MARK: - Pipeline

    private func handle(_ frame: HandFrame) {
        guard isActive else { return }
        // ~15 Hz is plenty for the skeleton preview; the engine still sees every frame.
        if frame.time - lastFramePublish > 0.066 {
            lastFrame = frame
            lastFramePublish = frame.time
        }
        if isCapturingSession {
            captureFrames.append(frame)
            if captureFrames.count >= Self.captureLimit { toggleSessionCapture() }
        }
        if framing.update(frame) { post(FramingCheck.advice, .warning) }
        apply(engine.process(frame))
        updatePhase()
    }

    private func tick() {
        apply(engine.tick(now: ProcessInfo.processInfo.systemUptime))
        updatePhase()
    }

    private func apply(_ events: [EngineEvent]) {
        for event in events {
            if replay != nil, let line = EventSummary.describe(event) { replayLog.append("event: " + line) }
            switch event {
            case .segmentStarted, .segmentDiscarded:
                break
            case .captured(let label, let frames):
                recordingLabel = nil
                if frames.count < 6 {
                    post("That was too short to use as a sample. Try again.", .warning)
                } else if let n = vocabulary.addSample(frames, to: label) {
                    post("Recorded sample \(n) for \(label).", .success)
                }
            case .recognized(let r):
                lastRecognition = r
            case .rejected(let r):
                lastRecognition = r
                if r != nil {
                    post("Uncertain match. Try one sign at a time, then lower your hands.", .warning)
                } else {
                    post(aslEnabled ? "Keep your wrists in view for the whole sign." : "Open Vocabulary to record a sign.", .warning)
                }
            case .pending(let p):
                pending = p
                scheduleRewrite()
            case .send(let p):
                pending = nil
                rewriteTask?.cancel()
                deliver(p)
            case .cancelled(let p):
                pending = nil
                rewriteTask?.cancel()
                post("Cancelled “\(p.text)”.", .info)
            case .stopProgress(let v):
                stopProgress = v
            case .emergencyStop:
                performStop()
            }
        }
    }

    /// Language name used when asking the model to rewrite, from the vocabulary's pack.
    var languageName: String { SignLanguagePack.pack(id: vocabulary.language)?.name ?? "sign language" }

    /// Rewrite the pending sentence a moment after the last sign, so quick signing doesn't start a
    /// rewrite per sign. The rewrite only replaces the shown text if the sentence hasn't changed.
    private func scheduleRewrite() {
        rewriteTask?.cancel()
        isRewriting = false
        guard replay == nil, compose == .sentence, rewriteSentences, OnDeviceGlossRewriter.isAvailable,
              let p = pending, p.signs.count >= 2, !p.rewritten else { return }
        let signs = p.signs, id = p.id, language = languageName, rewriter = rewriter
        isRewriting = true
        rewriteTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let text = await rewriter.rewrite(signs, language: language)
            guard !Task.isCancelled, let self else { return }
            self.isRewriting = false
            if let text, let revised = self.engine.gate.revise(id: id, signs: signs, text: text) {
                self.pending = revised
            }
        }
    }

    func adopt(_ pack: SignLanguagePack) {
        let added = vocabulary.adopt(pack)
        // rebuildRecognizer() has run (vocabulary didSet), so modelLabels reflects the new pack.
        let builtIn = modelLabels.count
        post("Added \(added) \(pack.name) signs. "
             + (builtIn > 0 ? "\(builtIn) work now (marked built-in); record the rest." : "Record each one to use it."), .success)
    }

    private let delivery = DeliverySession()

    private func deliver(_ p: PendingUtterance) {
        let target = target
        let started = delivery.begin(to: target) { [self] in
            do {
                let how = try await TargetDriver.deliver(p.text, to: target)
                try Task.checkCancellation()
                post("Sent “\(p.text)” → \(target.name) (\(how)).", .success)
            } catch {
                if !Task.isCancelled { post(error.localizedDescription, .error) }
            }
            refreshPermissions()
        }
        if !started { post("Another request is being delivered. This one was skipped.", .warning) }
    }

    private func performStop() {
        let target = delivery.cancel() ?? self.target
        post(TargetDriver.stop(target).message(targetName: target.name), .warning)
    }

    private func updatePhase() {
        let next: Phase
        if !isActive { next = .off }
        else if recordingLabel != nil { next = .recording }
        else if engine.segmenter.isSigning { next = .signing }
        else if pending != nil { next = .pending }
        else { next = .watching }
        if next != phase { phase = next }
    }

    // MARK: - User actions

    func confirm() { captureInput(.confirm); apply(engine.confirm()) }
    func cancel() { captureInput(.cancel); apply(engine.cancel()) }
    func emergencyStop() { captureInput(.stop); apply(engine.emergencyStop()) }

    func pushToSign() {
        guard isActive else { return }
        captureInput(.pushToSign)
        if mode != .explicit {
            post("Push-to-sign is off. Switch Segmentation to “Push-to-sign” to use ⌃⌥S.", .info)
            return
        }
        apply(engine.toggleSegment(now: ProcessInfo.processInfo.systemUptime))
        updatePhase()
    }

    func record(label: String) {
        guard isActive else {
            post("Turn OSB on first: recording uses the camera.", .warning)
            return
        }
        captureInput(.record(label: label))
        engine.startRecording(label: label)
        recordingLabel = label
        updatePhase()
        post(mode == .explicit
             ? "Recording \(label): press ⌃⌥S, sign, press ⌃⌥S again."
             : "Recording \(label): raise your hands, sign it once, then rest your hands.", .info)
    }

    func cancelRecording() {
        engine.stopRecording()
        recordingLabel = nil
        updatePhase()
    }

    func evaluate() {
        guard let r = (engine.recognizer as? CombinedRecognizer)?.personal else { return }
        evaluation = r.leaveOneOut()
    }

    func addEntry() -> VocabularyEntry.ID {
        var n = 1
        while vocabulary.entries.contains(where: { $0.label == "NEW-SIGN-\(n)" }) { n += 1 }
        let entry = VocabularyEntry(label: "NEW-SIGN-\(n)", prompt: "")
        vocabulary.entries.append(entry)
        return entry.id
    }

    func reloadTargets() {
        targets = (try? targetStore.load()) ?? TargetConfig.presets
        post("Reloaded \(targets.count) targets from targets.json.", .info)
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func refreshPermissions() {
        accessibilityTrusted = AXIsProcessTrusted()
        cameraStatus = CameraPipeline.authorization
    }

    // MARK: - Plumbing

    private func applyPolicy() {
        engine.gate.policy = autoSend && !aslEnabled ? .autoSend(delay: max(autoSendDelay, SendPolicy.minimumAutoDelay)) : .confirm
    }

    private func rebuildRecognizer() {
        // The pretrained model only applies to an ASL vocabulary; the signer's recordings come first.
        if replay == nil {
            if aslEnabled && engine.gate.pending?.deadline != nil { apply(engine.cancel()) }
            applyPolicy()
            engine.segmenter.config.cooldown = aslEnabled ? 0.5 : SigningSegmenter.Config().cooldown
        }
        let pretrained = aslEnabled
            ? aslModel.map { ASLModelRecognizer(model: $0, vocabulary: vocabulary) } : nil
        engine.recognizer = CombinedRecognizer(personal: TemplateRecognizer(vocabulary: vocabulary), pretrained: pretrained)
        modelLabels = pretrained?.labels ?? []
        camera.tracksFace = pretrained?.model.usesFace ?? false
        evaluation = nil
    }

    /// The bundled model (`OSB-ASL.mlpackage` in the app's Resources), or one placed in the support
    /// folder for development builds. Replays never load it, so they stay deterministic.
    ///
    /// Used only with the ASL pack. All built-in previews require confirmation.
    private func loadASLModel() {
        guard useBuiltIns else { return }
        let candidates = [
            Bundle.main.url(forResource: "OSB-ASL", withExtension: "mlpackage"),
            OSBPaths.supportDirectory.appendingPathComponent("OSB-ASL.mlpackage"),
        ].compactMap { $0 }.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard let url = candidates.first else { post("ASL model missing. Use the packaged app.", .warning); return }
        Task { @MainActor in
            do {
                aslModel = try await ASLModel.load(from: url)
                rebuildRecognizer()
            } catch {
                post("Couldn't load the ASL model: \(error.localizedDescription)", .warning)
            }
        }
    }

    private func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.register(HotKeyCenter.stop) { [weak self] in self?.emergencyStop() }
        center.register(HotKeyCenter.confirm) { [weak self] in self?.confirm() }
        center.register(HotKeyCenter.cancel) { [weak self] in self?.cancel() }
        center.register(HotKeyCenter.pushToSign) { [weak self] in self?.pushToSign() }
    }

    // MARK: - Debug session capture

    /// Start/stop recording a replayable session (landmarks + inputs, no video) for bug reports.
    func toggleSessionCapture() {
        if isCapturingSession {
            isCapturingSession = false
            let session = ReplaySession(
                name: "capture-" + ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-"),
                notes: "Captured from the app. Contains hand-joint coordinates and your recorded vocabulary; no video.",
                settings: ReplaySettings(mode: mode, policy: engine.gate.policy, zone: engine.zone),
                vocabulary: vocabulary,
                frames: captureFrames,
                inputs: captureInputs,
                tailSeconds: 1
            ).normalized()
            captureFrames = []
            captureInputs = []
            let url = OSBPaths.sessions.appendingPathComponent(session.name + ".json")
            do {
                try session.save(to: url)
                post("Saved debug session (\(session.frames.count) frames) to \(url.lastPathComponent).", .success)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                post("Couldn't save the session: \(error.localizedDescription)", .error)
            }
        } else {
            guard isActive else {
                post("Turn OSB on first: a session records what the camera sees.", .warning)
                return
            }
            captureFrames = []
            captureInputs = []
            isCapturingSession = true
            post("Capturing a debug session. Choose Stop capture when done.", .info)
        }
    }

    private func captureInput(_ input: ReplayInput) {
        guard isCapturingSession else { return }
        captureInputs.append(TimedInput(time: ProcessInfo.processInfo.systemUptime, input: input))
    }

    // MARK: - Accessibility self-test (E2E)

    private func runAXSelfTest(writingTo out: URL) async {
        if !AXIsProcessTrusted() {
            // Shows the system prompt and adds OpenSignBridge to the Accessibility list.
            requestAccessibility()
        }
        let report = await AccessibilitySelfTest.run()
        let text = report.lines.joined(separator: "\n") + "\n"
        if (try? text.write(to: out, atomically: true, encoding: .utf8)) == nil {
            FileHandle.standardOutput.write(Data(text.utf8))
        }
        exit(report.passed ? 0 : 1)
    }

    // MARK: - Headless replay (E2E)

    private static func parseReplayLaunch() -> ReplayLaunch? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--replay"), i + 1 < args.count else { return nil }
        let outPath = args.firstIndex(of: "--events-out").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            ?? "/dev/stdout"
        do {
            let session = try ReplaySession.load(from: URL(fileURLWithPath: args[i + 1])).normalized()
            return ReplayLaunch(session: session, eventsOut: URL(fileURLWithPath: outPath))
        } catch {
            FileHandle.standardError.write(Data("osb: couldn't load replay session: \(error)\n".utf8))
            exit(2)
        }
    }

    /// Feeds the session through the real app model in real time: same timers, same delivery path
    /// (dry-run target), same HUD. Writes the event + note log, then quits.
    private func runReplay(_ r: ReplayLaunch) {
        isActive = true
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        hud?.show()
        updatePhase()

        let base = ProcessInfo.processInfo.systemUptime + 0.3
        let now = DispatchTime.now() + 0.3
        for original in r.session.frames {
            let offset = original.time
            var shifted = original
            shifted.time = base + offset
            let frame = shifted
            DispatchQueue.main.asyncAfter(deadline: now + offset) { [weak self] in self?.handle(frame) }
        }
        for input in r.session.inputs {
            DispatchQueue.main.asyncAfter(deadline: now + input.time) { [weak self] in
                guard let self else { return }
                switch input.input {
                case .confirm: self.confirm()
                case .cancel: self.cancel()
                case .stop: self.emergencyStop()
                case .pushToSign: self.pushToSign()
                case .record(let label): self.record(label: label)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: now + r.session.endTime + 0.8) { [weak self] in
            guard let self else { return }
            let text = self.replayLog.joined(separator: "\n") + "\n"
            do {
                try text.write(to: r.eventsOut, atomically: true, encoding: .utf8)
            } catch {
                FileHandle.standardOutput.write(Data(text.utf8))
            }
            exit(0)
        }
    }

    func post(_ text: String, _ kind: Note.Kind) {
        if replay != nil { replayLog.append("note: " + text) }
        let n = Note(text: text, kind: kind)
        note = n
        log.insert(n, at: 0)
        if log.count > 30 { log.removeLast() }
        Task {
            try? await Task.sleep(for: .seconds(5))
            if self.note == n { self.note = nil }
        }
    }
}

extension BridgeEngine {
    var recognizerIsReady: Bool {
        if let combo = recognizer as? CombinedRecognizer { return combo.personal.isReady || combo.pretrained != nil }
        return (recognizer as? TemplateRecognizer)?.isReady ?? false
    }
}
