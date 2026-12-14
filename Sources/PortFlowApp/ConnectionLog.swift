import PortFlowCore
import SwiftUI

struct ConnectionLog: View {
  let events: [ConnectionEvent]
  @State private var issuesOnly = false
  @State private var expanded = false
  private let previewCount = 8

  var body: some View {
    let issues = events.filter(\.isIssue)
    let filtered = issuesOnly ? issues : events
    let visible = filtered.prefix(expanded ? filtered.count : previewCount)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Picker("日志筛选", selection: $issuesOnly) {
          Text("全部").tag(false)
          Text("异常 (\(issues.count))").tag(true)
        }
        .labelsHidden().pickerStyle(.segmented).fixedSize()
        .onChange(of: issuesOnly) { expanded = false }
        Spacer()
        CopyAction(title: issuesOnly ? "复制异常" : "复制日志") {
          filtered.reversed().map(\.raw).joined(separator: "\n")
        }
        .buttonStyle(.borderless)
        .disabled(filtered.isEmpty)
      }
      if visible.isEmpty {
        Label(
          issuesOnly ? "暂无异常记录" : "暂无连接记录", systemImage: issuesOnly ? "checkmark.circle" : "clock"
        )
        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 14)
      } else {
        ForEach(visible.indices, id: \.self) { index in
          let event = visible[index]
          if index == 0 || day(event) != day(visible[index - 1]) {
            HStack {
              Text(dayLabel(event)).font(.caption.weight(.medium))
              Rectangle().frame(height: 1).opacity(0.15)
            }.foregroundStyle(.secondary)
          }
          EventRow(event: event)
        }
      }
      if filtered.count > previewCount {
        Button(expanded ? "收起较早记录" : "显示更早的 \(filtered.count - previewCount) 条记录") {
          expanded.toggle()
        }
        .buttonStyle(.link)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 6)
  }

  private func day(_ event: ConnectionEvent) -> Date? {
    event.date.map { Calendar.autoupdatingCurrent.startOfDay(for: $0) }
  }

  private func dayLabel(_ event: ConnectionEvent) -> String {
    guard let date = event.date else { return "时间未知" }
    let calendar = Calendar.autoupdatingCurrent
    if calendar.isDateInToday(date) { return "今天" }
    if calendar.isDateInYesterday(date) { return "昨天" }
    return date.formatted(date: .abbreviated, time: .omitted)
  }
}

private struct EventRow: View {
  let event: ConnectionEvent
  private var symbol: (String, Color, String) {
    switch event.kind {
    case .connected: ("checkmark.circle.fill", .green, "已连接")
    case .connecting: ("arrow.right.circle", .blue, "连接中")
    case .disconnected: ("minus.circle", .secondary, "已断开")
    case .retry: ("arrow.clockwise.circle.fill", .orange, "重试")
    case .failure: ("exclamationmark.triangle.fill", .red, "异常")
    case .other: ("info.circle", .secondary, "信息")
    }
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 9) {
      Text(
        event.date?.formatted(
          .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
          ?? "––:––:––"
      )
      .font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
      .frame(width: 61, alignment: .leading)
      Image(systemName: symbol.0).foregroundStyle(symbol.1).frame(width: 15)
        .accessibilityLabel(symbol.2)
      Text(event.displayMessage).multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .contextMenu { Button("复制原始记录") { copyText(event.raw) } }
    .help(event.raw)
  }
}
