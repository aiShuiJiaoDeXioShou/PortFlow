import Foundation

public struct ConfigError: Error, Codable, LocalizedError {
  public let code: String
  public let message: String
  public var errorDescription: String? { message }
  public init(_ code: String, _ message: String) {
    self.code = code
    self.message = message
  }
}

public struct Tunnel: Identifiable, Codable, Equatable, Sendable {
  public let id: String
  public let name: String
  public let sshHost: String
  public let sshPort: Int
  public let user: String
  public let identityFile: String?
  public let passwordAuth: Bool?
  public let localPort: Int
  public let remoteHost: String
  public let remotePort: Int
  public let autoReconnect: Bool
  public let connectOnLaunch: Bool

  public static let idPattern = "^[a-z0-9][a-z0-9_-]{0,63}$"
  public static let hostPattern = "^[A-Za-z0-9_][A-Za-z0-9_.-]{0,252}$"
  public static let userPattern = "^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$"
  public static let identityPattern = "^(~/|/)[^[:cntrl:]]+$"
  public static let namePattern = "^[^[:space:][:cntrl:]][^[:cntrl:]]{0,79}$"

  private struct Field: CodingKey {
    var stringValue: String
    init?(stringValue: String) { self.stringValue = stringValue }
    var intValue: Int? { nil }
    init?(intValue: Int) { nil }
  }

  public init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: Field.self)
    guard fields.allKeys.allSatisfy({ CodingKeys(stringValue: $0.stringValue) != nil }) else {
      throw ConfigError("invalid_field", "含未知字段。请用 portflow schema 查看格式，不要传入密码或密钥内容。")
    }
    let data = try decoder.container(keyedBy: CodingKeys.self)
    func text(_ key: CodingKeys, _ pattern: String) throws -> String {
      let value = try data.decode(String.self, forKey: key)
      guard
        value.range(of: pattern, options: .regularExpression) == value.startIndex..<value.endIndex
      else {
        throw ConfigError("invalid_field", "字段 \(key.stringValue) 格式不正确。")
      }
      return value
    }
    func port(_ key: CodingKeys) throws -> Int {
      let value = try data.decode(Int.self, forKey: key)
      guard (1...65535).contains(value) else {
        throw ConfigError("invalid_port", "\(key.stringValue) 应在 1 到 65535 之间。")
      }
      return value
    }
    id = try text(.id, Self.idPattern)
    name = try text(.name, Self.namePattern)
    sshHost = try text(.sshHost, Self.hostPattern)
    sshPort = try data.contains(.sshPort) ? port(.sshPort) : 22
    user = try text(.user, Self.userPattern)
    identityFile =
      try data.contains(.identityFile) ? text(.identityFile, Self.identityPattern) : nil
    passwordAuth =
      try data.contains(.passwordAuth) ? data.decode(Bool.self, forKey: .passwordAuth) : nil
    guard passwordAuth != true || identityFile == nil else {
      throw ConfigError("invalid_field", "密码和指定密钥不能同时使用。")
    }
    localPort = try port(.localPort)
    remoteHost = try data.contains(.remoteHost) ? text(.remoteHost, Self.hostPattern) : "127.0.0.1"
    remotePort = try port(.remotePort)
    autoReconnect =
      try data.contains(.autoReconnect) ? data.decode(Bool.self, forKey: .autoReconnect) : true
    connectOnLaunch =
      try data.contains(.connectOnLaunch) ? data.decode(Bool.self, forKey: .connectOnLaunch) : false
  }
}
