import Foundation

public enum EngineEvent: Equatable, Sendable {
    case segmentStarted
    case segmentDiscarded
    /// Recording mode: a segment was captured as a sample for `label` instead of being recognized.
    case captured(label: String, frames: [HandFrame])
    case recognized(Recognition)
    /// The segment didn't match anything well enough. nil = no vocabulary recorded yet.
    case rejected(Recognition?)
    case pending(PendingUtterance)
    case send(PendingUtterance)
    case cancelled(PendingUtterance)
    case stopProgress(Double)
    case emergencyStop
}

/// The whole frames → events pipeline, with no camera, UI or side effects, so it can be tested with
/// synthetic frames. The app feeds it frames and turns its events into HUD updates and keystrokes.
public final class BridgeEngine {
    public let segmenter: SigningSegmenter
    public let stopDetector: StopGestureDetector
    public let gate: ConfirmationGate
    public var zone: SigningZone
    public var recognizer: SignRecognizer?
    public var compose: ComposeMode = .single
    public private(set) var recordingLabel: String?

    private var buffer = FrameBuffer()
    private var lastStopProgress: Double = 0

    public init(
        mode: SegmentationMode = .presence,
        policy: SendPolicy = .confirm,
        zone: SigningZone = SigningZone(),
        recognizer: SignRecognizer? = nil
    ) {
        segmenter = SigningSegmenter(mode: mode)
        stopDetector = StopGestureDetector()
        gate = ConfirmationGate(policy: policy)
        self.zone = zone
        self.recognizer = recognizer
    }

    /// The next finished segment becomes a sample for `label`.
    public func startRecording(label: String) { recordingLabel = label }
    public func stopRecording() { recordingLabel = nil }

    public func process(_ frame: HandFrame) -> [EngineEvent] {
        var out: [EngineEvent] = []
        buffer.append(frame)

        let stop = stopDetector.update(frame)
        if stop.progress != lastStopProgress {
            lastStopProgress = stop.progress
            out.append(.stopProgress(stop.progress))
        }
        if stop.fired { return out + emergencyStop() }

        if let ev = segmenter.update(time: frame.time, handsInZone: zone.contains(frame)) {
            out += handle(ev, now: frame.time)
        }
        return out
    }

    /// Call on a timer so auto-send fires even if the camera delivers no frames.
    public func tick(now: TimeInterval) -> [EngineEvent] {
        gate.tick(now: now).map { [.send($0)] } ?? []
    }

    /// Explicit mode: the push-to-sign hotkey.
    public func toggleSegment(now: TimeInterval) -> [EngineEvent] {
        segmenter.toggle(time: now).map { handle($0, now: now) } ?? []
    }

    public func confirm() -> [EngineEvent] { gate.confirm().map { [.send($0)] } ?? [] }
    public func cancel() -> [EngineEvent] { gate.cancel().map { [.cancelled($0)] } ?? [] }

    /// Drops everything in flight. Runs before (and regardless of) any keystrokes to the target.
    public func emergencyStop() -> [EngineEvent] {
        segmenter.cancel()
        recordingLabel = nil
        var out: [EngineEvent] = []
        if let p = gate.cancel() { out.append(.cancelled(p)) }
        out.append(.emergencyStop)
        return out
    }

    private func handle(_ event: SegmentEvent, now: TimeInterval) -> [EngineEvent] {
        switch event {
        case .started:
            return [.segmentStarted]
        case .discarded:
            return [.segmentDiscarded]
        case .ended(let start, let end):
            let frames = buffer.frames(from: start, to: end)
            if let label = recordingLabel {
                recordingLabel = nil
                return [.captured(label: label, frames: frames)]
            }
            guard let r = recognizer?.recognize(frames) else { return [.rejected(nil)] }
            guard r.accepted else { return [.rejected(r)] }
            switch r.label {
            case VocabularyEntry.confirmLabel:
                return [.recognized(r)] + confirm()
            case VocabularyEntry.cancelLabel:
                return [.recognized(r)] + cancel()
            case VocabularyEntry.deleteLastLabel:
                guard compose == .sentence, let before = gate.pending else { return [.recognized(r)] }
                if let p = gate.deleteLast(now: now) { return [.recognized(r), .pending(p)] }
                return [.recognized(r), .cancelled(before)]
            default:
                switch compose {
                case .single:
                    return [.recognized(r), .pending(gate.propose(label: r.label, text: r.prompt, now: now))]
                case .sentence:
                    let word = SignedWord(gloss: r.label, meaning: r.prompt)
                    return [.recognized(r), .pending(gate.append(word, now: now))]
                }
            }
        }
    }
}
