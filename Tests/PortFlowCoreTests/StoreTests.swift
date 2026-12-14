import Foundation
import PortFlowCore
import Testing

private func withStore(_ test: (Store) throws -> Void) rethrows {
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  try test(Store(directory: dir))
}

private func tunnel(_ extra: [String: Any] = [:]) throws -> Tunnel {
  var data: [String: Any] = [
    "id": "demo", "name": "测试", "sshHost": "demo.example", "user": "demo",
    "localPort": 8080, "remotePort": 80,
  ]
  data.merge(extra) { _, new in new }
  return try JSONDecoder().decode(Tunnel.self, from: JSONSerialization.data(withJSONObject: data))
}

@Test func defaultsAndDryRun() throws {
  try withStore { store in
    let config = try tunnel()
    #expect(config.sshPort == 22)
    #expect(config.remoteHost == "127.0.0.1")
    #expect(config.autoReconnect && !config.connectOnLaunch)
    try store.apply(config, dryRun: true)
    #expect(try store.list().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: store.directory.path))
  }
}

@Test func rejectsInvalidInput() throws {
  let inputs: [[String: Any]] = [
    ["password": "example"], ["localPort": 0], ["remotePort": 65536], ["sshPort": -1],
    ["user": "-o"], ["id": "../foo"], ["identityFile": "secret"], ["remoteHost": "other\n"],
    ["sshHost": "-F bad"], ["name": " "], ["autoReconnect": "false"], ["sshPort": NSNull()],
  ]
  for input in inputs { #expect(throws: (any Error).self) { try tunnel(input) } }
}

@Test func createUpdateDelete() throws {
  try withStore { store in
    let config = try tunnel()
    try store.apply(config)
    try store.apply(config)
    let modified = try tunnel(["localPort": 8022, "identityFile": "~/.ssh/id_ed25519"])
    try store.apply(modified)
    #expect(try store.list() == [modified])
    #expect(try store.get(config.id) == modified)
    try store.delete(config.id)
    #expect(try store.list().isEmpty)
    #expect(throws: ConfigError.self) { try store.delete(config.id) }
  }
}

@Test func detectsCollisionBeforeWrite() throws {
  try withStore { store in
    let config = try tunnel()
    try store.apply(config)
    let conflict = try tunnel(["id": "other"])
    for dryRun in [true, false] {
      #expect(throws: ConfigError.self) { try store.apply(conflict, dryRun: dryRun) }
    }
    #expect(try store.list() == [config])
  }
}

@Test func neverOverwritesUnreadableConfig() throws {
  try withStore { store in
    try store.apply(tunnel())
    let path = store.directory.appending(path: "tunnels.json")
    let invalid = Data("[".utf8)
    try invalid.write(to: path)
    #expect(throws: DecodingError.self) { try store.apply(tunnel()) }
    #expect(try Data(contentsOf: path) == invalid)
  }
}

@Test func concurrentWriters() async throws {
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  try await withThrowingTaskGroup(of: Void.self) { group in
    for i in 0..<12 {
      group.addTask {
        try Store(directory: dir).apply(tunnel(["id": "item-\(i)", "localPort": 8000 + i]))
      }
    }
    try await group.waitForAll()
  }
  #expect(try Store(directory: dir).list().count == 12)
}

@Test func staleEditorNeverOverwritesCLI() throws {
  try withStore { store in
    let original = try tunnel()
    try store.apply(original, expecting: .matching(nil))
    let cli = try tunnel(["localPort": 9090])
    try store.apply(cli)
    #expect(throws: ConfigError.self) { try store.apply(original, expecting: .matching(original)) }
    #expect(throws: ConfigError.self) { try store.apply(original, expecting: .matching(nil)) }
    #expect(try store.get(original.id) == cli)
  }
}
@Test func credentialsAreNotPartOfExports() throws {
  #expect(throws: ConfigError.self) {
    try tunnel(["identityFile": "~/.ssh/test", "passwordAuth": true])
  }
  let item = try tunnel(["passwordAuth": true])
  let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any]
  #expect(obj?["password"] == nil)
  #expect(obj?["passwordAuth"] as? Bool == true)
}
@Test func runtimeIsIsolatedByID() throws {
  try withStore { store in
    #expect(throws: ConfigError.self) { try Runtime(store, "../other") }
    let rt = try Runtime(store, "demo")
    #expect(rt.status().state == "stopped")
    try rt.prepare()
    try rt.report(TunnelStatus("demo", "connected"))
    #expect(rt.status().state == "failed")
    #expect(try Runtime(store, "other").logs().isEmpty)
  }
}
