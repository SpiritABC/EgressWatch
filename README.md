# EgressWatch

适用于 Apple Silicon Mac 的英文菜单栏工具，最低系统为 macOS 14 Sonoma。它显示本机 HTTPS 检测请求的公网出口 IP 和国家，在非美国出口或无法联网时弹出窗口并尝试 Wi-Fi 重连。桌面小组件可查看最近一次检测。

## 安装

1. 下载 [EgressWatch 0.1.1 安装包](https://github.com/SpiritABC/EgressWatch/raw/refs/heads/main/Downloads/EgressWatch-arm64.zip) 并解压。
2. 把 `EgressWatch.app` 拖到「Applications」，双击打开。从菜单栏可以再次打开主窗口或退出监控。
3. 在桌面空白处点右键 →「Edit Widgets」，搜索 **EgressWatch**，选择小号或中号组件。
4. 需要随系统登录启动时，在主窗口勾选「Open at login」。如果系统要求批准，可在主窗口点击「Open Login Items in System Settings」，然后在系统设置中允许。

此版本使用本地 ad-hoc 签名，尚未经过 Apple 公证。如果下载版被 Gatekeeper 拦截，可以使用下方脚本从源码在自己的 Mac 构建。

## 告警和 Claude 进程

- 正常时每 60 秒检测一次，网络路径变更与唤醒会触发立即复查。窗口右上角也可以手动刷新。
- 每次出现非美国出口或断网时，主窗口自动弹出。应用尝试启用 Wi-Fi，加入你指定的已保存 SSID，或使用系统首选网络。密码由 macOS 管理。加入 Wi-Fi 后会重新检查公网出口。
- **「Automatically quit Claude if the problem persists」默认关闭。** 开启后，Wi-Fi 尝试结束且复查仍异常，才开始 10 秒倒计时。期满再发起一次新的检测，确认仍异常才关闭。网络请求耗时会使实际执行晚于 10 秒。恢复美国出口、出口变为待确认或关掉开关都会取消本次倒计时。
- 「Quit Claude…」可以随时手动操作，中号小组件也提供这个入口，点击后在主应用确认。支持 Claude Desktop、可执行文件名为 `claude` 的 CLI、默认版本目录安装的 Claude Code，以及常见的 npm 全局安装。先请求退出，2 秒后强制结束此次选中且仍在运行的进程。
- 实时告警和重连由菜单栏应用执行。小组件按 WidgetKit 的系统预算独立检测，显示采样时间，超过 20 分钟显示「Awaiting update」。关闭主应用窗口后仍会监控，从菜单栏选择「Quit EgressWatch」会停止监控。

## 检测和数据

首选 [IPPure 公开接口](https://ippure.com/en/MyIP-Info-API)，失败时使用 [Cloudflare trace](https://developers.cloudflare.com/fundamentals/reference/cdn-cgi-endpoint/)。若两者都没有返回 HTTP 响应，会再请求 Apple 的联网检测页面。检测服务限流、响应缺少 IP 或国家、以及单纯定位失败都会显示「Location unknown」。

请求使用 macOS 的 URLSession 网络配置。使用按域名或进程分流的代理时，Claude、浏览器和本工具可能走不同出口。主窗口的「IP Check Sites」提供 Net.Coffee、IPPure 和 BrowserLeaks DNS 的手动对照入口。各站点会看到发往它的公网 IP，应用只在本机保存用户设置。

菜单栏常驻和按需打开详情的交互参考了 [Stats](https://github.com/exelban/stats)。监控逻辑和小组件以 Swift 原生实现。

## 从源码构建

在 Apple Silicon Mac 上安装 Xcode Command Line Tools，使用包含 macOS 14 或更新版 SDK 的工具链，在仓库根目录运行：

```sh
bash Scripts/test.sh
bash Scripts/build.sh
```

安装包位于 `build/EgressWatch-arm64.zip`。可选的 `bash Scripts/test.sh --live` 会额外做一次真实出口查询。测试使用模拟网络故障和倒计时，不会切换本机 Wi-Fi 或终止 Claude。可用 `SIGN_IDENTITY` 指定本地签名身份，发布包的公证需另行办理。
