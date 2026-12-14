import Foundation

/// Interpret the existing events.log format without changing CLI exports or older logs.
public struct ConnectionEvent: Sendable, Equatable {
  public enum Kind: Sendable {
    case connected, connecting, disconnected, retry, failure, other
  }

  public let raw: String
  public let date: Date?
  public let message: String
  public let kind: Kind
  public var isIssue: Bool { kind == .retry || kind == .failure }

  public init(_ line: String) {
    raw = line
    let parts = line.split(separator: " ", maxSplits: 1)
    if parts.count == 2, let timestamp = try? Date(String(parts[0]), strategy: .iso8601) {
      date = timestamp
      message = parts[1].trimmingCharacters(in: .whitespaces)
    } else {
      date = nil
      message = line
    }
    if message.hasSuffix("秒后重试") {
      kind = .retry
    } else if message.hasPrefix("已连接") {
      kind = .connected
    } else if message.hasPrefix("正在连接") {
      kind = .connecting
    } else if message == "已断开" {
      kind = .disconnected
    } else if [
      "失败", "超时", "不可达", "无法", "已被占用", "SSH 连接已断开", "ssh:", "Connection ", "Permission denied",
      "Bytes per second:", "Transferred:",
    ].contains(where: message.contains) {
      kind = .failure
    } else {
      kind = .other
    }
  }

  public var displayMessage: String {
    // Older OpenSSH sessions sometimes ended with transfer statistics as the last line.
    guard message.hasPrefix("Bytes per second:") || message.hasPrefix("Transferred:") else {
      return message
    }
    let retry = message.range(of: " · ", options: .backwards)
    return "SSH 连接已断开" + (retry.map { String(message[$0.lowerBound...]) } ?? "")
  }
}
