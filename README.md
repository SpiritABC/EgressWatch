# EgressWatch

适用于 Apple Silicon Mac 的英文菜单栏工具，最低系统为 macOS 14 Sonoma。它显示本机 HTTPS 检测请求的公网出口 IP 和国家，在非美国出口或无法联网时弹出窗口并尝试 Wi-Fi 重连。主窗口、桌面卡片和原生小组件都突出显示公网 IP，并提供手动刷新。状态区的点阵地球由公开陆地数据生成。主窗口和桌面卡片可见时，地球缓慢转动，检测时有光带扫过球面。开启系统的 **Reduce motion** 会显示静态背景。光迹沿预设的示意路线移动。[Natural Earth 陆地数据](https://www.naturalearthdata.com/downloads/110m-physical-vectors/110m-land/)

![EgressWatch 主窗口，使用示例 IP 和 Wi-Fi 名称](Docs/dashboard.png)

![EgressWatch 桌面小组件预览，使用示例 IP](Docs/widget.png)

## 安装

1. 下载 [最新版 Apple Silicon 安装包](https://github.com/SpiritABC/EgressWatch/releases/latest/download/EgressWatch-arm64.zip) 并解压。
2. 把 `EgressWatch.app` 拖到「Applications」，双击打开。从菜单栏可以再次打开主窗口或退出监控。
3. 在桌面空白处点右键 →「Edit Widgets」，搜索 **EgressWatch**，选择小号或中号组件。主窗口底部的 **Desktop Card** 还可以显示一张跟随主应用实时刷新的桌面卡片。再次点击即可隐藏。
4. 需要随系统登录启动时，在主窗口勾选「Open at login」。如果系统要求批准，可在主窗口点击「Open Login Items in System Settings」，然后在系统设置中允许。

此版本使用本地 ad-hoc 签名，尚未经过 Apple 公证。如果下载版被 Gatekeeper 拦截，可以使用下方脚本从源码在自己的 Mac 构建。

## 检测间隔与手动刷新

- 在主窗口的 **Network → Check interval** 输入 1 到 1,440 之间的整数，按 Return 或点 **Apply** 保存。默认值为 **60 分钟**，重新打开应用会保留设置。
- 点主窗口或桌面卡片的 **Check now**、菜单栏的 **Check Now**，即可立即查询当前出口。小号原生小组件可点刷新图标或卡片本身，中号可点 **Check now**。手动刷新使用 Cloudflare 发起新请求，保留下次定时检查时间。WidgetKit 决定原生小组件重新绘制的时间，左下角显示精确到秒的采样时间。原生小组件保留点阵地球背景，收到新结果时播放数字过渡。[Apple 的小组件动效说明](https://developer.apple.com/documentation/widgetkit/animating-data-updates-in-widgets-and-live-activities)
- 网络路径变化、Mac 唤醒及异常恢复会触发复查。保护流程有独立的复查与倒计时，调整日常检查间隔后仍能及时处理已发现的异常。

## 选择断网时使用的 Wi-Fi

打开 **Recovery Wi-Fi** 下拉菜单，选择 Mac 已保存的网络名。断网或检测到非美国出口时，EgressWatch 会尝试加入所选网络，并复查公网出口。选择 **Automatic** 会让 macOS 自动加入网络。新增网络后，可在下拉菜单点 **Refresh Saved Networks**。网络名称仅在本机读取。

## 版本更新

从菜单栏或主窗口的 **More Actions** 菜单选择 **Check for Updates…**。应用查询 GitHub 上的最新正式版，可以查看发布说明并下载 Apple Silicon 安装包。你也可以在更新窗口启用每日自动检查。下载完成后，退出旧版并将解压的应用替换到 **Applications**。公开版本的查询和下载均无需 GitHub 账号。

## 告警和 Claude 进程

- 每次出现非美国出口或断网时，主窗口自动弹出。应用尝试启用 Wi-Fi，加入你指定的已保存 SSID，或使用系统首选网络。密码由 macOS 管理。加入 Wi-Fi 后会重新检查公网出口。
- **Auto-quit Claude 默认关闭。** 开启后，Wi-Fi 尝试结束且复查仍异常，才开始 10 秒倒计时。期满再发起一次新的检测，确认仍异常才关闭。网络请求耗时会使实际执行晚于 10 秒。恢复美国出口、出口变为待确认或关掉开关都会取消本次倒计时。
- 中号原生小组件和桌面卡片的 **Quit Claude…** 会单独弹出确认框。点击 **Cancel** 即可返回桌面，只有点击 **Quit Claude** 才会执行本次手动退出。支持 Claude Desktop、可执行文件名为 `claude` 的 CLI、默认版本目录安装的 Claude Code，以及常见的 npm 全局安装。先请求退出，2 秒后强制结束此次选中且仍在运行的进程。
- 实时告警和重连由菜单栏应用执行。小组件按 WidgetKit 的系统预算独立检测，定期向系统申请每小时刷新一次，采样超过 75 分钟会标为过期。关闭主应用窗口后仍会监控，从菜单栏选择「Quit EgressWatch」会停止监控。

## 检测和数据

主应用按配置间隔查询 IPPure，后台限制会跨重启保留。收到 HTTP 429 时遵从服务方有效的 Retry-After，未提供有效时间时退避一小时。手动刷新、小组件和恢复阶段的复查使用 Cloudflare trace，不增加 IPPure 查询。定位服务都未响应时，还会请求 Apple 联网检测页面，以区分定位失败和断网。[IPPure 接口](https://ippure.com/en/MyIP-Info-API) · [Cloudflare trace](https://developers.cloudflare.com/fundamentals/reference/cdn-cgi-endpoint/)

IPPure 的公开文档没有公布每分钟额度，条款要求高频自动访问须获得授权。默认间隔相当于每台持续运行的 Mac 每天约 24 次定时查询。需要分钟级长期监控时，IPinfo Lite 可一次返回 IP 和国家。ipify 可用于频繁检测 IP 变化，再按需查国家。可选方案的额度、令牌和署名要求见[出口检测服务比较](Docs/egress-providers.md)。[IPPure 使用条款](https://ippure.com/terms-privacy)

请求使用 macOS 的 URLSession 网络配置。使用按域名或进程分流的代理时，Claude、浏览器和本工具可能走不同出口。主窗口 **More Actions** 菜单中的「IP Check Sites」提供 Net.Coffee、IPPure 和 BrowserLeaks DNS 的手动对照入口。各站点会看到发往它的公网 IP，应用在本机保存设置和调度所需的时间戳。

菜单栏常驻和按需打开详情的交互参考了 [Stats](https://github.com/exelban/stats)。监控逻辑和小组件以 Swift 原生实现。

## 从源码构建

在 Apple Silicon Mac 上安装 Xcode Command Line Tools，使用包含 macOS 14 或更新版 SDK 的工具链，在仓库根目录运行：

```sh
bash Scripts/test.sh
bash Scripts/build.sh
```

安装包位于 `build/EgressWatch-arm64.zip`。可选的 `bash Scripts/test.sh --live` 会额外做一次真实出口查询。测试使用模拟网络故障和倒计时，不会切换本机 Wi-Fi 或终止 Claude。可用 `SIGN_IDENTITY` 指定本地签名身份，发布包的公证需另行办理。
