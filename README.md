# PC-MONITOR-IOS

PC Monitor 3.0 的 iOS 客户端（SwiftUI，iOS 17+，bundle id `com.pcmonitor.app`）源码，以及用 GitHub Actions（macos-15 runner）构建**未签名 IPA** 的流水线。

## 目录

- `project.yml`：XcodeGen 工程描述（版本号、bundle id、Entitlements 等）
- `PCMonitor/`：SwiftUI 源码（App / Networking / Models / Screens / Design / Clipboard / Push / Security）
- `Config/PCMonitor.entitlements`：Entitlements
- `scripts/build_ios.sh`：本地 macOS 构建脚本（可选）
- `.github/workflows/ios-build.yml`：push 到 main 自动 `xcodegen generate` → `xcodebuild`（Release / iphoneos / 无签名）→ 打 `Payload` 成 IPA → 上传 artifact 并把 IPA 回填到 `ipa/`
- `ipa/`：构建产物（未签名 IPA，需用自己的证书重签后安装）

## 最新版本

- v3.9.8（build 46）：按用户要求删除 iOS「远程」页里的「远程桌面」卡片（原来只有显示器选择与开始/停止信令、无法渲染画面的占位卡片），同时移除其页面状态与进入页面的显示器信息请求；保留音频、屏幕息屏、剪贴板同步、电源、状态卡片，灵动岛功能不变。安卓端远程桌面未改动。

- v3.9.7（build 45）：适配 iPhone Air 灵动岛与顶部安全区——新增 ActivityKit 实时活动 + Widget 扩展（PCMonitorWidgets），灵动岛收起态左侧状态波形、右侧 CPU 温度，展开态显示 CPU / 内存 / 上下行网速与报警数，锁屏同步显示监控卡片；首页设备卡片与「我的」页均可开关/立即刷新，支持退后台定时刷新与点击灵动岛跳回首页；Info.plist 增加 `NSSupportsLiveActivities` 与 `UILaunchScreen`；顺手修正 CPU 温度无数据时误显「正常」；报警页支持单条删除（右上角 ×）与清空全部（服务端已上线 DELETE /api/alarms 接口）。

- v3.9.6（build 44）：TLS 信任改为「内置 PC Monitor Local CA 锚定（pinning）」——系统评估失败时把锚定证书换成内置 CA 再评估，通过后才 useCredential（iOS 26 下系统不信任时直接放行会被 URLSession 无视并报 -1200）。服务端同期换成符合 Apple 规范的 CA+叶子证书（EKU serverAuth、CA:FALSE、有效期 397 天）。
- v3.9.5（build 43）：3.9.4 的贴底通栏导航栏并入本版；Info.plist 增加 ATS 豁免（NSAllowsArbitraryLoads / NSAllowsLocalNetworking）与 NSLocalNetworkUsageDescription；TLS 信任代理先 SecTrustEvaluateWithError 再放行自签证书，并把 NSURLError/CFStream 码与证书挑战状态附在报错文字里便于定位 -1200。
- v3.9.4（build 42）：底部导航栏从悬浮圆角胶囊改为贴底通栏实底导航栏（顶部细分隔线、等宽 6 项、点击切换）。
- v3.9.3（build 41）：去掉液态玻璃效果，卡片/底栏/页面背景改为与 Android 一致的纯色扁平样式。
- v3.9.2（build 40）：默认服务器改为 `https://pc3.3332626.xyz` 并自动迁移旧默认地址 `pc.3332626.xyz`；TLS 信任代理补 task 级回调（修复局域网自签证书直连报 TLS 错误）；远程控制新增「屏幕息屏」卡片（息屏 / 亮屏）。
- v3.7.7（build 38）：自动登录 / 刷新令牌静默轮换 / Keychain 凭据。

## 说明

- 未签名 IPA 无法直接安装，需用 Apple 开发者证书（Sideloadly / AltStore / Xcode 等）重签。
- 旧域名 `pc.3332626.xyz` 的隧道已下线，请使用 `https://pc3.3332626.xyz`。


