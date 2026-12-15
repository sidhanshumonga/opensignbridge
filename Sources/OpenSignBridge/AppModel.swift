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
    @Published private(set) var accessibilityTrusted = AXIsProcessTrusted()
    @Published private(set) var cameraStatus = CameraPipeline.authorization

    // Data
    @Published var vocabulary: Vocabulary {
        didSet {
            guard vocabulary != oldValue else { return }
            try? vocabularyStore.save(vocabulary)
            rebuildRecognizer()
        }
    }
    @Published private(set) var targets: [TargetConfig]

    // Settings (persisted)
    @Published var targetID: String { didSet { defaults.set(targetID, forKey: "targetID") } }
    @Published var mode: SegmentationMode {
        didSet { defaults.set(mode.rawValue, forKey: "mode"); engine.segmenter.mode = mode }
    }
    @Published var autoSend: Bool { didSet { defaults.set(autoSend, forKey: "autoSend"); applyPolicy() } }
    @Published var autoSendDelay: Double { didSet { defaults.set(autoSendDelay, forKey: "autoSendDelay"); applyPolicy() } }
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

    var target: TargetConfig { targets.first { $0.id == targetID } ?? .dryRunTarget }
    var recognizerReadyLabels: [String] { (engine.recognizer as? TemplateRecognizer)?.readyLabels ?? [] }

    init() {
        let vocab = (try? vocabularyStore.load()) ?? .starter
        vocabulary = vocab

        // Seed targets.json with the presets the first time, then respect the user's edits.
        var loaded = (try? targetStore.load()) ?? []
        for preset in TargetConfig.presets where !loaded.contains(where: { $0.id == preset.id }) {
            loaded.append(preset)
        }
        targets = loaded
        try? targetStore.save(loaded)

        let d = UserDefaults.standard
        let savedMode = SegmentationMode(rawValue: d.string(forKey: "mode") ?? "") ?? .presence
        let savedZone = d.object(forKey: "zoneMinY") as? Double ?? 0.2
        targetID = d.string(forKey: "targetID") ?? TargetConfig.dryRunTarget.id
        mode = savedMode
        autoSend = d.bool(forKey: "autoSend")
        autoSendDelay = max(SendPolicy.minimumAutoDelay, d.object(forKey: "autoSendDelay") as? Double ?? 3)
        zoneMinY = savedZone

        engine = BridgeEngine(mode: savedMode, zone: SigningZone(minY: savedZone))
        applyPolicy()
        rebuildRecognizer()

        camera.onFrame = { [weak self] frame in self?.handle(frame) }
        registerHotKeys()
        hud = HUDController(model: self)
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
        if !engine.recognizerIsReady {
            post("No signs recorded yet. Open Vocabulary to record some.", .warning)
        }
    }

    private func deactivate() async {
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
        apply(engine.process(frame))
        updatePhase()
    }

    private func tick() {
        apply(engine.tick(now: ProcessInfo.processInfo.systemUptime))
        updatePhase()
    }

    private func apply(_ events: [EngineEvent]) {
        for event in events {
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
                if let r {
                    post("Not sure what that was (closest: \(r.label), \(Int(r.confidence * 100))%). Nothing queued.", .warning)
                } else {
                    post("No signs recorded yet. Open Vocabulary to record some.", .warning)
                }
            case .pending(let p):
                pending = p
            case .send(let p):
                pending = nil
                deliver(p)
            case .cancelled(let p):
                pending = nil
                post("Cancelled “\(p.text)”.", .info)
            case .stopProgress(let v):
                stopProgress = v
            case .emergencyStop:
                performStop()
            }
        }
    }

    private func deliver(_ p: PendingUtterance) {
        let target = target
        Task {
            do {
                let how = try await TargetDriver.deliver(p.text, to: target)
                post("Sent “\(p.text)” → \(target.name) (\(how)).", .success)
            } catch {
                post(error.localizedDescription, .error)
            }
            refreshPermissions()
        }
    }

    private func performStop() {
        switch TargetDriver.stop(target) {
        case .sentKeys(let keys): post("STOP — sent \(keys) to \(target.name).", .warning)
        case .skipped(let why): post("STOP — cleared pending. \(why).", .warning)
        }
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

    func confirm() { apply(engine.confirm()) }
    func cancel() { apply(engine.cancel()) }
    func emergencyStop() { apply(engine.emergencyStop()) }

    func pushToSign() {
        guard isActive else { return }
        if mode != .explicit {
            post("Push-to-sign is off. Switch Segmentation to “Push-to-sign” to use ⌃⌥Space.", .info)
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
        engine.startRecording(label: label)
        recordingLabel = label
        updatePhase()
        post(mode == .explicit
             ? "Recording \(label): press ⌃⌥Space, sign, press ⌃⌥Space again."
             : "Recording \(label): raise your hands, sign it once, then rest your hands.", .info)
    }

    func cancelRecording() {
        engine.stopRecording()
        recordingLabel = nil
        updatePhase()
    }

    func evaluate() {
        guard let r = engine.recognizer as? TemplateRecognizer else { return }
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
        engine.gate.policy = autoSend ? .autoSend(delay: max(autoSendDelay, SendPolicy.minimumAutoDelay)) : .confirm
    }

    private func rebuildRecognizer() {
        engine.recognizer = TemplateRecognizer(vocabulary: vocabulary)
        evaluation = nil
    }

    private func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.register(HotKeyCenter.stop) { [weak self] in self?.emergencyStop() }
        center.register(HotKeyCenter.confirm) { [weak self] in self?.confirm() }
        center.register(HotKeyCenter.cancel) { [weak self] in self?.cancel() }
        center.register(HotKeyCenter.pushToSign) { [weak self] in self?.pushToSign() }
    }

    func post(_ text: String, _ kind: Note.Kind) {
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
    var recognizerIsReady: Bool { (recognizer as? TemplateRecognizer)?.isReady ?? false }
}
