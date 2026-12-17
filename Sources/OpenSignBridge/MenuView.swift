import AppKit
import OSBCore
import SwiftUI

struct MenuView: View {
  @EnvironmentObject var model: AppModel
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "hand.raised.fill")
          .font(.title2).foregroundStyle(.yellow)
          .frame(width: 42, height: 42)
          .background(
            Color(red: 0.06, green: 0.16, blue: 0.26), in: RoundedRectangle(cornerRadius: 12)
          )
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text("OpenSignBridge").font(.system(size: 16, weight: .bold, design: .rounded))
          Label(
            model.isActive ? model.phase.rawValue : "Camera off",
            systemImage: model.isActive ? "video.fill" : "video.slash"
          )
          .font(.caption).foregroundStyle(model.isActive ? Color.green : Color.secondary)
        }
        Spacer()
        Button {
          model.emergencyStop()
        } label: {
          Label("Stop", systemImage: "stop.circle.fill")
        }
        .tint(.red).buttonStyle(.bordered).help(
          "Cancel local delivery and request a stop in the target")
        Toggle(
          "Enable signing", isOn: Binding(get: { model.isActive }, set: { model.setActive($0) })
        )
        .toggleStyle(.switch).labelsHidden()
      }
      .padding(16)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          permissions
          section("Destination", "arrow.up.right.square") {
            Picker("Send to", selection: $model.targetID) {
              ForEach(model.targets) { Text($0.name).tag($0.id) }
            }
            if let notes = model.target.notes {
              Text(notes).font(.caption).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
            }

            if model.target.dryRun {
              Label("Practice only. No text leaves the preview.", systemImage: "eye")
                .font(.callout).foregroundStyle(.secondary)
            }
          }
          Button {
            openWindow(id: "vocabulary")
            NSApp.activate()
          } label: {
            HStack {
              Label("Vocabulary & recording", systemImage: "hand.wave")
              Spacer()
              Text("\(model.vocabulary.entries.filter { !$0.samples.isEmpty }.count) recorded")
              Image(systemName: "chevron.right")
            }.padding(6)
          }.buttonStyle(.borderedProminent).tint(.teal)
          if model.vocabulary.language == SignLanguagePack.asl.id {
            section("ASL preview", "hand.raised") {
              Toggle("Use built-in signs", isOn: $model.useBuiltIns)
              if model.aslEnabled {
                if model.mode == .explicit {
                  Button("Use hands in zone for automatic capture") { model.mode = .presence }
                }
                Text(model.modelLabels.isEmpty ? "Loading sign model…" : model.modelLabels.joined(separator: "  ·  "))
                  .font(.caption).fixedSize(horizontal: false, vertical: true)
                Text("Keep your wrists in view. Sign once, then lower your hands. Review the preview. ⌃⌥Return sends and ⌃⌥Delete cancels.")
                  .font(.callout).fixedSize(horizontal: false, vertical: true)
              }
            }
          } else {
            Button("Add ASL signs without recording") { model.adopt(.asl); model.useBuiltIns = true }
          }
          if model.target.dryRun && !model.aslEnabled {
            practice
          }
          section("Signing", "hand.raised") {
            Picker("Capture", selection: $model.mode) {
              Text("Hands in zone").tag(SegmentationMode.presence)
              Text("Push-to-sign (\(HotKeyCenter.pushToSign.display))").tag(
                SegmentationMode.explicit)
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

            if model.aslEnabled {
              Label("Confirmation required for ASL preview", systemImage: "checkmark.shield")
            } else {
              Toggle("Auto-send after a countdown", isOn: $model.autoSend)
            }
            if model.autoSend && !model.aslEnabled {
              Stepper(value: $model.autoSendDelay, in: SendPolicy.minimumAutoDelay...10, step: 0.5)
              {
                Text("Countdown: \(model.autoSendDelay, specifier: "%.1f") s")
              }
            }

            HStack {
              Text("Signing zone starts at")
              Slider(value: $model.zoneMinY, in: 0...0.6)
              Text("\(Int(model.zoneMinY * 100))%").monospacedDigit().frame(
                width: 36, alignment: .trailing)
            }
            .font(.callout)

          }
          DisclosureGroup("Diagnostics") {
            Button {
              model.toggleSessionCapture()
            } label: {
              Label(
                model.isCapturingSession ? "Stop capture and save" : "Capture debug session",
                systemImage: model.isCapturingSession ? "stop.circle.fill" : "record.circle")
            }
            .help(
              "Saves hand landmarks + your inputs (no video) so a bug can be replayed with osb-replay."
            )

          }
          section("Keyboard shortcuts", "keyboard") {
            VStack(alignment: .leading, spacing: 5) {
              shortcut(
                HotKeyCenter.stop.display, "Emergency stop (or both open hands up, hold still)")
              shortcut(HotKeyCenter.confirm.display, "Send pending message")
              shortcut(HotKeyCenter.cancel.display, "Cancel pending message")
              shortcut(HotKeyCenter.pushToSign.display, "Start / end a sign (push-to-sign)")
            }
            .font(.caption)

          }
          if !model.log.isEmpty {
            Text("Recent activity").font(.headline)
            VStack(alignment: .leading, spacing: 3) {
              ForEach(model.log.prefix(5)) { n in
                Text(n.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
              }
            }
          }

        }.padding(16)
      }
      Divider()
      HStack {
        Button("Open config folder") { NSWorkspace.shared.open(OSBPaths.supportDirectory) }
        Button("Reload targets") { model.reloadTargets() }
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
      .controlSize(.small).padding(12)
    }
    .frame(width: 416, height: min(644, (NSScreen.main?.visibleFrame.height ?? 740) - 80))
    .onAppear { model.refreshPermissions() }
  }

  private var practice: some View {
    let entries = model.vocabulary.entries
    let command = entries.filter { !$0.isControl && !$0.prompt.isEmpty }
      .map { $0.samples.count }.max() ?? 0
    let confirm = entries.first { $0.label == VocabularyEntry.confirmLabel }?.samples.count ?? 0
    let cancel = entries.first { $0.label == VocabularyEntry.cancelLabel }?.samples.count ?? 0
    let count = [command, confirm, cancel].map { min(3, $0) }.reduce(0, +)
    return section("Practice in dry run", "hand.raised") {
      ProgressView(value: Double(count), total: 9)
        .accessibilityLabel("Practice recordings").accessibilityValue("\(count) of 9")
      Text("Command \(min(3,command))/3  ·  CONFIRM \(min(3,confirm))/3  ·  CANCEL \(min(3,cancel))/3")
        .font(.caption.monospacedDigit())
      Text(count < 9
        ? "In Vocabulary, record one command and both controls three times each. You can also confirm or cancel by keyboard."
        : "Try the command twice. Cancel the first preview, then confirm the second. Check vocabulary for similar signs.")
        .font(.callout).fixedSize(horizontal: false, vertical: true)
      if model.autoSend {
        Button("Disable countdown for practice") { model.autoSend = false }
      }
      if let r = model.lastRecognition {
        Text(r.accepted ? "Last match · \(r.label)" : "No match. Try again with your hands in view.")
          .font(.caption.bold())
      }
    }
  }

  private func section<Content: View>(
    _ title: String, _ symbol: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: symbol).font(.headline).accessibilityAddTraits(.isHeader)
      content()
    }
    .padding(13).frame(maxWidth: .infinity, alignment: .leading)
    .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
  }

  @ViewBuilder private var permissions: some View {
    if model.cameraStatus == .denied || model.cameraStatus == .restricted {
      permissionRow("Camera access is off", "Open Settings") {
        NSWorkspace.shared.open(
          URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
      }
    }
    if !model.accessibilityTrusted {
      permissionRow("Accessibility is needed to type into other apps", "Grant…") {
        model.requestAccessibility()
      }
    }
  }

  private func permissionRow(_ text: String, _ button: String, action: @escaping () -> Void)
    -> some View
  {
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
