import AppKit
import OSBCore
import SwiftUI

struct VocabularyView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: VocabularyEntry.ID?
    @State private var query = ""
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $selection) {
                ForEach(model.vocabulary.entries.filter { query.isEmpty || $0.label.localizedCaseInsensitiveContains(query) }) { entry in
                    HStack {
                        Text(entry.label).font(.system(.body, design: .monospaced))
                        if entry.isControl {
                            Text("control").font(.caption2).padding(.horizontal, 4)
                                .background(.quaternary, in: Capsule())
                        }
                        Spacer()
                        if model.modelLabels.contains(entry.label) {
                            Text("built-in").font(.caption2).padding(.horizontal, 4)
                                .background(.blue.opacity(0.18), in: Capsule())
                                .help("The ASL model recognizes this sign without recordings. Your own recordings take priority.")
                        }
                        SampleBadge(count: entry.samples.count)
                    }
                    .tag(entry.id)
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Find a sign")
            .navigationSplitViewColumnWidth(min: 220, ideal: 250)
            .toolbar {
                ToolbarItem {
                    Button { query = ""; selection = model.addEntry() } label: { Label("Add sign", systemImage: "plus") }
                }
                // Also on the intro page, but the window opens on a sign, so keep it reachable here.
                ToolbarItem {
                    Button {
                        model.adopt(.asl)
                        selection = nil   // show the intro, which explains the built-in signs
                    } label: {
                        Label(model.vocabulary.language == SignLanguagePack.asl.id ? "Add missing ASL signs" : "Add ASL signs",
                              systemImage: "text.badge.plus")
                    }
                    .help("Add the American Sign Language starter signs. Your own signs and recordings are kept.")
                }
            }
            .safeAreaInset(edge: .bottom) { evaluationPanel }
        } detail: {
            if let id = selection, let i = model.vocabulary.entries.firstIndex(where: { $0.id == id }) {
                EntryDetail(id: id, snapshot: model.vocabulary.entries[i], onDelete: { selection = nil })
            } else {
                intro
            }
        }
        .frame(minWidth: 820, minHeight: 540)
        .onAppear {
            // Menu-bar apps don't come forward on their own, and an empty selection left the
            // window looking blank. Bring it forward and open on the user's first sign.
            NSApp.activate()
            columns = .all
            if selection == nil {
                selection = (model.vocabulary.entries.last { !$0.isControl && !$0.samples.isEmpty }
                    ?? model.vocabulary.entries.first { !$0.isControl }
                    ?? model.vocabulary.entries.first)?.id
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Teach OSB your signs").font(.title2.bold())
            Text("""
            You record your own signs, in your own language and dialect, 3–5 times each. Matching runs \
            entirely on this Mac.

            1. Turn OSB on from the menu bar.
            2. Pick a sign on the left (or add one) and set the English it should send.
            3. Press Record, then sign it once. Repeat until it has 3–5 samples.
            4. Record CONFIRM and CANCEL too: they send or drop the pending message hands-free.
            5. Press “Check vocabulary” to find signs that are too alike.
            """)
            .fixedSize(horizontal: false, vertical: true)
            ForEach(SignLanguagePack.all) { pack in
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(pack.summary).fixedSize(horizontal: false, vertical: true)
                        if pack.id == SignLanguagePack.asl.id, !model.modelLabels.isEmpty {
                            Text("Built-in, no recording needed: \(model.modelLabels.joined(separator: ", ")). "
                                 + "Camera accuracy varies. Check the preview before confirming, "
                                 + "and record any it misses.")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button(model.vocabulary.language == pack.id ? "Add any missing \(pack.name) signs" : "Add \(pack.name) starter signs") {
                            model.adopt(pack)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(pack.name).font(.headline)
                }
                .frame(maxWidth: 520)
            }
            SkeletonView(frame: model.lastFrame, zoneMinY: model.zoneMinY, stopMinY: model.engine.stopDetector.config.minWristY)
                .frame(maxWidth: 520)
            Spacer()
        }
        .padding(24)
    }

    private var evaluationPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button("Check vocabulary") { model.evaluate() }
                .disabled(model.vocabulary.sampleCount < 2)
            if let e = model.evaluation {
                if e.total == 0 {
                    Text("Record at least 2 samples of a sign to check it.").font(.caption)
                } else {
                    Text("\(e.correct)/\(e.total) samples matched their own sign (\(Int(e.accuracy * 100))%)")
                        .font(.caption.bold())
                    ForEach(e.confusions.sorted { $0.value > $1.value }, id: \.key) { c, n in
                        Text("\(c.actual) looked like \(c.predicted) ×\(n)").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }
}

private struct SampleBadge: View {
    let count: Int
    var body: some View {
        Text("\(count)")
            .font(.caption.monospacedDigit())
            .padding(.horizontal, 6)
            .background(count >= 3 ? Color.green.opacity(0.25) : count > 0 ? Color.orange.opacity(0.25) : Color.gray.opacity(0.2),
                        in: Capsule())
    }
}

private struct EntryDetail: View {
    @EnvironmentObject var model: AppModel
    // Look the entry up by id every time: after "Delete this sign" SwiftUI can still read this
    // view's bindings once, and a stored array index would then point past the end (a crash).
    let id: VocabularyEntry.ID
    /// Shown for that last read, after the entry is gone.
    let snapshot: VocabularyEntry
    let onDelete: () -> Void

    private var entry: VocabularyEntry { model.vocabulary.entries.first { $0.id == id } ?? snapshot }

    private func update(_ change: (inout VocabularyEntry) -> Void) {
        guard let i = model.vocabulary.entries.firstIndex(where: { $0.id == id }) else { return }
        change(&model.vocabulary.entries[i])
    }
    private var isRecordingThis: Bool { model.recordingLabel == entry.label }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.modelLabels.contains(entry.label) {
                    Label("Built-in preview available. Recording examples is optional.", systemImage: "checkmark.circle")
                        .foregroundStyle(.teal)
                }
                Form {
                    TextField("Label (your gloss)", text: Binding(
                        get: { entry.label },
                        set: { v in update { $0.label = v.uppercased().replacingOccurrences(of: " ", with: "-") } }
                    ))
                    .disabled(entry.isControl)
                    if entry.isControl {
                        Text(entry.label == VocabularyEntry.confirmLabel
                             ? "Signing this sends the pending message."
                             : entry.label == VocabularyEntry.deleteLastLabel
                             ? "In sentence mode, signing this removes the last sign you added."
                             : "Signing this drops the pending message.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        TextField(model.compose == .sentence ? "Means" : "Sends", text: Binding(
                            get: { entry.prompt },
                            set: { v in update { $0.prompt = v } }
                        ), axis: .vertical)
                        if let pack = SignLanguagePack.pack(id: model.vocabulary.language), let url = pack.lookup(entry.label) {
                            Link("Look up \(entry.label) (\(pack.name))", destination: url).font(.caption)
                        }
                    }
                }

                HStack(spacing: 12) {
                    if isRecordingThis {
                        Button("Cancel recording") { model.cancelRecording() }
                        ProgressView().controlSize(.small)
                        Text(model.engine.segmenter.isSigning ? "Capturing…" : "Waiting for you to sign…")
                            .foregroundStyle(.secondary)
                    } else {
                        Button { model.record(label: entry.label) } label: {
                            Label("Record sample", systemImage: "record.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.purple)
                        .disabled(model.recordingLabel != nil)
                    }
                    Spacer()
                    if !model.isActive {
                        Text("Turn OSB on in the menu bar to record.").font(.caption).foregroundStyle(.orange)
                    }
                }

                SkeletonView(frame: model.lastFrame, zoneMinY: model.zoneMinY,
                             stopMinY: model.engine.stopDetector.config.minWristY)
                    .frame(maxWidth: 560)

                Text("Samples (\(entry.samples.count))").font(.headline)
                if entry.samples.isEmpty {
                    Text("None yet. 3–5 samples, signed naturally with slight variation, work best.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(entry.samples.enumerated()), id: \.element.id) { i, s in
                    HStack {
                        Text("#\(i + 1)").monospacedDigit()
                        Text(s.recordedAt, style: .relative).foregroundStyle(.secondary)
                        Text("· \(s.frames.count) frames, \(duration(s), specifier: "%.1f") s").foregroundStyle(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            update { $0.samples.removeAll { $0.id == s.id } }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }

                if !entry.isControl {
                    Divider()
                    Button("Delete this sign", role: .destructive) {
                        onDelete()
                        model.vocabulary.entries.removeAll { $0.id == id }
                    }
                }
            }
            .padding(20)
        }
    }

    private func duration(_ s: SignSample) -> Double {
        guard let a = s.frames.first?.time, let b = s.frames.last?.time else { return 0 }
        return b - a
    }
}
