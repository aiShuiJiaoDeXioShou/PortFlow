import Darwin
import Foundation
import PortFlowCore

let help = """
  portflow — 管理本机 SSH 本地转发配置，默认输出 JSON
    portflow list                         列出配置
    portflow get ID                       导出一条配置
    portflow schema                       查看单条配置的 JSON Schema
    portflow apply [--dry-run] < file.json  按 ID 创建或整体替换，--dry-run 只检查
    portflow delete ID                    删除一条配置
    portflow start|stop|restart ID         控制后台连接
    portflow status [ID]                   查询实际状态
    portflow logs ID                       读取最近 120 条日志
    portflow password-set ID               从标准输入读取密码并存入钥匙串
    portflow password-delete ID            删除该账户对应的钥匙串密码
  仅监听 127.0.0.1。首次连接自动记录 SSH 主机密钥，后续拒绝密钥变更。
  PORTFLOW_HOME 可指定独立的配置目录。错误以 JSON 写入 stderr。
  """
func schema() throws -> Data {
  let port: [String: Any] = ["type": "integer", "minimum": 1, "maximum": 65535]
  let props: [String: Any] = [
    "id": ["type": "string", "pattern": Tunnel.idPattern],
    "name": [
      "type": "string", "pattern": "^[^\\s\\u0000-\\u001F\\u007F][^\\u0000-\\u001F\\u007F]{0,79}$",
    ],
    "sshHost": ["type": "string", "pattern": Tunnel.hostPattern],
    "sshPort": port.merging(["default": 22]) { a, _ in a },
    "user": ["type": "string", "pattern": Tunnel.userPattern],
    "identityFile": [
      "type": "string", "pattern": "^(~/|/)[^\\u0000-\\u001F\\u007F]+$",
      "description": "SSH 私钥文件路径，省略时使用 OpenSSH 默认配置。",
    ],
    "passwordAuth": ["type": "boolean", "default": false],
    "localPort": port, "remotePort": port,
    "remoteHost": ["type": "string", "pattern": Tunnel.hostPattern, "default": "127.0.0.1"],
    "autoReconnect": ["type": "boolean", "default": true],
    "connectOnLaunch": ["type": "boolean", "default": false],
  ]
  return try JSONSerialization.data(
    withJSONObject: [
      "$schema": "https://json-schema.org/draft/2020-12/schema",
      "not": [
        "required": ["passwordAuth", "identityFile"],
        "properties": ["passwordAuth": ["const": true]],
      ] as [String: Any],
      "type": "object", "additionalProperties": false, "properties": props,
      "required": ["id", "name", "sshHost", "user", "localPort", "remotePort"],
    ], options: [.sortedKeys, .withoutEscapingSlashes])
}

func run(_ args: [String]) throws -> Data {
  let store = Store()
  let encoder = jsonEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  switch args {
  case [], ["--help"], ["-h"], ["help"]: return Data(help.utf8)
  case ["password-store"]:
    struct Secret: Decodable {
      let tunnel: Tunnel
      let password: String
    }
    guard isatty(STDIN_FILENO) == 0 else { throw ConfigError("usage", "需要标准输入。") }
    let secret = try JSONDecoder().decode(
      Secret.self, from: FileHandle.standardInput.readDataToEndOfFile())
    guard secret.tunnel.passwordAuth == true else { throw ConfigError("usage", "请选择密码认证。") }
    try Password.set(secret.tunnel, Data(secret.password.utf8))
    return try encoder.encode(["saved": true])
  case ["schema"]: return try schema()
  case ["status"]:
    return try encoder.encode(store.list().map { try Runtime(store, $0.id).status() })
  case ["list"]: return try encoder.encode(store.list())
  case ["apply"], ["apply", "--dry-run"]:
    guard isatty(STDIN_FILENO) == 0 else { throw ConfigError("usage", "请从标准输入传入单条 JSON 配置。") }
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let item = try JSONDecoder().decode(Tunnel.self, from: input)
    return try encoder.encode(store.apply(item, dryRun: args.count == 2))
  default:
    if args.count == 2 && args[0] == "get" { return try encoder.encode(store.get(args[1])) }
    if args.count == 2
      && [
        "__watch", "start", "stop", "restart", "status", "logs", "delete", "password-set",
        "password-delete",
      ].contains(args[0])
    {
      let id = args[1]
      let item = try store.get(id)
      let rt = try Runtime(store, id)
      switch args[0] {
      case "__watch":
        try supervise(store, id)
        return Data()
      case "start", "restart", "stop": return try encoder.encode(controlAndWait(store, id, args[0]))
      case "status": return try encoder.encode(rt.status())
      case "logs": return try encoder.encode(rt.logs())
      case "delete":
        if rt.running { _ = try controller(store, id, "stop") }
        if item.passwordAuth == true { try Password.set(item, nil) }
        return try encoder.encode(store.delete(id))
      case "password-set":
        guard isatty(STDIN_FILENO) == 0, item.passwordAuth == true else {
          throw ConfigError("usage", "请先设置 passwordAuth，再通过管道传入密码。")
        }
        var data = FileHandle.standardInput.readDataToEndOfFile()
        if data.last == 10 { data.removeLast() }
        try Password.set(item, data)
        return try encoder.encode(["saved": true])
      case "password-delete":
        try Password.set(item, nil)
        return try encoder.encode(["deleted": true])
      default: break
      }
    }
    throw ConfigError("usage", "命令或参数错误。请运行 portflow --help。")
  }
}

umask(0o077)
if let account = ProcessInfo.processInfo.environment["PORTFLOW_ASKPASS"] {
  Password.askpass(account)
}
do {
  FileHandle.standardOutput.write(try run(Array(CommandLine.arguments.dropFirst())) + Data([10]))
} catch {
  let failure: ConfigError
  switch error {
  case let e as ConfigError: failure = e
  case DecodingError.keyNotFound(let key, _):
    failure = ConfigError("invalid_json", "缺少字段 \(key.stringValue)。")
  case is DecodingError:
    failure = ConfigError("invalid_json", "JSON 格式或字段类型错误，请用 portflow schema 检查。")
  default: failure = ConfigError("store_error", error.localizedDescription)
  }
  if let data = try? JSONEncoder().encode(failure) {
    FileHandle.standardError.write(data + Data([10]))
  }
  switch failure.code {
  case "store_error", "invalid_store": exit(1)
  case "not_found": exit(3)
  case "port_conflict": exit(4)
  case "connection_failed", "busy", "keychain": exit(5)
  default: exit(2)
  }
}
