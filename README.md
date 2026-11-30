# EgressWatch

适用于 Apple Silicon Mac 的英文菜单栏工具，最低系统为 macOS 14 Sonoma。它显示本机 HTTPS 检测请求的公网出口 IP 和国家，在非美国出口或无法联网时弹出窗口并尝试 Wi-Fi 重连。主窗口、桌面卡片和原生小组件都显示公网 IP、Clash Verge 和 TUN 状态。状态区的点阵地球由公开陆地数据生成。主窗口和桌面卡片可见时，信号沿背景中的示意线路移动。开启系统的 **Reduce motion** 会显示静态背景。[Natural Earth 陆地数据](https://www.naturalearthdata.com/downloads/110m-physical-vectors/110m-land/)

![EgressWatch 主窗口，使用示例 IP 和 Wi-Fi 名称](Docs/dashboard.png)

![EgressWatch 桌面小组件预览，使用示例 IP](Docs/widget.png)

## 安装

1. 下载 [最新版 Apple Silicon 安装包](https://github.com/SpiritABC/EgressWatch/releases/latest/download/EgressWatch-arm64.zip) 并解压。
2. 把 `EgressWatch.app` 拖到「Applications」，双击打开。从菜单栏可以再次打开主窗口或退出监控。
3. 在桌面空白处点右键 →「Edit Widgets」，搜索 **EgressWatch**，选择小号或中号组件。主窗口底部的 **Desktop Card** 还可以显示一张跟随主应用实时刷新的桌面卡片。再次点击即可隐藏。
4. 需要随系统登录启动时，在主窗口勾选「Open at login」。如果系统要求批准，可在主窗口点击「Open Login Items in System Settings」，然后在系统设置中允许。

此版本使用本地 ad-hoc 签名，尚未经过 Apple 公证。如果下载版被 Gatekeeper 拦截，可以使用下方脚本从源码在自己的 Mac 构建。

## 检测间隔与手动刷新

- 公网 IP 与 Clash Verge 各有独立的检查间隔，默认只显示已保存的分钟数。点 **Edit** 后可输入 1 到 1,440 之间的整数。点 **Apply** 或按 Return 保存，**Cancel**、Esc 或关闭主窗口会放弃草稿。移开光标不会保存。公网 IP 默认 **60 分钟**，Clash Verge 默认 **1 分钟**。
- 点主窗口或桌面卡片的 **Check now**、菜单栏的 **Check Now**，即可同时检查当前出口和 Clash Verge 的运行及 TUN 状态。小号原生小组件可点刷新图标或卡片本身，中号可点 **Check now**。手动刷新优先查询 IPPure，两项定时检查各自保留下次到期时间。小组件会读取主应用刚完成的结果，避免向 IPPure 重复发起同一次查询。WidgetKit 决定原生小组件重新绘制的时间，左下角显示精确到秒的采样时间。原生小组件保留点阵地球背景，收到新结果时播放数字过渡。[Apple 的小组件动效说明](https://developer.apple.com/documentation/widgetkit/animating-data-updates-in-widgets-and-live-activities)
- 网络路径变化、Mac 唤醒及异常恢复会触发复查。保护流程有独立的复查与倒计时，调整日常检查间隔后仍能及时处理已发现的异常。

## Clash Verge 与 TUN 保护

应用检查 Clash Verge 的进程、可读取的 TUN 开关以及本机 Mihomo 控制接口返回的实时 TUN 状态。Clash 检查在本机完成，可以单独调节频率。主窗口、桌面卡片及原生小组件均显示结果，小组件使用主应用发布的状态。休眠期间主应用暂停检查，唤醒后会重新检测。

默认启用 Clash 保护。**检测到 Clash Verge 未运行或确认 TUN 已关闭**时，立即检查当前用户正在运行的 Claude Desktop 与 Claude Code，对匹配的进程发送 SIGKILL。此流程独立于公网 IP 的 Wi-Fi 重连和 10 秒倒计时，正在处理的 Claude 任务会同时中止。每次异常检测都重新核对活跃进程。控制接口无法访问、超时或返回不完整，且没有明确的关闭标记时，应用显示未确认状态并保留 Claude。可在主窗口 **Automation → Quit Claude on Clash failure** 单独关闭这项保护，继续查看状态。[Clash Verge Rev 的 TUN 开关实现](https://github.com/clash-verge-rev/clash-verge-rev/blob/v2.5.10/src/components/home/proxy-tun-card.tsx#L145-L175) · [Mihomo 控制接口](https://wiki.metacubex.one/en/api/#configs)

## IPPure 出口详情

主窗口、桌面卡片和两种尺寸的原生小组件都显示 **Type**、**City** 和 **Risk score**。类型会显示 IPPure 返回的住宅或非住宅标记。有明确的机房标记时显示 **Data center**。城市使用接口提供的名称。分数越高代表 IPPure 评估的风险越高。IPv4 返回的零分正常显示，缺失字段或无评分的 IPv6 用 **—** 表示。风险分只用于展示。[IPPure 接口](https://ippure.com/en/MyIP-Info-API) · [评分说明](https://ippure.com/en/faq)

备用检测只返回 IP 和国家时，可沿用最近 24 小时内同一 IP、同一国家的 IPPure 属性。主窗口标出原始采样时间，小组件标出缓存状态。切换到新 IP 后，详情会随新 IP 重新取得。

## 选择断网时使用的 Wi-Fi

打开 **Recovery Wi-Fi** 下拉菜单，选择 Mac 已保存的网络名。断网或检测到非美国出口时，EgressWatch 会尝试加入所选网络，并复查公网出口。选择 **Automatic** 会让 macOS 自动加入网络。新增网络后，可在下拉菜单点 **Refresh Saved Networks**。网络名称仅在本机读取。

## 版本更新

从菜单栏或主窗口的 **More Actions** 菜单选择 **Check for Updates…**。应用查询 GitHub 上的最新正式版，可以查看发布说明并下载 Apple Silicon 安装包。你也可以在更新窗口启用每日自动检查。下载完成后，退出旧版并将解压的应用替换到 **Applications**。公开版本的查询和下载均无需 GitHub 账号。

## 告警和 Claude 进程

- 每次出现非美国出口或断网时，主窗口自动弹出。应用尝试启用 Wi-Fi，加入你指定的已保存 SSID，或使用系统首选网络。密码由 macOS 管理。加入 Wi-Fi 后会重新检查公网出口。
- **公网 IP 异常时自动退出 Claude 默认关闭。** 开启后，Wi-Fi 尝试结束且复查仍异常，才开始 10 秒倒计时。期满再发起一次新的检测，确认仍异常才关闭。网络请求耗时会使实际执行晚于 10 秒。恢复美国出口、出口变为待确认或关掉开关都会取消本次倒计时。
- 点中号原生小组件或桌面卡片的 **Quit Claude** 按钮，或点小号组件的电源图标，会单独弹出确认框。点击 **Cancel** 即可返回桌面，只有点击 **Quit Claude** 才会执行本次手动退出。支持 Claude Desktop、可执行文件名为 `claude` 的 CLI、默认版本目录安装的 Claude Code，以及常见的 npm 全局安装。先请求退出，2 秒后强制结束此次选中且仍在运行的进程。
- 实时告警和重连由菜单栏应用执行。小组件优先使用主应用共享的出口快照。如果主应用已退出、快照缺失或过期，小组件可按配置的间隔独立检测。实际刷新时刻由 WidgetKit 调度。关闭主应用窗口后仍会监控，从菜单栏选择「Quit EgressWatch」会停止监控。

## 检测和数据

主应用按配置间隔查询 IPPure，后台限制会跨重启保留。收到 HTTP 429 时遵从服务方有效的 Retry-After，未提供有效时间时退避一小时。手动刷新优先查询 IPPure，并尊重服务端限流。IPPure 不可用、处于退避期或需要短时间连续复查时，使用 Cloudflare trace。定位服务都未响应时，还会请求 Apple 联网检测页面，以区分定位失败和断网。[IPPure 接口](https://ippure.com/en/MyIP-Info-API) · [Cloudflare trace](https://developers.cloudflare.com/fundamentals/reference/cdn-cgi-endpoint/)

IPPure 的公开文档没有公布每分钟额度，条款要求高频自动访问须获得授权。默认间隔相当于每台持续运行的 Mac 每天约 24 次定时查询。需要分钟级长期监控时，IPinfo Lite 可一次返回 IP 和国家。ipify 可用于频繁检测 IP 变化，再按需查国家。可选方案的额度、令牌和署名要求见[出口检测服务比较](Docs/egress-providers.md)。[IPPure 使用条款](https://ippure.com/terms-privacy)

请求使用 macOS 的 URLSession 网络配置。使用按域名或进程分流的代理时，Claude、浏览器和本工具可能走不同出口。主窗口 **More Actions** 菜单中的「IP Check Sites」提供 Net.Coffee、IPPure 和 BrowserLeaks DNS 的手动对照入口。各站点会看到发往它的公网 IP，应用在本机保存设置、最新出口快照、匹配当前出口的 IPPure 详情缓存和调度时间。小组件仅读取专用快照。

菜单栏常驻和按需打开详情的交互参考了 [Stats](https://github.com/exelban/stats)。监控逻辑和小组件以 Swift 原生实现。

## 从源码构建

在 Apple Silicon Mac 上安装 Xcode Command Line Tools，使用包含 macOS 14 或更新版 SDK 的工具链，在仓库根目录运行：

```sh
bash Scripts/test.sh
bash Scripts/build.sh
```

安装包位于 `build/EgressWatch-arm64.zip`。可选的 `bash Scripts/test.sh --live` 会额外做一次真实出口查询。测试使用模拟网络故障和倒计时，不会切换本机 Wi-Fi 或终止 Claude。可用 `SIGN_IDENTITY` 指定本地签名身份，发布包的公证需另行办理。
