import CryptoKit
import Darwin
import Foundation
import PortFlowCore
import Security

enum Password {
  static func key(_ t: Tunnel) -> String {
    let scope = [Store().directory.path, t.id, t.user, t.sshHost, String(t.sshPort)].joined(
      separator: "\0")
    return SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
  }
  static func query(_ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "PortFlow SSH",
      kSecAttrAccount as String: account,
    ]
  }
  static func set(_ t: Tunnel, _ data: Data?) throws {
    let request = query(key(t))
    var status: OSStatus
    if let data {
      guard !data.isEmpty, data.count < 8192, !data.contains(10), !data.contains(0) else {
        throw ConfigError("invalid_password", "请提供单行密码。")
      }
      let values = [kSecValueData as String: data]
      status = SecItemUpdate(request as CFDictionary, values as CFDictionary)
      if status == errSecItemNotFound {
        var entry = request
        entry[kSecAttrLabel as String] = "PortFlow · \(t.user)@\(t.sshHost):\(t.sshPort)"
        entry[kSecValueData as String] = data
        status = SecItemAdd(entry as CFDictionary, nil)
      }
    } else {
      status = SecItemDelete(request as CFDictionary)
      if status == errSecItemNotFound { return }
    }
    guard status == errSecSuccess else { throw ConfigError("keychain", "钥匙串操作失败 (\(status))。") }
  }
  static func askpass(_ account: String) -> Never {
    var name = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(getppid(), &name, UInt32(name.count)) > 0,
      String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        == "/usr/bin/ssh",
      CommandLine.arguments.last?.lowercased().contains("password") == true
    else { exit(1) }
    var request = query(account)
    request[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { exit(1) }
    FileHandle.standardOutput.write(data + Data([10]))
    exit(0)
  }
}
