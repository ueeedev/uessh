<div align="center">

<img src="assets/images/logo.png" width="200" alt="UESSH logo">

<h1>UESSH</h1>

<p>面向 macOS 和 Windows 的 SSH 客户端，使用 React 和 Arc UI 构建桌面界面。</p>

<p>
  <a href="https://github.com/ueeedev/uessh/releases/latest"><img src="https://img.shields.io/github/v/release/ueeedev/uessh?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/macOS-Apple%20Silicon%20%7C%20Intel-black?logo=apple" alt="macOS">
  <img src="https://img.shields.io/badge/Windows-x64-0078D6?logo=windows" alt="Windows">
  <img src="https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter" alt="Flutter">
</p>

目前还处于开发阶段，但是小伙伴们可以通过 [Releases](https://github.com/ueeedev/uessh/releases) 页面下载到最新的发行版尝鲜哦～

</div>

## 简介

UESSH 把主机管理、终端、文件传输和 AI 助手放在同一个窗口里。第一个标签页是「工作台」，可以管理主机、密钥、片段、端口转发和设置。新标签页可以打开 SSH 会话或本地终端，也可以组合多个分屏。

在「设置 → 外观 → 界面框架」选择 **Arc UI**（默认）或 **Material Design 3**。选择后可继续使用当前会话，保存工作并结束重要连接后，完全退出并重新打开 UESSH 即可切换。开启后台运行时，请从托盘或菜单栏退出应用。

两套界面共用主机、密钥、保险库和设置。Arc UI 使用 [React](https://react.dev/) 和 [Arc UI](https://uiarc.dev/)，Material Design 3 使用 Flutter 原生控件。两套界面都随应用打包，离线可用，无需安装 Node.js。

- 🎨 **外观**支持浅色、深色、跟随系统强调色和中英文切换。
- 🧩 **顺手**：
  - 标签页可以拖动排序，SSH 窗口可以拖成分屏工作区，还能把输入同时广播到多台服务器
  - 文件浏览器跟着终端当前目录走，文件拖进来就能上传
  - 断线会自动重连，正在输入的命令会实时高亮
- 🤖 **AI 助手**：
  - 支持 Claude、ChatGPT、DeepSeek、Gemini、Grok，也可以接入自定义服务商
  - AI 可以帮你在服务器上查看状态、执行命令；敏感操作需要你点确认，执行过程在终端里实时可见
- 🔒 **安全**：
  - 密码、私钥和 API Key 都加密保存在本机保险库中，可以设置主密码和自动锁定
  - 首次连接会校验并记住主机指纹
  - SSH 连接从你的电脑发起，可按需配置代理和跳板机。其他联网行为见[隐私政策](#隐私政策)。

## 界面预览

以下截图来自当前版本的离线页面，使用示例主机、终端输出和文件列表。

<table>
  <tr>
    <td><img src="assets/images/screenshot/arc-workbench.png" alt="浅色工作台，显示主机分组和连接状态"></td>
    <td><img src="assets/images/screenshot/arc-terminal.png" alt="深色终端、SFTP 文件面板和系统信息"></td>
  </tr>
</table>

## 支持的平台

| 平台 | 最低系统版本 | 架构 | 下载文件 |
| --- | --- | --- | --- |
| macOS | macOS 12 Monterey 及以上 | Apple Silicon、Intel（同一个安装包） | `uessh-版本号-macos.dmg` |
| Windows | Windows 10 及以上 | x64（Windows 11 ARM 设备可通过系统自带的转译运行） | 安装包 `uessh-版本号-windows-x64-setup.exe`<br>便携版 `uessh-版本号-windows-x64-portable.zip` |

所有安装包都在 [Releases](https://github.com/ueeedev/uessh/releases/latest) 页面下载。连接服务器只需要对方开启 SSH 服务，服务器上不用安装任何东西。

## 安装与首次运行

> [!IMPORTANT]
> UESSH 目前还没有进行代码签名，第一次打开时系统会拦一下，按下面的步骤放行一次就好，之后可以正常打开。

### macOS

1. 打开下载好的 `.dmg`，把 **uessh** 拖进「应用程序」文件夹。
2. 在「应用程序」中双击打开 uessh，系统会提示「无法打开“uessh”」或「无法验证开发者」，点 **完成**（或 **好**）关掉提示。
3. 打开 **系统设置 → 隐私与安全性**，滚动到页面下方的「安全性」部分，可以看到「已阻止“uessh”以保护 Mac」的提示，点旁边的 **仍要打开**。
4. 再次确认 **仍要打开**，按要求输入登录密码或使用触控 ID，uessh 就会启动了。

之后再打开 uessh 就不会再出现提示。

<details>
<summary>没有看到「仍要打开」按钮？</summary>

- 这个按钮只会在你尝试打开 uessh 之后的一小时内出现，先按第 2 步打开一次，再去系统设置里找。
- 也可以在「终端」里执行下面的命令，去掉下载标记后直接打开：

  ```bash
  xattr -dr com.apple.quarantine /Applications/uessh.app
  ```

</details>

### Windows

安装包和便携版都需要 [Microsoft Edge WebView2 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)。如果启动时提示缺少运行时，请安装微软提供的 Evergreen Runtime，再点「重试」。离线电脑可以使用 Evergreen Standalone Installer。

- **安装包**：运行 `setup.exe`，按提示完成安装。
- **便携版**：把 `zip` 解压到任意文件夹，运行里面的 `uessh.exe`，无需安装。

如果弹出「Windows 已保护你的电脑」（SmartScreen），点 **更多信息 → 仍要运行** 即可。

## 开发

首次构建需在开发服务器的独立工作目录中，使用 Node.js 24 在 `ui/` 下依次执行 `npm ci` 和 `npm run build`，生成 `../assets/arc/index.html`，再运行 Flutter 任务。环境要求和测试方法见[贡献指引](CONTRIBUTING.md)。

## 第三方组件

- [Arc UI 官方组件库](https://uiarc.dev/)的源码和 [Elia Kuratli 的 MIT 许可证](ui/src/components/arc/LICENSE)保存在 `ui/src/components/arc/`。
- [React](https://react.dev/)、[Radix Primitives](https://www.radix-ui.com/primitives)、[Motion](https://motion.dev/)、[xterm.js](https://xtermjs.org/)、[CodeMirror](https://codemirror.net/) 和 [Hugeicons 免费图标](https://www.npmjs.com/package/@hugeicons/core-free-icons)使用 MIT 许可证。[Lucide](https://lucide.dev/license) 使用 ISC 许可证，其中部分图标沿用 MIT 许可证。具体版本见 [ui/package-lock.json](ui/package-lock.json)。
- [flutter_inappwebview](https://pub.dev/packages/flutter_inappwebview)（Apache-2.0）在 macOS 上承载 WKWebView，在 Windows 上承载 WebView2。

## 免责声明

本项目基于 GNU 通用公共许可证第 3 版（GPL-3.0）授权。我们不对其适用性、可靠性或准确性作出任何明示或暗示的保证。在法律允许的最大范围内，作者和贡献者不承担任何因使用本软件而产生的直接、间接、偶然、特殊或后果性的损害赔偿责任。

使用本项目需遵守所在地法律法规，不得进行任何侵犯第三方知识产权的行为。因使用本项目而产生的数据和缓存应在 24 小时内清除，超出 24 小时的使用需获得相关权利人的授权。

## 隐私政策

UESSH 不使用应用遥测。界面从本机加载，以下功能会按设置访问网络。

- 默认在启动并解锁后向 GitHub 查询最新版本，可在「设置 → 通用」关闭「自动检查更新」。「设置 → 关于」可以手动检查。确认更新后才下载发布包和校验文件。
- 选择国旗图标时，应用会向 ipwho.is 查询主机的公网 IP 所在地区，并缓存国旗。启用连通性检测后，应用会定时探测已保存的主机。
- 使用 AI 助手时，对话和相关工具输出会发送给你配置的服务商。MCP 服务默认关闭，开启后只监听本机回环地址，外部客户端可以按授权请求操作。
