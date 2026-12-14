import PortFlowCore
import SwiftUI
import UniformTypeIdentifiers

struct Draft: Identifiable {
  enum Auth: String, CaseIterable {
    case automatic = "系统 SSH 配置"
    case file = "指定私钥"
    case password = "密码（钥匙串）"
  }
  let original: Tunnel?
  let id = UUID()
  var key, name, host, user, sshPort, local, remoteHost, remotePort, identity: String
  var auth: Auth
  var password = ""
  var reconnect, launch: Bool
  init(_ t: Tunnel? = nil) {
    original = t
    key = t?.id ?? ""
    name = t?.name ?? ""
    host = t?.sshHost ?? ""
    user = t?.user ?? NSUserName()
    sshPort = String(t?.sshPort ?? 22)
    local = t.map { String($0.localPort) } ?? ""
    remoteHost = t?.remoteHost ?? "127.0.0.1"
    remotePort = t.map { String($0.remotePort) } ?? ""
    identity = t?.identityFile ?? ""
    auth = t?.passwordAuth == true ? .password : t?.identityFile == nil ? .automatic : .file
    reconnect = t?.autoReconnect ?? true
    launch = t?.connectOnLaunch ?? false
  }
  var passwordRequired: Bool {
    original?.passwordAuth != true || original?.user != user || original?.sshHost != host
      || original?.sshPort != Int(sshPort)
  }
  func config() throws -> Tunnel {
    guard !name.isEmpty, !host.isEmpty, !user.isEmpty else {
      throw ConfigError("invalid", "请填写名称、SSH 主机和用户名。")
    }
    let id = key.isEmpty ? "tunnel-" + local : key
    var data: [String: Any] = [
      "id": id, "name": name, "sshHost": host, "user": user, "sshPort": Int(sshPort) ?? 0,
      "localPort": Int(local) ?? 0, "remoteHost": remoteHost,
      "remotePort": Int(remotePort.isEmpty ? local : remotePort) ?? 0,
      "autoReconnect": reconnect, "connectOnLaunch": launch,
    ]
    if auth == .password { data["passwordAuth"] = true }
    if auth == .file { data["identityFile"] = identity }
    return try JSONDecoder().decode(Tunnel.self, from: JSONSerialization.data(withJSONObject: data))
  }
}
struct Editor: View {
  @ObservedObject var model: Model
  @State var draft: Draft
  @State private var problem = ""
  @State private var saving = false
  @State private var helpVisible = false
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(draft.original == nil ? "新建隧道" : "编辑隧道").font(.title2.bold())
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 11) {
        GridRow {
          Text("名称").gridColumnAlignment(.trailing)
          TextField("例如 Claude Code", text: $draft.name)
        }
        GridRow {
          Text("隧道 ID")
          TextField("默认 tunnel-本地端口", text: $draft.key).disabled(draft.original != nil)
        }
        Divider()
        GridRow {
          Text("SSH 主机")
          HStack {
            TextField("主机名或 IP 地址", text: $draft.host)
            Text("端口")
            TextField("22", text: $draft.sshPort).frame(width: 72)
          }
        }
        GridRow {
          Text("用户名")
          TextField("用户名", text: $draft.user)
        }
        GridRow {
          Text("认证方式")
          Picker("认证方式", selection: $draft.auth) {
            ForEach(Draft.Auth.allCases, id: \.self) { Text($0.rawValue) }
          }.labelsHidden()
        }
        if draft.auth == .file {
          GridRow {
            Text("私钥文件")
            HStack {
              TextField("~/.ssh/id_ed25519", text: $draft.identity)
              Button("选择…") {
                let panel = NSOpenPanel()
                panel.showsHiddenFiles = true
                panel.directoryURL = URL.homeDirectory.appending(path: ".ssh")
                if panel.runModal() == .OK, let url = panel.url { draft.identity = url.path }
              }
            }
          }
        }
        if draft.auth == .password {
          GridRow {
            Text("密码")
            SecureField(draft.passwordRequired ? "保存在 macOS 钥匙串" : "留空保留原密码", text: $draft.password)
          }
        }
        Divider()
        GridRow {
          Text("本地监听")
          HStack {
            Text("127.0.0.1").monospaced().foregroundStyle(.secondary)
            Spacer()
            Text("端口")
            TextField("8317", text: $draft.local).frame(width: 72)
          }
        }
        GridRow {
          Text("远程目标")
          HStack {
            TextField("127.0.0.1", text: $draft.remoteHost)
            Text("端口")
            TextField(draft.local.isEmpty ? "同本地" : draft.local, text: $draft.remotePort).frame(
              width: 72)
          }
        }
        GridRow {
          Text("")
          HStack(spacing: 20) {
            Toggle("断线自动重连", isOn: $draft.reconnect)
            Toggle("启动时连接", isOn: $draft.launch)
          }
        }
      }.textFieldStyle(.roundedBorder).controlSize(.large)
      if !problem.isEmpty {
        Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Button {
          helpVisible.toggle()
        } label: {
          Image(systemName: "questionmark.circle").font(.system(size: 16))
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .help("查看监听范围和主机密钥说明").accessibilityLabel("连接说明")
        .popover(isPresented: $helpVisible) {
          VStack(alignment: .leading, spacing: 8) {
            Text("连接说明").font(.headline)
            Text("本地端口仅供这台 Mac 访问。首次连接会记录服务器的主机密钥，之后密钥变化时会拒绝连接。")
              .fixedSize(horizontal: false, vertical: true)
          }.frame(width: 240).padding(16)
        }
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(draft.original.map { model.state($0).active } == true ? "保存并重连" : "保存") {
          saving = true
          Task {
            defer { saving = false }
            do {
              try await model.persist(draft)
              dismiss()
            } catch { problem = error.localizedDescription }
          }
        }.keyboardShortcut(.defaultAction)
      }.controlSize(.large).disabled(saving)
    }.padding(24).frame(width: 485).interactiveDismissDisabled(saving)
  }
}
