import Darwin
import Foundation

public struct TunnelStatus: Codable, Sendable, Equatable, Identifiable {
  public let id: String
  public var state: String
  public var since: Date?
  public var message: String
  public var setupMS: Int?
  public var active: Bool { ["connecting", "connected", "retrying", "stopping"].contains(state) }
  public init(_ id: String, _ state: String = "stopped", _ message: String = "") {
    self.id = id
    self.state = state
    self.message = message
    since = Date()
  }
}

public func jsonEncoder() -> JSONEncoder {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  encoder.dateEncodingStrategy = .iso8601
  return encoder
}

public struct Runtime: Sendable {
  public let store: Store
  public let id: String
  public let dir: URL
  public init(_ store: Store, _ id: String) throws {
    guard id.range(of: Tunnel.idPattern, options: .regularExpression) == id.startIndex..<id.endIndex
    else {
      throw ConfigError("invalid_field", "无效的隧道 ID。")
    }
    self.store = store
    self.id = id
    dir = store.directory.appending(path: "runtime").appending(
      path: id, directoryHint: .isDirectory)
  }
  public func path(_ name: String) -> URL { dir.appending(path: name) }
  public func exists(_ name: String) -> Bool {
    FileManager.default.fileExists(atPath: path(name).path)
  }
  public func prepare() throws {
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  }
  public func lock(_ name: String, wait: Bool) throws -> Int32 {
    let fd = open(path(name).path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw ConfigError("store_error", "打开锁文件失败。") }
    if flock(fd, LOCK_EX | (wait ? 0 : LOCK_NB)) != 0 {
      close(fd)
      throw ConfigError("busy", "隧道正在运行。")
    }
    return fd
  }
  public var running: Bool {
    let fd = open(path("worker.lock").path, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    return flock(fd, LOCK_SH | LOCK_NB) != 0
  }
  public func status() -> TunnelStatus {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let current = try? decoder.decode(
      TunnelStatus.self, from: Data(contentsOf: path("status.json")))
    if running { return current ?? TunnelStatus(id, "connecting") }
    if let current, current.state == "failed" || current.state == "stopped" { return current }
    if current != nil { return TunnelStatus(id, "failed", "管理进程已退出，请重新连接。") }
    var idle = TunnelStatus(id)
    idle.since = nil
    return idle
  }
  public func logs() -> [String] {
    guard let data = try? String(contentsOf: path("events.log"), encoding: .utf8) else { return [] }
    return data.split(separator: "\n").suffix(120).map(String.init)
  }
  public func report(_ status: TunnelStatus) throws {
    try jsonEncoder().encode(status).write(to: path("status.json"), options: .atomic)
    log(status.message.isEmpty ? status.state : status.message)
  }
  public func log(_ message: String) {
    let entry = Date().formatted(.iso8601) + "  " + String(message.prefix(600))
    let data = (Array(logs().suffix(119)) + [entry]).joined(separator: "\n") + "\n"
    try? Data(data.utf8).write(to: path("events.log"), options: .atomic)
  }
}

public func localPortAvailable(_ port: Int) -> Bool {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  guard fd >= 0 else { return false }
  defer { close(fd) }
  var addr = sockaddr_in()
  addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  addr.sin_family = sa_family_t(AF_INET)
  addr.sin_port = in_port_t(port).bigEndian
  addr.sin_addr.s_addr = inet_addr("127.0.0.1")
  var yes: Int32 = 1
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
  return withUnsafePointer(to: &addr) { ptr in
    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
    }
  }
}
