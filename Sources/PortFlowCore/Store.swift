import Darwin
import Foundation

public struct Store: Sendable {
  public let directory: URL

  public init(directory: URL? = nil) {
    if let directory {
      self.directory = directory
    } else if let dir = ProcessInfo.processInfo.environment["PORTFLOW_HOME"], !dir.isEmpty {
      self.directory = URL(fileURLWithPath: dir, isDirectory: true)
    } else {
      self.directory = URL.applicationSupportDirectory.appending(
        path: "PortFlow", directoryHint: .isDirectory)
    }
  }

  public func list() throws -> [Tunnel] {
    let file = directory.appending(path: "tunnels.json")
    let data: Data
    do { data = try Data(contentsOf: file) } catch CocoaError.fileReadNoSuchFile { return [] }
    let tunnels = try JSONDecoder().decode([Tunnel].self, from: data)
    guard Set(tunnels.map(\.id)).count == tunnels.count,
      Set(tunnels.map(\.localPort)).count == tunnels.count
    else {
      throw ConfigError("invalid_store", "配置中的 ID 或本地端口重复。")
    }
    return tunnels
  }

  public func get(_ id: String) throws -> Tunnel {
    guard let item = try list().first(where: { $0.id == id }) else {
      throw ConfigError("not_found", "未找到隧道。")
    }
    return item
  }

  // Lock the directory, since an atomic replacement changes the file's inode.
  private func edit(dryRun: Bool, _ change: (inout [Tunnel]) throws -> Tunnel) throws -> Tunnel {
    if dryRun {
      var items = try list()
      return try change(&items)
    }
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard fd >= 0 else { throw ConfigError("store_error", "无法打开配置目录。") }
    defer { close(fd) }
    guard flock(fd, LOCK_EX) == 0 else { throw ConfigError("store_error", "无法锁定配置目录。") }
    let before = try list()
    var items = before
    let item = try change(&items)
    if before != items {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      try encoder.encode(items).write(
        to: directory.appending(path: "tunnels.json"), options: .atomic)
    }
    return item
  }

  public enum Expectation {
    case any
    case matching(Tunnel?)
  }

  @discardableResult
  public func apply(_ item: Tunnel, dryRun: Bool = false, expecting: Expectation = .any) throws
    -> Tunnel
  {
    try edit(dryRun: dryRun) { items in
      if case .matching(let previous) = expecting,
        items.first(where: { $0.id == item.id }) != previous
      {
        throw ConfigError("conflict", "配置已被其他程序修改，请重新打开编辑器。")
      }
      if let other = items.first(where: { $0.localPort == item.localPort && $0.id != item.id }) {
        throw ConfigError("port_conflict", "本地端口 \(item.localPort) 已分配给 \(other.id)。")
      }
      if let i = items.firstIndex(where: { $0.id == item.id }) {
        items[i] = item
      } else {
        items.append(item)
      }
      return item
    }
  }

  @discardableResult
  public func delete(_ id: String) throws -> Tunnel {
    try edit(dryRun: false) { items in
      guard let i = items.firstIndex(where: { $0.id == id }) else {
        throw ConfigError("not_found", "未找到隧道。")
      }
      return items.remove(at: i)
    }
  }
}
