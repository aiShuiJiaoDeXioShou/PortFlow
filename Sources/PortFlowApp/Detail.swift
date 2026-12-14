import PortFlowCore
import SwiftUI

struct ConnectionDiagram: View {
  let tunnel: Tunnel
  let state: TunnelStatus
  var body: some View {
    let linked = state.state == "connected"
    let tint: Color = linked ? .blue : state.state == "stopped" ? .secondary : .orange
    HStack(alignment: .top, spacing: 0) {
      VStack(spacing: 5) {
        Laptop()
        Text("本机").font(.system(size: 14, weight: .semibold))
        Text("127.0.0.1:\(String(tunnel.localPort))").monospaced().foregroundStyle(.secondary)
          .textSelection(.enabled)
      }.frame(maxWidth: .infinity)
      VStack(spacing: 7) {
        HStack(spacing: 0) {
          Circle().frame(width: 6, height: 6)
          Rectangle().opacity(0.5).frame(height: 1.5)
          Image(
            systemName: linked
              ? "lock.fill"
              : state.state == "failed" ? "exclamationmark.triangle.fill" : "arrow.left.arrow.right"
          )
          .font(.system(size: 16, weight: .medium)).frame(width: 36, height: 36)
          .background(tint.opacity(0.11), in: Circle())
          Rectangle().opacity(0.5).frame(height: 1.5)
          Circle().frame(width: 6, height: 6)
        }.foregroundStyle(tint)
        if let ms = state.setupMS, linked {
          Text("\(String(ms)) ms").help("SSH 建立连接耗时")
        } else {
          Text(state.title)
        }
      }.frame(minWidth: 96, maxWidth: 156).padding(.top, 17).foregroundStyle(.secondary).font(
        .caption)
      VStack(spacing: 5) {
        RemoteCloud()
        Text("远程服务").font(.system(size: 14, weight: .semibold))
        let target = "\(tunnel.remoteHost):\(tunnel.remotePort)"
        Text(target).monospaced().foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
          .help(target).textSelection(.enabled)
      }.frame(maxWidth: .infinity)
    }.frame(maxWidth: 510).padding(.vertical, 25)
  }
}

private struct ConnectionSubtitle: ViewModifier {
  let status: TunnelStatus

  func body(content: Content) -> some View {
    if let since = status.since, status.state == "connected" {
      TimelineView(.periodic(from: .now, by: 1)) { context in
        let duration = Duration.seconds(max(0, Int(context.date.timeIntervalSince(since))))
        let time = duration.formatted(
          .time(pattern: duration >= .seconds(3600) ? .hourMinuteSecond : .minuteSecond))
        content.navigationSubtitle(status.title + "  " + time)
      }
    } else {
      content.navigationSubtitle(status.title)
    }
  }
}

struct TunnelDetail: View {
  @ObservedObject var model: Model
  let t: Tunnel
  var status: TunnelStatus { model.state(t) }
  var busy: Bool { model.busy.contains(t.id) }
  @State private var copied = false

