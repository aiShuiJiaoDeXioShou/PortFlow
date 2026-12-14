<p align="center">
  <img src="docs/images/icon.png" width="112" alt="PortFlow 应用图标">
</p>
<h1 align="center">PortFlow</h1>
<p align="center"><strong>macOS 原生 SSH 隧道管理器</strong><br>
在菜单栏连接远程服务，用一条命令把同一条隧道交给脚本或 AI 管理。</p>
<p align="center">macOS 14+ · Apple Silicon 和 Intel · SwiftUI · MIT</p>
<p align="center">
  <a href="https://github.com/aiShuiJiaoDeXioShou/PortFlow/releases/latest">下载最新版</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#命令行与自动化">命令行与自动化</a> ·
  <a href="CHANGELOG.md">更新记录</a>
</p>

PortFlow 管理 SSH 本地端口转发。把开发服务器上的 API、数据库或调试页面接到本机端口后，客户端就可以一直使用同一个本地地址。关闭窗口，连接仍然保留。

## 为什么用 PortFlow

- **原生界面**。SwiftUI 分栏、工具栏、搜索和菜单栏与系统外观同步。按 `⌃⌘S` 收放侧边栏，按 `⌘N` 新建隧道。
- **轻量运行**。数据由 macOS 自带的 OpenSSH 直接转发，图形界面不参与数据搬运。应用没有第三方 Swift 包依赖，1.0.3 通用版的本地 ZIP 构建约 4.3 MiB，含 CLI。
- **连接可恢复**。可为每条隧道单独开启启动时连接和断线重连。网络中断后从 1 秒开始退避，最长间隔 30 秒。端口冲突、认证失败和主机密钥变更会提示处理。
- **方便自动化**。图形界面与 CLI 共用配置、运行状态和日志。命令行提供 JSON Schema、写入前校验和结构化错误，适合开发脚本与 AI 工具调用。

<details>
<summary>查看菜单栏设计示意图（演示数据）</summary>
<p align="center"><img src="docs/images/menu.png" width="680" alt="菜单栏中的隧道列表和连接开关示意图"></p>
</details>

## 安装

