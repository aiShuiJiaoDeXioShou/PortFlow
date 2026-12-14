import PortFlowCore
import ServiceManagement
import SwiftUI

struct CopyAction: View {
  let title: String
  let value: () -> String
  @State private var lastCopy: Date?
  private var copied: Bool { lastCopy != nil }

  var body: some View {
    Button {
      copyText(value())
      lastCopy = Date()
    } label: {
      Label(copied ? "已复制" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
    }
    .task(id: lastCopy) {
      guard copied else { return }
      try? await Task.sleep(for: .seconds(1.5))
      if !Task.isCancelled { lastCopy = nil }
    }
  }
}

// The menu bar remains available when the app has no regular window or Dock icon.
@MainActor enum PreferencesWindow {
  private static let window: NSWindow = {
    let controller = NSHostingController(rootView: Preferences())
    controller.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
    let window = NSWindow(contentViewController: controller)
    window.title = "PortFlow 设置"
    window.styleMask = [.titled, .closable]
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.center()
    return window
  }()

  static func show() {
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
  }
}

struct Preferences: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var status = SMAppService.mainApp.status
  @State private var error: String?

  var body: some View {
    Form {
      Section("通用") {
        Toggle(
          isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: setLogin)
        ) {
          Label("登录时打开 PortFlow", systemImage: "power")
        }
        .toggleStyle(.switch)
        if status == .requiresApproval {
          LabeledContent("需要允许登录项") {
            Button("打开系统设置") { SMAppService.openSystemSettingsLoginItems() }
          }
        }
      }
      Section("命令行与数据") {
        location("命令行工具", icon: "terminal", url: Command.tool) {
          CopyAction(title: "复制路径") { Command.tool.path }
        }
        location("配置目录", icon: "folder", url: Store().directory) {
          Button("在访达中打开", action: openDirectory)
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 494, height: status == .requiresApproval ? 336 : 292)
    .onAppear { status = SMAppService.mainApp.status }
    .onChange(of: scenePhase) {
      if scenePhase == .active { status = SMAppService.mainApp.status }
    }
    .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("好") { error = nil }
    } message: {
      Text(error ?? "")
    }
  }

  private func location(
    _ name: String, icon: String, url: URL, @ViewBuilder action: () -> some View
  ) -> some View {
    HStack(spacing: 10) {
      Image(systemName: icon).foregroundStyle(.secondary).frame(width: 19)
      VStack(alignment: .leading, spacing: 4) {
        Text(name)
        Text(verbatim: (url.path as NSString).abbreviatingWithTildeInPath)
          .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
          .lineLimit(1).truncationMode(.middle).help(url.path).textSelection(.enabled)
      }
      Spacer(minLength: 0)
      action().fixedSize()
    }.padding(.vertical, 4)
  }

  private func setLogin(_ enabled: Bool) {
    defer { status = SMAppService.mainApp.status }
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch { self.error = error.localizedDescription }
  }

  private func openDirectory() {
    let url = Store().directory
    do {
      try FileManager.default.createDirectory(
        at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      if !NSWorkspace.shared.open(url) { error = "无法打开配置目录。" }
    } catch { self.error = error.localizedDescription }
  }
}
