import Foundation
import PortFlowCore
import Testing

@Test func readsExistingLogWithoutChangingTheExport() throws {
  let line = "2026-12-14T05:29:09Z  已连接，本地端口 8317"
  let event = ConnectionEvent(line)
  #expect(event.raw == line)
  #expect(event.message == "已连接，本地端口 8317")
  #expect(event.kind == .connected)
  let date = try #require(event.date)
  var local = Calendar(identifier: .gregorian)
  local.timeZone = try #require(TimeZone(identifier: "Asia/Singapore"))
  #expect(local.component(.hour, from: date) == 13)
}

@Test func identifiesRetryAndConnectionProblems() {
  let retry = ConnectionEvent(
    "2026-12-14T05:29:09Z  Bytes per second: sent 2.6, received 1.4 · 1 秒后重试")
  #expect(retry.kind == .retry)
  #expect(retry.displayMessage == "SSH 连接已断开 · 1 秒后重试")
  #expect(retry.raw.contains("Bytes per second:"))
  for line in [
    "SSH 认证失败", "SSH 已连接，远程目标不可达。", "本地端口 8317 已被占用", "SSH 建立连接超时",
    "ssh: connect: Connection refused",
  ] {
    #expect(ConnectionEvent(line).isIssue)
  }
  for line in ["正在连接 dev.example.com:22", "已连接，本地端口 8317", "已断开"] {
    #expect(!ConnectionEvent(line).isIssue)
  }
}

@Test func preservesUnknownLogLines() {
  let line = "未识别的时间  含有  空格"
  let event = ConnectionEvent(line)
  #expect(event.date == nil)
  #expect(event.kind == .other)
  #expect(event.displayMessage == line)
}