从 [GitHub Releases](https://github.com/aiShuiJiaoDeXioShou/PortFlow/releases) 下载通用版 DMG，将 PortFlow 拖入「应用程序」。也可以解压 ZIP 安装。两个安装包都包含命令行工具。

从 v1.0.4 起，GitHub Releases 提供的应用、命令行工具和 DMG 均使用 Developer ID 签名，应用和 DMG 均通过 Apple 公证。v1.0.3 和普通 CI 构建产物使用临时签名，未经公证。

如需校验文件完整性，下载同一版本的 DMG、ZIP 和 `SHA256SUMS`，在下载目录执行 `shasum -a 256 -c SHA256SUMS`。也可选择[从源码构建](#从源码构建)。

## 快速开始

假设开发机上的服务只监听它自己的 `127.0.0.1:8317`。在 PortFlow 中按 `⌘N`，把示例主机和用户名换成自己的信息。

| 设置 | 示例 | 含义 |
| --- | --- | --- |
| 名称和隧道 ID | `Claude Code`、`claude-code` | 界面显示名称，脚本使用稳定的 ID |
| SSH 主机和端口 | `dev.example.com`、`22` | 用于登录的 SSH 服务器 |
| 用户名和认证 | `dev`、系统 SSH 配置 | 也可指定私钥文件或使用钥匙串密码 |
| 本地监听 | `127.0.0.1:8317` | 仅本机可访问，端口需空闲 |
| 远程目标 | `127.0.0.1:8317` | 从 SSH 服务器访问的地址，也可以是它能访问的其他主机 |

保存并点「连接」，然后让本地客户端访问 `http://127.0.0.1:8317/`。此例对应的基本转发命令为

```sh
ssh -N -L 127.0.0.1:8317:127.0.0.1:8317 -p 22 dev@dev.example.com
```

**同一端口只需启动一次。**「已连接」表示 SSH 已建立且本地端口正在监听。图中的毫秒数是 SSH 建连耗时。若客户端仍无法访问，请展开连接日志，并检查远端服务是否运行。

点击红色关闭按钮或按 `⌘W` 后，Dock 图标会隐藏。可在菜单栏管理隧道，选择「打开主窗口」恢复 Dock 图标。退出应用会保留后台隧道。需要释放本地端口时，点「断开连接」或执行 `portflow stop claude-code`。

## 命令行与自动化

在应用「设置」中复制 CLI 路径。若安装在系统的「应用程序」目录，可创建一个可选的命令行入口。

```sh
mkdir -p "$HOME/.local/bin"
ln -s /Applications/PortFlow.app/Contents/MacOS/portflow "$HOME/.local/bin/portflow"
export PATH="$HOME/.local/bin:$PATH"
portflow schema
```

从应用的「更多操作」复制配置 JSON，或下载 [示例配置](Examples/claude-code.json) 并修改 SSH 主机和用户名。将文件保存为 `tunnel.json`，然后执行

```sh
portflow apply --dry-run < tunnel.json
portflow apply < tunnel.json
portflow start claude-code
portflow status claude-code
portflow logs claude-code
portflow stop claude-code
```

| 命令 | 行为 |
| --- | --- |
| `list`、`get ID` | 读取配置，不导出密码 |
| `apply --dry-run` | 校验输入和配置中的端口冲突，不写入、不连接 |
| `apply` | 按 ID 创建或整体替换。更新前先用 `get` 保留未修改的字段 |
| `start ID`、`restart ID`、`stop ID` | 管理后台连接，启动时检查实际端口占用 |
| `status [ID]`、`logs ID` | 查询运行状态、最近的日志 |
| `delete ID` | 断开隧道，删除配置和当前关联密码 |

脚本应先检查退出码，再读取 JSON。成功时结果写入标准输出。若 `state` 为 `connecting` 或 `retrying`，继续调用 `status` 跟踪连接。出错时标准错误包含 `code` 和 `message`。退出码 1 至 5 分别表示存储错误、输入错误、配置不存在、端口冲突、连接或钥匙串操作失败。

### 认证与本地数据

- 首次连接会接受并记录新主机密钥。密钥变化时拒绝连接。需要预先验证身份时，请通过可信渠道核对指纹，再写入 OpenSSH 的 `known_hosts`。
- 指定私钥时填写 `identityFile` 路径。加密私钥需预先在 SSH Agent 或系统钥匙串中可用。暂不支持交互式二次验证。
- 密码由 macOS 钥匙串保管。可在应用内填写，或启用 `passwordAuth` 后通过标准输入向 `portflow password-set ID` 提交单行密码。不要把密码、私钥内容或 API 密钥交给 AI，或写入配置文件和命令行参数。
- 数据默认保存在 `~/Library/Application Support/PortFlow`。配置文件为 `tunnels.json`，运行状态与日志在 `runtime` 下。可用 `PORTFLOW_HOME` 为测试指定独立目录。

## 从源码构建

使用装有 Xcode 26 或更新版本的 Mac，在项目根目录执行

```sh
swift test
Scripts/package.sh
Scripts/distribute.sh
```

应用生成在 `.build/PortFlow.app`。打包脚本检查两个架构的 SDK 和签名，分发脚本在 `dist/<版本号>/` 生成 DMG、ZIP 与 SHA-256 校验文件。

可选的集成测试会在回环地址启动临时 SSH 和回显服务，验证实际转发、断线恢复与运行时配置变更。

```sh
python3 Scripts/integration.py .build/PortFlow.app/Contents/MacOS/portflow
```

### 贡献和发布

[图形界面](Sources/PortFlowApp)、[命令行与连接管理](Sources/PortFlowCLI) 共用[配置和状态模块](Sources/PortFlowCore)。提交问题时请附 macOS 版本、复现步骤和脱敏日志。修改配置或连接行为时，请补充相应测试。

[构建工作流](.github/workflows/build.yml) 对分支推送、拉取请求和手动运行执行测试与打包，产物保留 14 天。发布新版本时更新 [Info.plist](Scripts/Info.plist) 的版本号和构建号，并补充[更新记录](CHANGELOG.md)。主分支或匹配的 `vX.Y.Z` 标签构建通过后，若该版本尚未发布，构建工作流会在独立环境中完成签名和 Apple 公证。只有校验通过的安装包才会交给[发布工作流](.github/workflows/release.yml) 上传。已发布版本的附件保持原样。[发布说明配置](.github/release.yml) 按拉取请求标签归类更新。

### 配置签名

在 GitHub 的 `macos-release` 环境中，限制部署来源为 `main` 分支和 `v*` 标签。请使用该环境的变量和密钥，不要把签名文件或密码提交到仓库。

| 名称 | 类型 | 内容 |
| --- | --- | --- |
| `APPLE_TEAM_ID` | Variable | Developer ID 所属团队 ID |
| `DEVELOPER_ID_P12` | Secret | 包含 Developer ID Application 证书和私钥的加密 P12 文件，使用 Base64 编码 |
| `DEVELOPER_ID_PASSWORD` | Secret | 上述 P12 的导出密码 |
| `APPLE_ID` | Secret | 有该团队公证权限的 Apple 账号 |
| `APPLE_APP_PASSWORD` | Secret | 为公证单独生成的 App 专用密码 |

在 Actions 中手动运行 **Build macOS**，保留勾选「仅验证签名与公证」即可在主分支验证配置并下载签名后的测试产物。测试模式不会创建标签或改动已有 Release。拉取请求只运行普通构建，无法通过该工作流读取签名环境。签名任务使用临时钥匙串，发布任务只下载已签名的产物。

公证等待时间较长时，可在主分支手动运行 **Check Apple notarization**，填入构建页面地址中 `/actions/runs/` 后的数字编号。它会按签名任务的起止时间和文件名筛选 Apple 的近期记录，显示应用和 DMG 的提交时间及状态，查询不会重新提交安装包。

## 许可证

[MIT](LICENSE) · 允许商用、修改与分发，请保留版权声明和许可文本。
