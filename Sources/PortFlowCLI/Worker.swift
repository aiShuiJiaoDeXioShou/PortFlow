import Darwin
import Foundation
import PortFlowCore

nonisolated(unsafe) private var shuttingDown: sig_atomic_t = 0
private func shouldStop(_ rt: Runtime) -> Bool { shuttingDown != 0 || rt.exists("stop") }

private enum Outcome {
  case stopped, changed
  case failure(String, Bool)
}

func sshArguments(_ t: Tunnel) -> [String] {
  var args = [
    "-N", "-T", "-v", "-S", "none", "-o", "ControlMaster=no", "-o", "ForkAfterAuthentication=no",
    "-o", "ExitOnForwardFailure=yes", "-o", "ConnectTimeout=9", "-o", "ConnectionAttempts=1",
    "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3", "-o",
    "StrictHostKeyChecking=accept-new",
    "-o", "PermitLocalCommand=no", "-o", "RemoteCommand=none", "-o", "NumberOfPasswordPrompts=1",
  ]
  if t.passwordAuth == true {
    args += ["-o", "BatchMode=no", "-o", "PreferredAuthentications=password"]
  } else {
    args += ["-o", "BatchMode=yes", "-o", "UseKeychain=yes"]
    if let path = t.identityFile {
      args += ["-o", "IdentitiesOnly=yes", "-i", (path as NSString).expandingTildeInPath]
    }
  }
  return args + [
    "-p", String(t.sshPort), "-L", "127.0.0.1:\(t.localPort):\(t.remoteHost):\(t.remotePort)",
    "-l", t.user, "--", t.sshHost,
  ]
}

private func runSSH(_ rt: Runtime, _ item: Tunnel) throws -> Outcome {
  if !localPortAvailable(item.localPort) {
    return .failure("本地端口 \(item.localPort) 已被占用，请停止其他转发或更换端口。", false)
  }
  if let path = item.identityFile,
    !FileManager.default.isReadableFile(atPath: (path as NSString).expandingTildeInPath)
  {
    return .failure("无法读取 SSH 密钥，请检查文件路径和权限。", false)
  }
  let ssh = Process()
  ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
  ssh.currentDirectoryURL = rt.store.directory
  ssh.arguments =
    ["-o", "UserKnownHostsFile=known_hosts ~/.ssh/known_hosts ~/.ssh/known_hosts2"]
    + sshArguments(item)
  ssh.standardInput = FileHandle.nullDevice
  ssh.standardOutput = FileHandle.nullDevice
  let pipe = Pipe()
  ssh.standardError = pipe
  let fd = pipe.fileHandleForReading.fileDescriptor
  _ = fcntl(fd, F_SETFL, O_NONBLOCK)
  var env = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
  env["SSH_AUTH_SOCK"] = ProcessInfo.processInfo.environment["SSH_AUTH_SOCK"]
  if item.passwordAuth == true {
    env["PORTFLOW_ASKPASS"] = Password.key(item)
    env["SSH_ASKPASS"] = executable().path
    env["SSH_ASKPASS_REQUIRE"] = "force"
    env["DISPLAY"] = ":0"
  }
  ssh.environment = env
  let clock = ContinuousClock()
  let begin = clock.now
  try ssh.run()
  defer {
    if ssh.isRunning {
      ssh.terminate()
      for _ in 0..<25 {
        if !ssh.isRunning { break }
        usleep(40000)
      }
      if ssh.isRunning { _ = kill(ssh.processIdentifier, SIGKILL) }
    }
    ssh.waitUntilExit()
  }
  var connected = false
  var pending = Data()
  var lastTargetWarning = Date.distantPast
  var lastError = "SSH 连接已断开"
  var permanent = false
  var buffer = [UInt8](repeating: 0, count: 8192)
  while true {
    if shouldStop(rt) { return .stopped }
    let alive = ssh.isRunning
    for _ in 0..<32 {
      let n = read(fd, &buffer, buffer.count)
      if n <= 0 { break }
      pending.append(contentsOf: buffer.prefix(n))
    }
    while let newline = pending.firstIndex(of: 10) {
      let line = String(decoding: pending[..<newline], as: UTF8.self).trimmingCharacters(
        in: .whitespacesAndNewlines)
      pending.removeSubrange(...newline)
      if line.contains("Local forwarding listening on 127.0.0.1 port \(item.localPort).")
        && line.hasPrefix("debug1:") && !connected
      {
        connected = true
        var state = TunnelStatus(item.id, "connected", "已连接，本地端口 \(item.localPort)")
        let elapsed = begin.duration(to: clock.now).components
        state.setupMS = Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
        try rt.report(state)
      } else if line.contains("open failed: connect failed") {
        if Date().timeIntervalSince(lastTargetWarning) > 10 {
          lastTargetWarning = Date()
          rt.log("SSH 已连接，远程目标不可达。请检查目标地址、端口和远程服务。")
        }
      } else if line.contains("Permission denied") || line.contains("Authentication failed") {
        permanent = true
        lastError = "SSH 认证失败，请检查用户名、密码或密钥。"
      } else if line.contains("Host key verification failed")
        || line.contains("REMOTE HOST IDENTIFICATION HAS CHANGED")
      {
        permanent = true
        lastError = "SSH 主机密钥验证失败，请先核对服务器指纹。"
      } else if line.contains("Address already in use")
        || line.contains("Could not request local forwarding")
      {
        permanent = true
        lastError = "本地端口 \(item.localPort) 无法监听，请检查是否被占用。"
      } else if !permanent && !line.isEmpty && !line.hasPrefix("debug")
        && !line.hasPrefix("Warning:")
      {
        lastError = String(line.prefix(350))
      }
    }
    if pending.count > 32768 { pending.removeAll() }
    if !alive { return .failure(lastError, !permanent) }
    if !connected && begin.duration(to: clock.now) > .seconds(20) {
      return .failure("SSH 建立连接超时", true)
    }
    guard let latest = try? rt.store.get(rt.id) else { return .stopped }
    if sshArguments(latest) != sshArguments(item) { return .changed }
    usleep(connected ? 600000 : 50000)
  }
}

func supervise(_ store: Store, _ id: String) throws {
  let rt = try Runtime(store, id)
  signal(SIGTERM) { _ in shuttingDown = 1 }
  signal(SIGINT) { _ in shuttingDown = 1 }
  let lock = try rt.lock("worker.lock", wait: false)
  defer { close(lock) }
  do {
    var delay = 1
    while !shouldStop(rt) {
      guard let item = try? store.get(id) else { break }
      try rt.report(TunnelStatus(id, "connecting", "正在连接 \(item.sshHost):\(item.sshPort)"))
      let start = Date()
      switch try runSSH(rt, item) {
      case .changed:
        delay = 1
        continue
      case .stopped: break
      case .failure(let reason, let retry):
        guard retry && (try? store.get(id).autoReconnect) == true else {
          try rt.report(TunnelStatus(id, "failed", reason))
          return
        }
        if Date().timeIntervalSince(start) > 15 { delay = 1 }
        try rt.report(TunnelStatus(id, "retrying", "\(reason) · \(delay) 秒后重试"))
        for _ in 0..<(delay * 4) {
          if shouldStop(rt) || (try? store.get(id)) != item { break }
          usleep(250000)
        }
        delay = min(delay * 2, 30)
        continue
      }
      break
    }
    try rt.report(TunnelStatus(id, "stopped", "已断开"))
  } catch {
    try? rt.report(TunnelStatus(id, "failed", error.localizedDescription))
    throw error
  }
}
