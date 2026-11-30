# EgressWatch 出口检测服务比较

按 24 小时持续运行计算，一分钟一次是每台 Mac 每天 1,440 次，五分钟一次是 288 次。网络变化、重试和独立运行的小组件还会增加请求量。多台机器共用一个 VPN 出口时，也可能共用服务商的额度。

| 方案 | 返回内容 | 接入条件与适用场景 |
| --- | --- | --- |
| ipify | 调用方公网 IPv4 或 IPv6 | 免费 IP 查询无文档所述的调用上限。`api64.ipify.org` 支持双栈，一次请求只观测所选路径。适合检测 IP 是否变化，国家需按观测到的确切 IP 另行查询。[官方说明](https://www.ipify.org/) |
| ipwho.is | 指定 IP 或调用方的 IP 和国家代码 | 支持 HTTPS，无需注册，免费额度按客户端 IP 每天 1,000 次。允许商业使用，免费层无可用性保证。适合在 IP 变化或地理缓存过期时调用。[接口文档](https://ipwhois.io/documentation) · [免费方案](https://ipwhois.io/pricing) |
| IPinfo Lite | 一次返回调用方 IP、国家代码、基础 ASN | 需账户令牌。官方说明无限制的每日及每月国家级查询，支持双栈及独立 v4/v6 地址。可将每位用户自己的令牌存入 Keychain，通过 Bearer 头发送，并按要求标注数据来源。[接口文档](https://ipinfo.io/developers/lite-api) · [身份验证](https://ipinfo.io/developers) · [署名指引](https://ipinfo.io/attribution) |
| 自行部署 Cloudflare Worker | 直接请求此 Worker 时，由边缘读取客户 IP 与国家 | 可返回 `CF-Connecting-IP` 和 `request.cf.country`，禁用共享响应缓存。Workers 免费账户每天共 100,000 次，需要维护自己的端点。[地理信息](https://developers.cloudflare.com/workers/examples/geolocation-hello-world/) · [请求头](https://developers.cloudflare.com/fundamentals/reference/http-headers/) · [账号额度](https://developers.cloudflare.com/workers/platform/limits/) |
| MaxMind GeoLite2 Country | 本地根据 IPv4 或 IPv6 查询国家 | 搭配外部 IP 查询后可在本机定位，有账户、授权和数据库更新成本。随安装包分发需要检查相应的再分发条款。适合有本地数据维护能力的版本。[GeoLite 集成与授权](https://dev.maxmind.com/geoip/geolite2-free-geolocation-data/) |

若希望免注册，建议定期用 ipify 检测 IP，按确切 IP 缓存国家，变化或缓存到期时再进行国家查询。IP 未变化时无需再次请求国家查询服务。若希望一次请求取得 IP 和国家，推荐让每位用户使用自己的 IPinfo Lite 令牌。

手动参考可以保留 IPPure 和 Cloudflare trace。IPPure 把公开接口列为 beta，接口文档没有给出高频额度。Cloudflare 将公共 `/cdn-cgi/trace` 列作排障工具。这两页均未承诺面向第三方客户端持续轮询的服务等级。[IPPure 接口](https://ippure.com/en/MyIP-Info-API) · [IPPure 使用条款](https://ippure.com/terms-privacy) · [Cloudflare trace 用途](https://developers.cloudflare.com/fundamentals/reference/cdn-cgi-endpoint/)

分域名或分应用代理可能令检测站和 Claude 走不同的出口。结果代表本次检测请求的出口，定位服务不可用时应显示待确认，并暂停依赖国家判定的自动关闭。
