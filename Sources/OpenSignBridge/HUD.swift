import AppKit
import OSBCore
import SwiftUI

/// A floating pill under the menu bar that never takes focus from the app you're driving, so the
/// text field you're aiming at stays focused while you confirm.
final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class HUDController {
    private let panel: HUDPanel

    init(model: AppModel) {
        panel = HUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 150),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: HUDView().environmentObject(model))
        host.sizingOptions = []
        panel.contentView = host
    }

    func show() {
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - panel.frame.height - 8))
        }
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

struct HUDView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack {
            VStack(alignment: .leading, spacing: 8) {
                statusRow
                if let p = model.pending { pendingRow(p) }
                if let note = model.note { noteRow(note) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: 520, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(model.stopProgress > 0 ? Color.red.opacity(0.4 + 0.6 * model.stopProgress) : .clear, lineWidth: 3)
            )
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            .animation(.easeOut(duration: 0.15), value: model.pending)
            Spacer(minLength: 0)
        }
        .frame(width: 560, height: 150, alignment: .top)
    }

    private var statusRow: some View {
        HStack(spacing: 10) {
            Circle().fill(phaseColor).frame(width: 10, height: 10)
            Text(model.phase.rawValue).font(.system(size: 13, weight: .semibold))
            if model.phase == .recording, let label = model.recordingLabel {
                Text(label).font(.system(size: 13, weight: .bold, design: .monospaced))
            }
            Spacer()
            if model.stopProgress > 0 {
                ZStack {
                    Circle().stroke(Color.red.opacity(0.2), lineWidth: 3)
                    Circle().trim(from: 0, to: model.stopProgress).stroke(Color.red, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
                Text("STOP").font(.system(size: 11, weight: .heavy)).foregroundStyle(.red)
            }
            HandsBadge(count: model.lastFrame?.hands.count ?? 0)
            Label(model.target.name, systemImage: model.target.dryRun ? "eye" : "arrow.up.right")
                .font(.system(size: 11, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.teal.opacity(0.13), in: Capsule())
        }
    }

    private func pendingRow(_ p: PendingUtterance) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.label).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(p.text).font(.system(size: 17, weight: .medium)).lineLimit(3)
            }
            if !p.signs.isEmpty {
                HStack(spacing: 6) {
                    if model.isRewriting {
                        ProgressView().controlSize(.mini)
                        Text("Rewriting in English…")
                    } else if p.rewritten {
                        Image(systemName: "sparkles")
                        Text("Rewritten on this Mac. Check it before sending.")
                    } else {
                        Text("Word by word.")
                    }
                    Text("Keep signing to add words · DELETE-LAST removes one")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if let deadline = p.deadline {
                TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                    let total = max(0.001, deadline - p.createdAt)
                    let left = max(0, deadline - ProcessInfo.processInfo.systemUptime)
                    ProgressView(value: left, total: total).tint(.orange)
                }
            }
            HStack(spacing: 8) {
                Button { model.confirm() } label: { Label("Send", systemImage: "paperplane.fill") }
                    .buttonStyle(.borderedProminent)
                Text(HotKeyCenter.confirm.display + " or sign CONFIRM").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(role: .cancel) { model.cancel() } label: { Label("Cancel", systemImage: "xmark") }
                Text(HotKeyCenter.cancel.display).font(.caption).foregroundStyle(.secondary)
            }
            .controlSize(.small)
        }
    }

    private func noteRow(_ note: AppModel.Note) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon(note.kind)).foregroundStyle(color(note.kind))
            Text(note.text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var phaseColor: Color {
        switch model.phase {
        case .off: .gray
        case .watching: .green
        case .signing: .blue
        case .recording: .purple
        case .pending: .orange
        }
    }

    private func icon(_ k: AppModel.Note.Kind) -> String {
        switch k {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }

    private func color(_ k: AppModel.Note.Kind) -> Color {
        switch k {
        case .info: .secondary
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
    }
}

struct HandsBadge: View {
    let count: Int
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: count > 0 ? "hand.raised.fill" : "hand.raised.slash")
            if count > 1 { Text("×\(count)").font(.system(size: 10, weight: .semibold)) }
        }
        .foregroundStyle(count > 0 ? .primary : .secondary)
        .font(.system(size: 12))
    }
}
