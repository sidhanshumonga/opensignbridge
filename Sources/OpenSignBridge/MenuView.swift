import AppKit
import OSBCore
import SwiftUI

struct MenuView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("OpenSignBridge").font(.headline)
                Spacer()
                Toggle("", isOn: Binding(get: { model.isActive }, set: { model.setActive($0) }))
                    .toggleStyle(.switch).labelsHidden()
            }

            permissions

            Divider()

            Picker("Send to", selection: $model.targetID) {
                ForEach(model.targets) { Text($0.name).tag($0.id) }
            }
            if let notes = model.target.notes {
                Text(notes).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Picker("Segmentation", selection: $model.mode) {
                Text("Hands in zone").tag(SegmentationMode.presence)
                Text("Push-to-sign (\(HotKeyCenter.pushToSign.display))").tag(SegmentationMode.explicit)
            }

            Picker("Each sign", selection: $model.compose) {
                Text("Is a whole message").tag(ComposeMode.single)
                Text("Adds a word (sign CONFIRM to send)").tag(ComposeMode.sentence)
            }
            if model.compose == .sentence {
                Toggle("Rewrite into natural English (on this Mac)", isOn: $model.rewriteSentences)
                if model.rewriteSentences, let why = OnDeviceGlossRewriter.unavailableReason {
                    Text("Word-by-word for now: \(why)").font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Toggle("Auto-send after a countdown", isOn: $model.autoSend)
            if model.autoSend {
                Stepper(value: $model.autoSendDelay, in: SendPolicy.minimumAutoDelay...10, step: 0.5) {
                    Text("Countdown: \(model.autoSendDelay, specifier: "%.1f") s")
                }
            }

            HStack {
                Text("Signing zone starts at")
                Slider(value: $model.zoneMinY, in: 0...0.6)
                Text("\(Int(model.zoneMinY * 100))%").monospacedDigit().frame(width: 36, alignment: .trailing)
            }
            .font(.callout)

            Button {
                openWindow(id: "vocabulary")
                NSApp.activate()
            } label: {
                Label("Vocabulary & recording…", systemImage: "hand.wave")
            }

            Button { model.toggleSessionCapture() } label: {
                Label(model.isCapturingSession ? "Stop capture and save" : "Capture debug session",
                      systemImage: model.isCapturingSession ? "stop.circle.fill" : "record.circle")
            }
            .help("Saves hand landmarks + your inputs (no video) so a bug can be replayed with osb-replay.")

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                shortcut(HotKeyCenter.stop.display, "Emergency stop (or both open hands up, hold still)")
                shortcut(HotKeyCenter.confirm.display, "Send pending message")
                shortcut(HotKeyCenter.cancel.display, "Cancel pending message")
                shortcut(HotKeyCenter.pushToSign.display, "Start / end a sign (push-to-sign)")
            }
            .font(.caption)

            if !model.log.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(model.log.prefix(5)) { n in
                        Text(n.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }

            Divider()

            HStack {
                Button("Open config folder") { NSWorkspace.shared.open(OSBPaths.supportDirectory) }
                Button("Reload targets") { model.reloadTargets() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 380)
        .onAppear { model.refreshPermissions() }
    }

    @ViewBuilder private var permissions: some View {
        if model.cameraStatus == .denied || model.cameraStatus == .restricted {
            permissionRow("Camera access is off", "Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
            }
        }
        if !model.accessibilityTrusted {
            permissionRow("Accessibility is needed to type into other apps", "Grant…") {
                model.requestAccessibility()
            }
        }
    }

    private func permissionRow(_ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).font(.caption)
            Spacer()
            Button(button, action: action).controlSize(.small)
        }
    }

    private func shortcut(_ keys: String, _ what: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(keys).font(.system(.caption, design: .monospaced)).frame(width: 86, alignment: .leading)
            Text(what).foregroundStyle(.secondary)
        }
    }
}
