import PortFlowCore
import ServiceManagement
import SwiftUI

struct Badge: View {
  let tunnel: Tunnel
  var body: some View {
    Image(systemName: tunnel.icon.0).font(.system(size: 17, weight: .medium)).foregroundStyle(
      .white
    )
    .frame(width: 33, height: 33).background(tunnel.icon.1.gradient, in: rect(9))
  }
}
struct SideItem: View {
  let t: Tunnel
  let status: TunnelStatus
  var body: some View {
    HStack(spacing: 10) {
      Badge(tunnel: t)
      VStack(alignment: .leading, spacing: 3) {
        Text(t.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
        Text("本地端口 " + String(t.localPort)).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      Spacer(minLength: 2)
      if status.state == "failed" {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(
          status.message)
      } else {
        Circle().fill(status.state == "stopped" ? Color(rgb: 0xb1b5bf) : status.color).frame(
          width: 8, height: 8
        ).help(status.title)
      }
    }.contentShape(Rectangle())
  }
}

struct Sidebar: View {
  @ObservedObject var model: Model
  var results: [Tunnel] {
    model.tunnels.filter { t in
      model.query.isEmpty
        || [t.name, t.id, t.sshHost, String(t.localPort), t.remoteHost].joined(separator: " ")
          .localizedCaseInsensitiveContains(model.query)
    }
  }
  var body: some View {
    List(selection: $model.selection) {
      Section("我的隧道") {
        ForEach(results) { t in
          SideItem(t: t, status: model.state(t))
            .padding(.vertical, 5)
            .tag(t.id)
            .contextMenu {
              Button(model.state(t).active ? "断开连接" : "连接") { model.toggle(t) }
              Button("重新连接") { model.command("restart", t) }
              Button("编辑…") { model.editor = Draft(t) }
              Button("复制配置 JSON") { copyConfig(t) }
              Divider()
              Button("删除…", role: .destructive) { model.deleteTarget = t }
            }
        }
      }
    }
    .listStyle(.sidebar)
    .searchable(text: $model.query, placement: .sidebar, prompt: "搜索隧道")
    .overlay {
      if results.isEmpty {
        Text(model.query.isEmpty ? "暂无隧道" : "没有匹配的隧道").foregroundStyle(.secondary)
      }
    }
    .safeAreaInset(edge: .bottom) {
      HStack {
        Button("新建隧道", systemImage: "plus") { model.editor = Draft() }
        Spacer()
        SettingsLink { Label("设置", systemImage: "gearshape") }.labelStyle(.iconOnly).help("设置")
      }
      .buttonStyle(.borderless).padding(.horizontal, 16).padding(.vertical, 12)
    }
    .navigationSplitViewColumnWidth(min: 195, ideal: 230, max: 360)
  }
}
struct Workspace: View {
  @ObservedObject var model: Model
  @AppStorage("sidebarVisible") private var sidebarVisible = true
  private var columns: Binding<NavigationSplitViewVisibility> {
    Binding(
      get: { sidebarVisible ? .all : .detailOnly },
      set: { sidebarVisible = $0 != .detailOnly })
  }
  var body: some View {
    NavigationSplitView(columnVisibility: columns) {
      Sidebar(model: model)
    } detail: {
      if let item = model.chosen {
        TunnelDetail(model: model, t: item).id(item.id)
      } else {
        ContentUnavailableView {
          Label("新建 SSH 隧道", systemImage: "arrow.left.arrow.right.circle")
        } description: {
          Text("把远程服务转发到本机端口。")
        } actions: {
          Button("新建隧道…") { model.editor = Draft() }.buttonStyle(.borderedProminent)
        }
        .navigationTitle("PortFlow")
      }
    }
    .frame(minWidth: 720, minHeight: 425)
    .onChange(of: model.selection) { model.showLogs = false }
    .sheet(item: $model.editor) { draft in Editor(model: model, draft: draft) }
    .sheet(isPresented: $model.cliSheet) { if let item = model.chosen { CommandSheet(t: item) } }
    .alert(
      "删除隧道？",
      isPresented: Binding(
        get: { model.deleteTarget != nil }, set: { if !$0 { model.deleteTarget = nil } }),
      presenting: model.deleteTarget
    ) { t in
      Button("取消", role: .cancel) {}
      Button("删除", role: .destructive) { model.command("delete", t) }
    } message: { t in
      Text("将停止“\(t.name)”的连接并删除配置及关联的密码。")
    }
    .alert(
      "操作失败", isPresented: Binding(get: { model.error != nil }, set: { _ in model.error = nil })
    ) {
      Button("好") { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
  }
}
// MenuBarExtra's window style leaves pointer feedback to its content.
private struct MenuHighlight: ViewModifier {
  var action = false
  @Environment(\.isEnabled) private var enabled
  @State private var hovering = false

  func body(content: Content) -> some View {
    let highlighted = hovering && enabled
    content
      .foregroundStyle(
        action && highlighted ? Color(nsColor: .selectedMenuItemTextColor) : .primary
      )
      .background {
        if highlighted {
          if action {
            rect(7).fill(Color(nsColor: .selectedContentBackgroundColor))
          } else {
            rect(9).fill(.primary.opacity(0.1))
          }
        }
      }
      .contentShape(Rectangle())
      .onHover { hovering = $0 }
      .onDisappear { hovering = false }
  }
}

extension View {
  fileprivate func menuActionLabel() -> some View {
    frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
      .padding(.horizontal, 9)
      .modifier(MenuHighlight(action: true))
  }
}

struct Quick: View {
  @ObservedObject var model: Model
  @Environment(\.openWindow) var open
  @Environment(\.dismiss) var dismiss
  func activate(_ item: Tunnel? = nil) {
    if let item { model.selection = item.id }
    dismiss()
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    NSApp.activate(ignoringOtherApps: true)
    open(id: "main")
  }
  var body: some View {
    VStack(spacing: 2) {
      HStack {
        Text("PortFlow").font(.title3.bold())
        Spacer()
        Text("\(model.connected) 个已连接").foregroundStyle(.secondary)
      }.padding(.horizontal, 9).padding(.vertical, 7)
      Divider().padding(.horizontal, 9).padding(.vertical, 3)
      if model.tunnels.isEmpty {
        Button {
          activate()
          model.editor = Draft()
        } label: {
          Label("新建隧道…", systemImage: "plus").menuActionLabel()
        }
      } else {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(model.tunnels) { t in
              HStack(spacing: 2) {
                Button {
                  activate(t)
                } label: {
                  SideItem(t: t, status: model.state(t))
                    .padding(.horizontal, 9).frame(height: 47)
                    .modifier(MenuHighlight())
                }
                Button {
                  model.command("restart", t)
                } label: {
                  Image(systemName: "arrow.clockwise")
                    .frame(width: 28, height: 28)
                    .modifier(MenuHighlight())
                }.disabled(model.busy.contains(t.id)).help("重新连接").accessibilityLabel("重新连接")
                Toggle(
                  t.name,
                  isOn: Binding(get: { model.state(t).active }, set: { _ in model.toggle(t) })
                )
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
                .padding(5).modifier(MenuHighlight())
                .disabled(model.busy.contains(t.id))
                .help(model.state(t).active ? "断开连接" : "连接")
                .padding(.trailing, 4)
              }.frame(height: 51)
            }
          }
        }.frame(height: min(357, CGFloat(model.tunnels.count) * 51))
      }
      Divider().padding(.horizontal, 9).padding(.vertical, 3)
      Button {
        activate()
      } label: {
        Label("打开主窗口", systemImage: "macwindow").menuActionLabel()
      }
      SettingsLink {
        Label("设置…", systemImage: "gearshape").menuActionLabel()
      }
      Divider().padding(.horizontal, 9).padding(.vertical, 3)
      Button {
        NSApp.terminate(nil)
      } label: {
        Text("退出 PortFlow").menuActionLabel()
      }
    }.buttonStyle(.plain).padding(6).frame(width: 313)
  }
}
struct Preferences: View {
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var info = ""
  var body: some View {
    Form {
      Section {
        Toggle(
          "登录时打开 PortFlow",
          isOn: Binding(
            get: { login },
            set: { value in
              do {
                if value {
                  try SMAppService.mainApp.register()
                } else {
                  try SMAppService.mainApp.unregister()
                }
                login = SMAppService.mainApp.status == .enabled
                info =
                  SMAppService.mainApp.status == .requiresApproval ? "请在系统设置的登录项中允许 PortFlow。" : ""
              } catch { info = error.localizedDescription }
            }))
        if !info.isEmpty { Text(info).foregroundStyle(.secondary) }
        Text("关闭窗口后仍可在菜单栏管理连接。退出应用会保留后台隧道，需单独断开。").foregroundStyle(.secondary)
      }
      Section("命令行") {
        LabeledContent("程序位置") { Text(Command.tool.path).lineLimit(2).textSelection(.enabled) }
        Button("复制命令行路径") { copyText(Command.tool.path) }
        Button("打开配置目录") {
          let url = Store().directory
          try? FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
          NSWorkspace.shared.open(url)
        }
      }
    }.formStyle(.grouped).frame(width: 440, height: 310)
  }
}
@main struct PortFlowApp: App {
  @StateObject private var model = Model()
  var body: some Scene {
    Window("PortFlow", id: "main") {
      Workspace(model: model)
        .onAppear {
          if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }.windowToolbarStyle(.unified).defaultSize(width: 810, height: 475)
      .commands {
        SidebarCommands()
        CommandGroup(after: .newItem) {
          Button("新建隧道…") { model.editor = Draft() }.keyboardShortcut("n")
          Button("编辑当前隧道…") { if let t = model.chosen { model.editor = Draft(t) } }
            .keyboardShortcut("e").disabled(model.chosen == nil)
          Button("命令行配置…") { model.cliSheet = true }.disabled(model.chosen == nil)
        }
      }
    MenuBarExtra {
      Quick(model: model)
    } label: {
      Image(
        systemName: model.states.values.contains { $0.state == "failed" }
          ? "exclamationmark.icloud" : "point.3.connected.trianglepath.dotted")
    }.menuBarExtraStyle(.window)
    Settings { Preferences() }
  }
}
