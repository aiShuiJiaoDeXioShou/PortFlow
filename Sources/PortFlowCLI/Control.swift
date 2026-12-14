import Darwin
import Foundation
import PortFlowCore

func executable() -> URL {
  Bundle.main.executableURL!.resolvingSymlinksInPath()
}

func controller(_ store: Store, _ id: String, _ action: String) throws -> TunnelStatus {
  let runtime = try Runtime(store, id)
  try runtime.prepare()
  let lock = try runtime.lock("command.lock", wait: true)
  defer { close(lock) }
  _ = try store.get(id)
  if action != "start" {
    try Data().write(to: runtime.path("stop"), options: .atomic)
    for _ in 0..<140 {
      if !runtime.running { break }
      usleep(50000)
    }
    guard !runtime.running else { throw ConfigError("busy", "停止超时，请检查日志。") }
    if runtime.status().state != "stopped" {
      try runtime.report(TunnelStatus(id, "stopped", "已断开"))
    }
    if action == "stop" { return runtime.status() }
  }
  if !runtime.running {
    if runtime.exists("stop") { try FileManager.default.removeItem(at: runtime.path("stop")) }
    try runtime.report(TunnelStatus(id, "connecting", "正在连接"))
    let worker = Process()
    worker.executableURL = executable()
    worker.arguments = ["__watch", id]
    worker.standardOutput = FileHandle.nullDevice
    worker.standardInput = FileHandle.nullDevice
    worker.standardError = FileHandle.nullDevice
    worker.currentDirectoryURL = runtime.dir
    var env = ProcessInfo.processInfo.environment
    env["PORTFLOW_HOME"] = store.directory.path
    worker.environment = env
    try worker.run()
    for _ in 0..<60 {
      if runtime.running || !worker.isRunning { break }
      usleep(50000)
    }
    if !runtime.running && worker.isRunning {
      try Data().write(to: runtime.path("stop"))
      throw ConfigError("busy", "管理进程启动超时。")
    }
  }
  return runtime.status()
}

func controlAndWait(_ store: Store, _ id: String, _ action: String) throws -> TunnelStatus {
  let rt = try Runtime(store, id)
  var result = try controller(store, id, action)
  if action == "stop" { return result }
  for _ in 0..<240 {
    if result.state != "connecting" { break }
    usleep(50000)
    result = rt.status()
  }
  if result.state == "failed" || result.state == "stopped" {
    throw ConfigError("connection_failed", result.message)
  }
  return result
}
