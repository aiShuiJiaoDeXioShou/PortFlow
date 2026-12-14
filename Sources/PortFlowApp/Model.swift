import PortFlowCore
import SwiftUI

extension Tunnel {
  var destination: String { "\(user)@\(sshHost):\(sshPort)" }
  var icon: (String, Color) {
    let n = name.lowercased()
    if n.contains("claude") || n.contains("cli") { return ("terminal.fill", .orange) }
    if [3306, 5432, 27017, 6379].contains(remotePort) { return ("cylinder.split.1x2.fill", .blue) }
    if [80, 443, 8080, 3000].contains(remotePort) { return ("globe", .purple) }
    return ("arrow.left.arrow.right", .indigo)
  }
  func replacing(_ changes: [String: Any]) throws -> Tunnel {
    var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as! [String: Any]
    raw.merge(changes) { _, v in v }
    return try JSONDecoder().decode(Tunnel.self, from: JSONSerialization.data(withJSONObject: raw))
  }
}
extension TunnelStatus {
  var color: Color {
    switch state {
    case "connected": return .green
    case "connecting", "retrying": return .orange
    case "failed": return .red
    default: return .secondary
    }
  }
  var title: String {
    [
      "connected": "已连接", "connecting": "正在连接", "retrying": "等待重试", "failed": "连接失败",
      "stopping": "正在断开",
    ][state] ?? "未连接"
  }
}
func copyText(_ text: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(text, forType: .string)
}

enum Command {
  static let tool = Bundle.main.executableURL!.deletingLastPathComponent().appending(
    path: "portflow")
  static func run(_ args: [String], input: Data? = nil) async throws {
    try await Task.detached {
      let process = Process()
      process.executableURL = tool
      process.arguments = args
      process.standardOutput = FileHandle.nullDevice
      let errors = Pipe()
      process.standardError = errors
      let pipe = Pipe()
      process.standardInput = pipe
      try process.run()
      if let input { try pipe.fileHandleForWriting.write(contentsOf: input) }
      try pipe.fileHandleForWriting.close()
      let error = errors.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      if process.terminationStatus != 0 {
        throw (try? JSONDecoder().decode(ConfigError.self, from: error))
          ?? ConfigError("cli", "无法完成操作，请查看连接日志。")
      }
    }.value
  }
}

@MainActor final class Model: ObservableObject {
  let store = Store()
  @Published var tunnels: [Tunnel] = []
  @Published var states: [String: TunnelStatus] = [:]
  @Published var selection: String?
  @Published var error: String?
  @Published var busy = Set<String>()
  @Published var editor: Draft?
  @Published var deleteTarget: Tunnel?
  @Published var cliSheet = false
  private var logLines: [String] = []
  @Published private(set) var events: [ConnectionEvent] = []
  @Published var showLogs = false
  @Published var query = ""
  var chosen: Tunnel? { tunnels.first { $0.id == selection } }
  var connected: Int { states.values.filter { $0.state == "connected" }.count }
  private var lastFailure: String?
  func state(_ t: Tunnel) -> TunnelStatus { states[t.id] ?? TunnelStatus(t.id) }
  init() {
    reload()
    for t in tunnels where t.connectOnLaunch && !state(t).active { command("start", t) }
    Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard let self else { return }
        self.reload()
      }
    }
  }
  func reload() {
    do {
      let items = try store.list()
      if items != tunnels { tunnels = items }
      if chosen == nil && selection != items.first?.id { selection = items.first?.id }
      var current = [String: TunnelStatus]()
      for t in items { current[t.id] = try Runtime(store, t.id).status() }
      if current != states { states = current }
      let lines = try showLogs ? chosen.map { try Runtime(store, $0.id).logs() } ?? [] : []
      if lines != logLines {
        logLines = lines
        events = lines.reversed().map(ConnectionEvent.init)
      }
      lastFailure = nil
    } catch {
      if lastFailure != error.localizedDescription {
        lastFailure = error.localizedDescription
        self.error = "无法加载配置。" + error.localizedDescription
      }
    }
  }
  func command(_ action: String, _ t: Tunnel) {
    guard busy.insert(t.id).inserted else { return }
    Task {
      defer {
        busy.remove(t.id)
        reload()
      }
      do { try await Command.run([action, t.id]) } catch {
        if (error as? ConfigError)?.code != "connection_failed" {
          self.error = error.localizedDescription
        }
      }
    }
  }
  func toggle(_ t: Tunnel) { command(state(t).active ? "stop" : "start", t) }
  func update(_ item: Tunnel, key: String, value: Bool) {
    do {
      let latest = try store.get(item.id)
      try store.apply(latest.replacing([key: value]), expecting: .matching(latest))
      reload()
    } catch { self.error = error.localizedDescription }
  }
  func persist(_ draft: Draft) async throws {
    let item = try draft.config()
    let existing = try store.list().first { $0.id == item.id }
    guard existing == draft.original else {
      throw ConfigError("conflict", "此 ID 已存在或配置已被其他程序修改。请重新打开编辑器。")
    }
    let wasActive = state(item).active
    try store.apply(item, dryRun: true)
    if item.passwordAuth == true && draft.password.isEmpty && draft.passwordRequired {
      throw ConfigError("password", "请填写此账户的 SSH 密码。")
    }
    if !draft.password.isEmpty && item.passwordAuth == true {
      // Save via the same signed helper that OpenSSH later invokes.
      try await Command.run(
        ["password-store"],
        input: JSONEncoder().encode(SecretInput(tunnel: item, password: draft.password)))
    }
    try store.apply(item, expecting: .matching(draft.original))
    query = ""
    selection = item.id
    reload()
    if wasActive && item.passwordAuth == true && !draft.password.isEmpty {
      command("restart", item)
    }
  }
}
struct SecretInput: Encodable {
  let tunnel: Tunnel
  let password: String
}