  var body: some View {
    Form {
      Section {
        ConnectionDiagram(tunnel: t, state: status)
          .frame(maxWidth: .infinity)
          .listRowBackground(Color.clear)
      }
      if status.state == "failed" || status.state == "retrying" {
        Section {
          HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(status.message).textSelection(.enabled).lineLimit(4)
            Spacer()
            Button("编辑…") { model.editor = Draft(t) }
          }
        }
      }
      Section {
        LabeledContent {
          Text(t.destination).monospaced().lineLimit(1).truncationMode(.middle).help(t.destination)
            .textSelection(.enabled)
          Button {
            copyText(t.destination)
            copied = true
            Task {
              try? await Task.sleep(for: .seconds(1.3))
              copied = false
            }
          } label: {
            Label("复制 SSH 地址", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .buttonStyle(.borderless).labelStyle(.iconOnly).help("复制 SSH 地址")
        } label: {
          Label("SSH 服务器", systemImage: "server.rack")
        }
        preference("断线自动重连", "arrow.triangle.2.circlepath", "autoReconnect", t.autoReconnect)
        preference("启动时连接", "power", "connectOnLaunch", t.connectOnLaunch)
      }
      Section {
        DisclosureGroup(isExpanded: $model.showLogs) {
          if model.logs.isEmpty { Text("暂无连接记录").foregroundStyle(.secondary) }
          ForEach(Array(model.logs.reversed().enumerated()), id: \.offset) { _, entry in
            Text(entry).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
          }
        } label: {
          HStack {
            Text("连接日志")
            Spacer()
            if model.showLogs {
              Button("复制日志") { copyText(model.logs.joined(separator: "\n")) }.buttonStyle(
                .borderless)
            } else if status.state == "connected", let since = status.since {
              Label(
                "上次连接  "
                  + since.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)),
                systemImage: "clock"
              )
              .font(.callout).foregroundStyle(.secondary)
            } else {
              Text(t.id).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
          }
        }.onChange(of: model.showLogs) { model.reload() }
      }
    }
    .formStyle(.grouped)
    .modifier(DetailBackground())
    .navigationTitle(t.name)
    .modifier(ConnectionSubtitle(status: status))
    .toolbar {
      ToolbarItemGroup(placement: .primaryAction) {
        Button("编辑隧道", systemImage: "pencil") { model.editor = Draft(t) }.help("编辑隧道")
        Button("重新连接", systemImage: "arrow.clockwise") { model.command("restart", t) }
          .help("重新连接").disabled(busy)
        Menu("更多操作", systemImage: "ellipsis") {
          Button("命令行配置…") { model.cliSheet = true }
          Button("复制本地地址") { copyText("127.0.0.1:\(t.localPort)") }
          Button("复制配置 JSON") { copyConfig(t) }
          Divider()
          Button("删除隧道…", role: .destructive) { model.deleteTarget = t }
        }.help("更多操作")
      }
      if #available(macOS 26.0, *) {
        ToolbarSpacer(.fixed, placement: .primaryAction)
      }
      ToolbarItem(placement: .primaryAction) {
        Button(status.active ? "断开连接" : status.state == "failed" ? "重试" : "连接") { model.toggle(t) }
          .disabled(busy)
      }
    }
  }
  func preference(_ label: String, _ image: String, _ key: String, _ value: Bool) -> some View {
    Toggle(isOn: Binding(get: { value }, set: { model.update(t, key: key, value: $0) })) {
      Label(label, systemImage: image)
    }.toggleStyle(.switch)
  }
}
func copyConfig(_ t: Tunnel) {
  let encoder = jsonEncoder()
  encoder.outputFormatting.insert(.prettyPrinted)
  if let data = try? encoder.encode(t) { copyText(String(decoding: data, as: UTF8.self)) }
}
struct CommandSheet: View {
  let t: Tunnel
  @Environment(\.dismiss) var dismiss
  @State private var copied = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("命令行配置", systemImage: "terminal.fill").font(.title2.bold())
        Spacer()
        if FileManager.default.isExecutableFile(
          atPath: URL.homeDirectory.appending(path: ".local/bin/portflow").path)
        {
          Label("已安装", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        }
      }
      Text(t.name).font(.headline)
      VStack(spacing: 0) {
        ForEach(
          [
            "portflow get " + t.id, "portflow status " + t.id, "portflow start " + t.id,
            "portflow stop " + t.id, "portflow logs " + t.id, "portflow schema",
          ], id: \.self
        ) { cmd in
          HStack {
            Text(cmd).font(.system(.body, design: .monospaced)).lineLimit(1).textSelection(.enabled)
            Spacer()
            Button {
              copyText(cmd)
              copied = cmd
            } label: {
              Image(systemName: cmd == copied ? "checkmark" : "doc.on.doc")
            }.buttonStyle(.borderless).help("复制命令")
          }.padding(.horizontal, 14).frame(height: 36)
        }
      }.background(.background, in: rect(12)).overlay(rect(12).stroke(.quaternary))
      Text("用 portflow apply --dry-run < tunnel.json 检查配置，去掉 --dry-run 后写入。导出内容不含密码。")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(copied == "json" ? "已复制" : "复制配置 JSON") {
          copyConfig(t)
          copied = "json"
        }.buttonStyle(.link)
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 460)
  }
}

private struct DetailBackground: ViewModifier {
  func body(content: Content) -> some View {
    if #available(macOS 26, *) {
      content.scrollContentBackground(.hidden)
        .background {
          LinearGradient(
            colors: [Color.blue.opacity(0.14), Color.clear, Color.indigo.opacity(0.06)],
            startPoint: .topLeading, endPoint: .bottomTrailing
          )
          .background(.background)
          .ignoresSafeArea()
          .backgroundExtensionEffect()
        }
    } else {
      content
    }
  }
}
