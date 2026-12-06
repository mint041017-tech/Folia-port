
# iOS 移植交接报告（Windows 侧已完成部分）

日期：2026-12-05　适用仓库：`C:\Users\Administrator\Desktop\Folia-port\folia-android`（本文件与 `IOS_PORT_PLAN.md`、`folia-ios/` 都在这个仓库里，随分支一起提交）　分支：`perf/capacitor-9`
设计文档：[IOS_PORT_PLAN.md](./IOS_PORT_PLAN.md)（§0 决策、§6 风险、§10 阶段都在这份里）

---

## 0. 一句话

Windows 上能做到"不碰 Xcode 也能做完"的那部分已经做完并验证过了：**iOS 构建目标能出包、平台判定不再把 iOS 当安卓、iOS 走自己的音源注册与原生桥入口（带排除表）、`folia-ios/` 壳工程已建好**。剩下的是只能在 Mac 上做的事（Swift 插件、xcodeproj、签名、真机验证），下面按接手顺序列清楚了。

---

## 1. 边界：这台机器能做什么、不能做什么

| 能做（已在 Windows 验证） | 不能做（必须 macOS） |
|---|---|
| TS/JS 改造、`npm run typecheck`、`npm run dedicatus`、`vitest` | `npx cap add ios`、`pod install`、`xcodebuild`、真机/模拟器 |
| `npm run build:capacitor:ios` 产出 iOS 用的 web 包（已验证 303 个资源 / 23.84 MB） | Swift / Objective-C 编写与调试 |
| 桥接层与音源注册表的结构性改造、单元测试 | Info.plist / 权限 / 签名 / TestFlight 或侧载 |

硬门槛：Capacitor 9 要求 **Xcode 27 / iOS 16+ 模拟器运行时 / Node 24**；当前工程是 Java 21 + Gradle 9.8.2 + SDK 37 + NDK 28 的纯 Windows 链路，iOS 是另一条平行链路，不能共用。

---

## 2. 本次落地的改动（版本 `0.8.2-android.523` / `versionCode 561`）

| # | 文件 | 改了什么 | 为什么 |
|---|---|---|---|
| 1 | `src/platform/runtime.ts` | 重写：`isCapacitorAndroid()` 只认 `getPlatform() === 'android'`；新增 `isCapacitorIOS()` | **原实现是 bug**：`isNativePlatform() === true` 在 iOS 上也为真，导致 iOS 壳会跑全部安卓专属逻辑（原生桥、MediaStore 扫描、前台服务、模组市场） |
| 2 | `src/services/nativeAndroidBridge.ts` | `installNativeAndroidBridge` 抽成 `installNativeBridge(target)`；新增 `BridgeTarget` / `bridgeIdentity(target)`，`installCookieShim(plugin, target)` 与 `installMessageBridge(target)` 的 `chrome.runtime.id`/`version`、PONG/READY 的 `extId`/`version` 都由它取值；新增 `BRIDGE_VERSION_IOS`；导出 `installNativeIOSBridge()`；播放桥改成"插件有 `updatePlaybackState` 才装" | iOS 与安卓公用**同一份** cookie / fetch / message shim，只换平台标识与版本串。不去复制一份（复制就等于 fork 上游逻辑） |
| 3 | `src/services/onlineMusic/web/iosSourceFilter.ts` | 新增 6 行：`IOS_EXCLUDED_SOURCE_IDS = Set(['ytm','lxmusic'])` | 决策⑤（不支持 YTM、不移植洛雪）。把排除表外置，`androidSources.ts` 的注册表形态与安卓保持**逐字一致**，减少每次并上游的冲突 |
| 4 | `src/services/onlineMusic/web/androidSources.ts` | `registerAndroidSources` 抽成 `registerSources(target)`，循环里按排除表跳过；导出 `registerIOSSources()` | 同上。日志前缀由 `Android:` 改成 `${target}:` |
| 5 | `src/bootstrap.tsx` | 注册分支改为 安卓 → iOS → web 三分支 | 不接 iOS 就会掉到 `registerWebSources()`（桌面/网页那条），iOS 上要的是原生桥那条 |
| 6 | `src/index.tsx` | `isCapacitorIOS() ? installNativeIOSBridge() : installNativeAndroidBridge()` | 桥的总开关 |
| 7 | `package.json` | 新增 `build:capacitor:ios`（**只出 web 包**）；版本 `.522 → .523` | iOS 构建必须**跳过** `node dev/android/lxSandboxAsset.mjs`（那个脚本只往 `android/app/src/main/assets/` 拷洛雪沙箱，iOS 不移植洛雪，跑了反而把安卓资产带进去） |
| 8 | `android/app/build.gradle` | `versionCode 560 → 561` | 项目规则：任何可交付改动都要递增 |
| 9 | `test/unit/onlineMusic/platformNamePlaces.ts` | 登记新文件：`ytm: 1, lxmusic: 1` | `omniArchitecture.test.ts` 靠这份清单核对"平台名有没有跑到平台目录外" |
| 10 | `test/unit/platform/runtime.test.ts`（新增） | 3 例：两壳按平台名区分；只有 `isNativePlatform()` 时不判成安卓；浏览器/无 Capacitor/无 window 都为 false | 这是回归测试。这个 bug 一旦被改回来，iOS 又会去跑安卓专属逻辑，而合并时最容易顺手改回去（AGENTS.md 明确要求"补一条能抓住它的测试"） |
| 11 | `test/unit/services/nativeBridgePlatformGating.test.ts`（新增） | 4 例：iOS 壳里调安卓入口是空操作、安卓壳里调 iOS 入口是空操作、没有原生壳两者都不装、**安卓壳里调安卓入口确实装上（fetch 被替换 + `chrome.runtime.id === 'folia-native-android'`）** | 两个入口只差"接受的平台"，装错就是对着不存在的插件 API 发请求；第 4 例防"把门禁改成永不通过也照样绿" |
| 12 | `folia-ios/`（新增目录，在仓库内） | Capacitor 壳工程：`package.json`（@capacitor/core·ios·cli 9.1.0、splash-screen 9.0.2、status-bar 9.0.2、filesystem 9.0.0）、`capacitor.config.json`（`webDir: "../dist"`、appId `top.izuna.foliamajor`）、`README.md`（Mac 上的步骤）、`.gitignore` | JS 单源：壳只负责容器，web 资源始终来自仓库根的 `dist/`，不存在第二份 `src/`。`cap add ios` / `cap sync ios` 都在这个目录里跑，避免污染根目录的 `android/` 工程 |

### 关键设计取舍

- **JS 单源**：`folia-ios/` 只放 Capacitor 壳，`capacitor.config` 的 `webDir` 指向 `../dist`。不复制 `src/`。
- **不新建 `iosSources.ts`**：音源注册表只有一份，iOS 只是"少两家"。否则表一变就要改两处，违反"一个平台的规则只写一份"。
- **桥门面复用而不是复制**：`nativeAndroidBridge.ts` 保留文件名（改名会牵动 test/unit、doc 与上游对照），但内部已平台无关；这也是 §4 里"JS 业务层改动量小"能成立的原因。

---

## 3. 验证记录（可复现）

```
npm run typecheck      # 仅 2 条既有报错，见 §4.1
npm run dedicatus      # 19 条 error，与 HEAD 完全一致（stash 对照过）
npm run build:capacitor:ios   # ✓ built in 8.09s → dist/ 303 个资源 23.84 MB
npx vitest run test/unit/services/nativeAndroidBridge.test.ts \
               test/unit/services/nativeBridgePlatformGating.test.ts \
               test/unit/services/androidBridgeProxy.test.ts \
               test/unit/platform/runtime.test.ts \
               test/unit/onlineMusic/omniArchitecture.test.ts \
               test/unit/mod-system/androidModUninstall.test.ts \
               test/unit/stores/storeContract.test.ts \
               test/unit/mod-system
```

- `nativeAndroidBridge`（5 例）/ `nativeBridgePlatformGating`（4 例）/ `runtime`（3 例）/ `androidBridgeProxy` / `androidModUninstall` / `storeContract` / `test/unit/mod-system`：**通过**。
- `omniArchitecture`：仍失败 17 条，**全部是 HEAD 既有**（含 `androidSources.ts` 的 bodian 14/11、qishui 12/10、appleMusic 17/16、lxmusic 3/0）；本次新增 **0 条**。
- `foliumServicesBoundary`（D114，2 条）：**HEAD 上同样失败**（已用 `git stash push -u` 验证），与本次改动无关。
- **lint 未能运行**：`dev/dedicatus/lint/node_modules` 不存在，`npm run lint:install` 报 `npm error code EALLOWREMOTE`（"Fetching non-root packages of type remote have been disabled"）——本机无 npm registry 访问。已人工核过格式：所有改动文件 CR=0、LF、末尾有换行；`nativeAndroidBridge.ts` 保持它原本的 2 空格缩进，其余 4 空格单引号。
- 环境提示：本会话跑 vitest 必须在 danger-full-access 下，否则 `vite.config.ts` 加载时 `spawn EPERM`。
- `folia-ios/package.json` 里钉的 5 个版本已逐个对 registry 核过存在：`@capacitor/core@9.1.0`、`@capacitor/cli@9.1.0`、`@capacitor/ios@9.1.0`（当前 `latest`）、`@capacitor/filesystem@9.0.0`、`@capacitor/splash-screen@9.0.2`、`@capacitor/status-bar@9.0.2`；与 `folia-android` 已用的版本一致。

---

## 4. 已知既有问题（**不是本次引入**，需维护者定夺，我没有顺手改）

1. **typecheck 2 条 `TS2554`**：`test/unit/buildIdentity.test.ts(78,37)` 与 `vite.config.ts(192,112)` 都按 2 个参数调 `resolveBuildKind`，但 `dev/build/buildIdentity.mjs:64` 定义只收 1 个参数（`export function resolveBuildKind(env)`）。最近三次提交都在改"非官方构建"标记，属于那次改动的残留。改法二选一：给定义补第二个参数，或把两处调用改回 1 个参数。
2. **`omniArchitecture.test.ts` 的 `platformNamePlaces` 快照没随合并更新**：`androidSources.ts` 等 13 个文件共 17 行超限。要么重新生成清单，要么逐个把平台的取名移回 `sources/<id>/`。属另一件事，单独一版做。
3. **`foliumServicesBoundary` D114 2 条失败**（folium services 边界：碰了 app store 与主窗口宿主层、多建了 zustand store）。
4. **`npm run dedicatus` 19 条 error**，集中在 `androidLx/backend.ts`、`androidLx/index.ts`、`utils/buildDiagnosticReport.ts`、`stores/useDesktopSettingsStore.ts`（D131/D102/D307）。
5. **lint 环境装不上**（无 registry 访问），本机无法验证 ESLint。

一句话：这四条是分支当前的红灯，和 iOS 移植无因果关系，但会淹没 iOS 的真实回归——建议在 Mac 上接手前先用一版单独清掉，否则以后 iOS 改动混在里面分不清。

---

## 5. Mac 上接手后的第一步（按顺序）

> **进度（2026-12-06，Mac 侧，版本 `0.8.2-android.525` / `versionCode 563`）：第 1–6 步已完成，§6 的 P2（锁屏控制、本地导入）与汽水解密已落地；第 7 步待真机。详见 §8。**

1. 在仓库根（`folia-android/`）`npm i && npm run lint:install && npm run lint`（先把 §4 的红灯弄清楚）
2. 在仓库根 `npm run build:capacitor:ios` → 产出 `dist/`（iOS 壳的 web 资源就是它）
3. `cd folia-ios && npm i && npx cap add ios`（生成 `folia-ios/ios/`，App ID 用 `top.izuna.foliamajor`，`webDir` 已在 `folia-ios/capacitor.config.json` 指向 `../dist`）
4. 保持在上一步的 `folia-ios/` 目录：`npm run cap:sync`（= `npm run web` 先 build，再 `cap sync ios`，把 `../dist` 拷进 `folia-ios/ios/App/App/public/`）
5. `folia-ios/ios/App/App/Info.plist` 加：`UIBackgroundModes: [audio]`；若用本地 HTTP 音频流再加 `NSAppTransportSecurity → NSAllowsLocalNetworking = true`
6. 在 `folia-ios/ios/App/` 下写 Swift 版 `FoliaNative` 插件，**7 个方法，签名照抄** `src/services/nativeAndroidBridge.ts` 里的 `type NativePlugin`：`cookiesGetAll` / `cookiesGetBatch` / `cookiesGet` / `cookiesSet` / `cookiesRemove` / `cookiesRemoveBatch` / `httpRequest`（`httpRequest` 返回 `{status, headers?, bodyBase64?}`，用 `URLSession`）
   - ⚠️ **插件 JS 名必须是 `FoliaNative`**（`@objc(FoliaNativePlugin) public class FoliaNativePlugin: CAPPlugin, CAPBridgedPlugin`，`var jsName: String { "FoliaNative" }`）：`getPlugin()` 是按 `window.Capacitor.Plugins.FoliaNative` 取的，名字不对桥就整体不装（只在控制台留一条 `[FoliaNative] plugin missing`）。
   - ⚠️ **不要**给 iOS 插件加 `updatePlaybackState`，除非同时把 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` 那套写完——`installNativeBridge` 是"插件有这个方法才装播放桥"，加了却不实现会在锁屏推送时反复报错。
   - ⚠️ `WKHTTPCookieStore`（WKWebView）与 `HTTPCookieStorage`（URLSession）是**两个罐**，必须双向同步，否则扫码登录后原生请求不带登录态（安卓上 CookieManager 是同一个罐，所以安卓没有这层代码）
7. P0 先测 §6.1 的两个判定点（后台 30 分钟不掉音；切回来 `AudioContext.state` 仍是 `running`）——这是唯一可能推翻"后台音频走 WebView"决策的事
8. 其余插件按 §5 的对照表逐个来；优先级见 §10 的 P0→P5

---

## 6. iOS 侧还完全没做的（清单，便于排期）

- `ios/` 工程本体、`Podfile`、Xcode 签名、TestFlight 或侧载流程（`folia-ios/` 壳工程已在 Windows 上建好，`ios/` 目录要在 Mac 上 `npx cap add ios` 才生成）
- `FoliaNative` 的 Swift 实现（§5 第 6 步）
- **Apple Music**：目前 iOS 上会注册这个音源，但调用会打到插件的"非安卓直接返回"分支（请求失败）。按 `IOS_PORT_PLAN.md` §11 剩余待办第 3 条二选一：MusicKit JS，或 hidden WKWebView + `WKURLSchemeHandler` 代理（注意 iOS 只能拦自定义 scheme，拦不了 https）
- 锁屏 / 控制中心：`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`（现在 iOS 上不会装播放桥，页面照常播，只是没有锁屏控制）
- 本地音乐导入：`UIDocumentPicker` / `PHPicker`（替代 MediaStore）
- 本地 HTTP 音频流：自建（替代 46 KB 的 `LocalAudioServer.java`），需 `NSAllowsLocalNetworking`
- 汽水解密：纯 AES-CTR，`CryptoKit` 直译
- Spotify：`ASWebAuthenticationSession`（替代回环 127.0.0.1:5588）
- 明确**不做**：Vulkan 原生歌词舞台（`NativeStageBridge` 只在 `IS_ANDROID_WEBVIEW` 下启用，iOS 自动回 WebGL 路径）、社区模组、洛雪沙箱、YTM、AI 动感/分轨（WebGPU 在 WKWebView 不可用）
- 建议（不影响本次交付，别在这一版动）：`src/platform/runtime.ts` 的 `isCapacitorAndroid` 与 `src/utils/platform.ts` 的 `isAndroidNativeRuntime` 是**同一个判断的两份实现**（后者还把它冻结成模块加载期常量 `IS_ANDROID_WEBVIEW`）。这个 bug 就是"两份实现只有一份被修"的典型。已在 `runtime.ts` 里加了交叉引用注释；等 iOS 链路稳了再合并成一处（会牵动 16 个调用点 + 一个加载期常量，属于单独一版）。

---

## 7. 与设计文档的对应

- 决策与风险：`IOS_PORT_PLAN.md` §0、§6
- 每个安卓插件在 iOS 侧要换成什么：§5
- 估时口径：§10（能日常听歌 3.5-5 周 / 对齐范围基线约 2.5 个月）
- 本次改动对应 §4 "JS 改造清单" 的第 1、2、4 项中"平台判定、音源注册、桥入口"三块；**§4 里剩下的（`Info.plist`、Swift 插件、Apple Music 实现）都在 Mac 上**

---

## 8. Mac 侧进展（2026-12-06，`0.8.2-android.524` / `versionCode 562`）

§5 的第 1–6 步已在 macOS（Xcode 27.2 / iOS 27.2 模拟器 / Node 24.11）上完成，`ios/` 工程随本次提交进仓库。

| 步骤 | 状态 | 说明 |
|---|---|---|
| 1 依赖 | ✅（lint 除外） | `npm ci` 1416 包通过；`lint:install` 仍受本机 registry 策略限制，未跑 |
| 2 出包 | ✅ | `npm run build:capacitor:ios` → `dist/` 34 MB |
| 3 `cap add ios` | ✅ | 生成 `folia-ios/ios/`（Capacitor 9：SwiftUI 入口 + SPM，部署目标 iOS 16.0，App ID `top.izuna.foliamajor`） |
| 4 `cap sync` | ✅ | `../dist` 已拷进 `ios/App/App/public/` |
| 5 `Info.plist` | ✅ | `UIBackgroundModes: [audio]`；ATS 暂未加（本地 HTTP 音频流未移植） |
| 6 Swift `FoliaNative` | ✅ | 见下 |
| 7 P0 判定点 | ⏳ 需真机 | 后台 30 分钟 / `AudioContext.state` 两项 |

**Swift 插件**（`folia-ios/ios/App/CapApp-SPM/Sources/CapApp-SPM/FoliaNativePlugin.swift`，放在 SPM 目标里，不改 pbxproj）：

- 7 个方法 `cookiesGetAll` / `cookiesGetBatch` / `cookiesGet` / `cookiesSet` / `cookiesRemove` / `cookiesRemoveBatch` / `httpRequest`，参数与返回形状逐条对齐 Java 版；`jsName = "FoliaNative"`。
- Cookie 罐：`WKHTTPCookieStore`（主 WebView）是事实源；`httpRequest` 前把它镜像到 `HTTPCookieStorage.shared`，响应里的 `Set-Cookie`（多条拆行、缺 `Path` 补 `/`）同时回写两个罐。
- `httpRequest`：`URLSession`（ephemeral、无缓存），`bodyBase64` 优先于 `bodyText`，GET 允许带正文，`redirect: "manual"` 用 delegate 截住 3xx，`timeoutMs` → `timeoutInterval`，`sendCookies:false` 或显式 `Cookie` 头时不注入 WebView 登录态，非 ASCII 的 Cookie 头按 UTF-8 百分号编码。
- 注册：同文件 `FoliaViewController` 在 `capacitorDidLoad` 里 `registerPluginInstance`；`ios/App/App/CapacitorView.swift` 改用它。`AppDelegate` 启动即 `AVAudioSession(.playback)` 激活。
- **没有** `updatePlaybackState`（遵守第 6 步警告，锁屏控制留 P2）。

**验证记录**

```
cd folia-ios/ios/App && xcodebuild -project App.xcodeproj -scheme App -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build     # ✓ BUILD SUCCEEDED
xcrun simctl boot <iPhone 18 Pro> && xcrun simctl install <udid> DerivedData/.../App.app && xcrun simctl launch <udid> top.izuna.foliamajor
```

模拟器日志：`⚡️ Loading app at capacitor://localhost` → `WebView loaded` → 首屏引导页出现；`To Native -> FoliaNative cookiesGetBatch` 返回 36 组结果、`cookiesRemove` 连续过桥成功；音源注册 8 家（netease / kugou / qq / bodian / spotify / qishui / appleMusic / fnmusic，无 ytm、洛雪）。**无 `plugin missing`，桥已装上。**

**尚未验证 / 下一步**

1. 应用内搜索（走 `httpRequest`）的端到端：本会话无法驱动模拟器点击，需手动点一轮「搜索 → 播放 → 歌词」（P1 出口标准）。
2. §6.1 两个判定点必须真机。
3. `omni` 自动化里注意：`CAPPluginCall` 没有 `getBoolean`，是 `getBool`；`JSArray` 元素是 `any JSValue`，取字段要先 `as? [String: Any]`。
4. 剩余清单仍是 §6 的内容；下一块建议先做 P2 的锁屏控制（`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` + `updatePlaybackState`），然后本地音乐导入。

### 8.1 第二轮（`0.8.2-android.525`）：锁屏控制、本地导入、汽水解密

| 项 | 文件 | 说明 |
|---|---|---|
| 锁屏 / 控制中心 / 线控 | `FoliaPlaybackPlugin.swift` | `updatePlaybackState` / `clearPlaybackState`：`MPNowPlayingInfoCenter` 元数据 + 封面（带 WebView cookie 拉取，缩到 600px）；`MPRemoteCommandCenter` 的播放 / 暂停 / 切换 / 上下曲 / 拖动进度 → `mediaAction` 事件（`play` / `pause` / `toggle` / `next` / `previous` / `seek`），与安卓同名 |
| 本地音乐导入 | `FoliaLocalAudioPlugin.swift` | `pickAudioFiles` / `pickAudioFolder`（`UIDocumentPickerViewController`，可多选、文件夹递归）→ 复制进 `Documents/FoliaImported/`（文件名规则与安卓 `stableFileId` 一致）→ `url` 为 `capacitor://localhost/_capacitor_file_/<path>`（Capacitor 自带 Range）；`localAudioUrl({ref})` 播放时现拼；`deleteImportedAudio`；`scanLocalAudio` 回空、`copyLocalAudio` 回 `copied:false`、`registerRemoteAudio` 原样返回 |
| 汽水加密音频 | `QishuiAudioDecryptor.swift`、`FoliaQishuiAudioPlugin.swift` | Java 版逐行直译（spade_a 还原、mp4 表解析、AES-128-CTR 用 CommonCrypto）；`proxy` 下载 → 解密 → 写 `Caches/qishui-audio/<sha1>.flac|m4a`（512 MB 上限）→ 回文件地址；`stop` 清缓存 |
| 系统能力 | `FoliaSystemPlugin.swift` | `setKeepScreenOn`（`isIdleTimerDisabled`）、`shareTextFile`（分享面板）、`saveTextFile`（系统导出面板）、`deleteDiagnosticFiles`；`exitApp` / `moveTaskToBack` / 帧率 / 手机适配 / 挖孔 / 崩溃诊断为空结果桩（iOS 无此概念，JS 当"不可用"处理） |
| JS 接线 | `src/services/nativeLocalMusic.ts`、`localMusicService.ts`、`localLibraryAvailability.ts` | 新增 `isNativeLocalMusicRuntime`（android ∪ ios）替换 `localMusicService` 里 5 处 `isAndroidNativeRuntime()` 门禁；`nativeAudioUrlForRef` 在 iOS 走 `plugin.localAudioUrl`；导入文件夹名按平台（iOS 为「iPhone 文件导入」）；本地曲库可用性判定含 iOS |

验证：`xcodebuild`（iphonesimulator）通过；模拟器启动后 `clearPlaybackState` / `recordPlaybackHeartbeat` / `setKeepScreenOn` / `cookiesGetBatch` 全部正常响应，**无 `does not respond` / `unimplemented`**；`npm run typecheck` 仅剩 `test/unit/buildIdentity.test.ts`、`vite.config.ts` 两处与本次无关的 `@types/node` 报错；`vitest` 560/561（唯一失败项 `buildIdentity` 单独运行通过，是与本次改动无关的并发读文件问题）。

**仍未验证（需要人或真机）**：① 搜索 → 播放 → 歌词的端到端（`httpRequest`）；② 锁屏 / 控制中心按钮与封面；③ 文件选择器导入后能否播放（`_capacitor_file_` 地址在 `<audio>` 上的表现）；④ 汽水加密曲目；⑤ §6.1 后台音频两个判定点。

**未做（按 §6 优先级）**：Spotify 登录（`ASWebAuthenticationSession`）、Apple Music（需开发者 token，MusicKit 的曲目 URL 不依赖 WebView cookie）、诊断面板里的帧率 / 崩溃信息在 iOS 恒为空。

### 8.2 第三轮（`0.8.2-android.526` / `versionCode 564`）：UI 审查、功能核对、性能

**修掉的**

| 问题 | 改动 | 位置 |
|---|---|---|
| 内容压到状态栏和 Home 条底下（安卓的 WebView 本来就在状态栏下面，上游没有任何顶部留白） | 把 WebView 收进窗口安全区；窗口底色黑、状态栏浅色文字 | `FoliaViewController.viewDidLayoutSubviews`（`FoliaNativePlugin.swift`） |
| 设置里找不到「屏幕常亮」「手机适配」 | 新增「iOS 外壳」分组（两项；方向锁定依赖安卓窗口设置，不列） | `GeneralPage.tsx`、i18n `settingsHeadingIOS`（en / zh-CN / in / vi） |
| iOS 上显示桌面专属的「Always Show Window Control Buttons」 | 原生壳（安卓 ∪ iOS）不渲染 | `GeneralPage.tsx` |
| 安卓为手机降档的两个渲染默认值没覆盖 iOS | iOS 同样取 `balanced` 渲染质量、开启纹理压缩 | `lumiereTuningDefaults.ts`、`temperaTuningDefaults.ts` |

**审查后没改（需要维护者定）**

- Bravais 墙式界面在手机宽度下不适配：导航条横在屏幕中间、内容墙左右被裁。这是上游 `bravaisFrame.ts` 按帧计算的几何，手机适配的 CSS 管不到它；Grid 界面有完整的紧凑手机布局。安卓上是一样的表现，没有另开一套。
- 手机适配在 iOS 上默认关闭（与安卓、与设置文案一致）。设置 → 常规 → iOS 外壳里可以开。

**功能完整性（对照安卓逐个门禁核对）**

- 可用：在线平台、本地文件导入、汽水解密、锁屏控制、常亮、分享 / 导出、诊断报告。
- ~~iOS 没有智能节拍 / 鼓点 / 分轨调音台 / 智能动感~~：第三轮时 iOS 没有模型插件；第四轮已补上，见 §8.3。
- 不适用：模组市场、ColorOS 歌词、应用内更新（APK）、帧率 / 崩溃诊断。

**性能**：模拟器 iPhone 18 Pro 上冷启动约 12 秒到首页可交互，空闲时 App 进程约 300 MB、WebView 内容进程约 430 MB。这是模拟器数字，真机需要重测；本轮没有做 JS 侧的优化，只改了上面的两个渲染默认值。

**验证**：`tsc` 无新增报错；`vitest` i18n、常亮、store 契约 116 项通过；`dedicatus` 与上一版相比无新增问题（19 → 19，均为既有）；`xcodebuild`（iphonesimulator）通过；模拟器实拍确认状态栏、Home 条不再压内容。**未做独立子代理审查**（当前会话派不出子代理）。

**手机宽度截图脚本**：`test/manual/iosViewportAudit.mts`。在 `vite preview` 下用 390×844 视口逐页截图，`AUDIT_IOS=1` 时假装在 iOS 壳里（伪造 `webkit.messageHandlers.bridge`，每个原生调用回空结果），可以不装 App 就看 iOS 的门禁效果。运行它需要一个能把 `.mts` 跑起来的 Vite SSR runner，本轮用的是临时脚本，已删除。

### 8.3 第四轮（`0.8.2-android.527` / `versionCode 565`）：分析模型（智能节拍、鼓点、分轨调音台、智能动感）

| 项 | 文件 | 说明 |
|---|---|---|
| 模型桥 | `FoliaAnalysisModelsPlugin.swift` | 与安卓 `FoliaAnalysisModels` 同名、同方法：`present` / `url` / `download` / `verify` / `status` / `delete` / `importModels` / `dispose`，进度事件 `downloadProgress`（节流规则与安卓一致）。清单（文件名、字节数、SHA-256、三个镜像）照抄安卓 |
| 下载 | 同上 `FoliaAnalysisModelDownloader` | 按镜像顺序尝试，每个都校验字节数与 SHA-256，不过就换下一个；权重放 `Application Support/FoliaModels`，不进 iCloud 备份 |
| 本地导入 | 同上 `FoliaAnalysisModelImporter` | 系统文件选择器多选；单个 `.bin` 或装着若干 `.bin` 的 `.zip`（自己按中央目录读条目，`Compression` 解 raw DEFLATE）；每个条目边解压边算摘要，对不上清单的跳过 |
| 与安卓的一处不同 | `url` | 安卓经 127.0.0.1 回环服务把权重交给 WebView；iOS 后台会挂起 App 进程，所以直接给 `_capacitor_file_` 地址（`bridge.localURL(fromWebURL:)`），由 WebView 网络进程读文件 |
| JS 门禁 | `src/platform/runtime.ts`（新增 `hasNativeAnalysisModelBridge`）、`androidModelWeights.ts`、`modelAvailability.ts`、`beatThis.ts`、`beatThisGpu.ts`、`drumHits.ts`、`automix/stems.ts`、`stemMixerAvailability.ts`、`useSmartBeatAvailability.ts`、`buildDiagnosticReport.ts` | 模型桥的门禁从「只在安卓壳」改成「安卓或 iOS 原生壳」。别的安卓专属能力仍只认 `isCapacitorAndroid()` |
| 设置入口 | `GeneralPage.tsx`、`StoragePage.tsx` | 「iOS 外壳」分组里出现「分析模型」（下载 / 导入 / 校验）；存储页出现模型清理行 |

**更正第三轮的一处说法**：当时写「屏幕常亮在 iOS 上不生效，因为代码只找 `FoliaNative`」，这是错的——iOS 的 `setKeepScreenOn` 本来就登记在 `FoliaNative` 下，一直可用。那处改动已撤回。

**验证**：

- 把插件里不依赖 Capacitor 的部分原样抽出来在 Mac 上编译成命令行程序，用真实模型文件跑：`beat_this` 从第一个镜像下载完成，字节数 41102271、SHA-256 与清单一致；把同一文件分别做成压缩 zip、存储 zip、单个 `.bin` 导入，三种都识别为 `beat_this` 且校验通过；同字节数但内容不对的文件被拒绝，临时目录没有残留。
- 模拟器实机：应用启动后调用 `FoliaAnalysisModels present`，日志 `[Automix] models on disk at startup: beat_this no, htdemucs no`；把模型放进 App 容器后重启，变为 `beat_this yes`。
- `tsc` 无新增报错；`vitest` 相关 135 项通过（新增 iOS 平台的桥测试 2 项）；`dedicatus` 与上一版相比无新增问题（19 → 19）；lint 在改动前就有 2 万余条既有问题，本次改动涉及的文件里没有新增；`xcodebuild`（iphonesimulator）通过。**未做独立子代理审查**（当前会话派不出子代理）。

**仍未验证**：这台机器没有 Simulator.app，没法点界面，所以下面几步没有在 iOS 上走过一遍，需要真机或能操作模拟器的人确认：① 在设置里按「下载」，看进度与完成提示；② 用系统文件选择器导入；③ 下载后实际跑一次智能节拍 / 分轨，确认 WebView 能经 `_capacitor_file_` 读到权重并且 WebGPU 能跑（iOS 26 起 WKWebView 才默认开启 WebGPU）。

### 8.4 第五轮（`0.8.2-android.528` / `versionCode 566`）：性能测量

这一轮**只量了，没有改产品代码**：量下来的几处大头都在上游和安卓移植共用的逻辑里，按「不在分支里另写一套」的规矩不动；iOS 壳自己没有查到值得改的地方。留下来的是能重跑的测量脚本。

**测量结果**（Mac 上 Chromium，390×844 视口，Bravais 首页；带「模拟器」字样的来自 iPhone 18 Pro 模拟器）

| 项 | 结果 | 结论 |
|---|---|---|
| 启动（模拟器） | WebView 加载完 0.52 s，音源注册完 0.97 s，界面约 1.3–1.8 s 就绪 | 原生主线程启动期间 88% 时间空闲，原生侧不是瓶颈 |
| 启动（浏览器） | 启动到界面挂载约 1.9 s；挂载前加载脚本 9.22 MB、125 个请求；之后 6 秒内长任务 2 个共约 190 ms | 大头是 `config`（2.6 MB）和 `bootstrap`（2.4 MB）两个上游 chunk |
| 首页空闲 10 秒 | 脚本 / 任务 / 布局 / 样式耗时均约 0，JS 堆约 25 MB | 没有后台脚本在空转耗电 |
| 内存（模拟器） | App 原生进程 35.8 MB；页面进程约 257 MB，其中脚本约 45 MB，其余是渲染和图片 | 在页面进程里，由首页的图形渲染决定，不是壳的开销 |

**更正第三轮的两处说法**：「App 进程约 300 MB」是错的，那是把模拟器共享的映射也算进去的数，实际占用 35.8 MB；「启动约 12 秒」也不对，当时是按轮询间隔估的，按日志时间戳是约 2 秒。

**查过、决定不改的**：

- 空闲时有 3 个逐帧循环（歌词时钟、动画库的帧循环、帧率诊断采样），每次回调的开销接近 0，属于上游和安卓共用逻辑。
- 构建目标不能往上调：App 最低支持 iOS 16.0，现在的产物已经按 Safari 16.4 输出。
- 启动前加载的 `androidSources`（439 KB）是各平台音源的注册代码，iOS 启动也要用，不是多加载的。
- 锁屏信息每秒更新一次、安全区布局、原生请求过桥：读过后开销都很小，没有重复工作。
- 帧率上限是用户设置，默认不限，各平台一致。

**没量到的**：真实封面的体积和它占的显存。封面是离屏加载后交给图形渲染的，页面上没有图片元素，浏览器测试环境的接口也不返回真实封面，这一项要到真机或能操作模拟器的环境再看。

**工具**：`test/manual/iosPerfProfile.mts`（测量脚本）和 `test/manual/runManualScript.mjs`（跑 `.mts` 手动脚本的加载器，`iosViewportAudit.mts` 也能用它跑，不再需要临时 runner）。运行：先 `npm run build:capacitor:ios` 和 `npx vite preview --port 4173`，再 `node test/manual/runManualScript.mjs iosPerfProfile`；环境变量 `FOLIA_SUITE=grid` 换首页界面，`FOLIA_PHONE_FIT=1` 开手机适配，`FOLIA_LABEL` 给这次运行起名。

**自检**：`tsc` 无新增报错（仍是既有的 2 处）；两个新文件 lint 通过。产品代码没有改动，这版没有重新编译 iOS 工程。**未做独立子代理审查**（当前会话派不出子代理）。

### 8.5 第六轮（`0.8.2-android.529` / `versionCode 567`）：应用图标、未签名安装包

- **图标**：iOS 工程一直是 Capacitor 的默认图标。现在换成和安卓一样的黑底白色标志，由安卓的前景图生成，做法记在 `folia-ios/README.md`「应用图标」。
- **安装包**：新增未签名真机 Release 包的构建步骤（`folia-ios/README.md`「未签名安装包」）。产物 `Folia-iOS-0.8.2-android.529-unsigned.ipa`（约 14.3 MB）在仓库根的 `dist-ios/`，这个目录不进版本库。
- 启动图（`Splash.imageset`）还是 Capacitor 的默认图，没有换。
- **自检**：`xcodebuild`（iphoneos，Release，不签名）通过；包内版本 `0.8.2`（567），抽出的编译后图标与安卓一致。没有在真机上安装验证。**未做独立子代理审查**（当前会话派不出子代理）。

### 8.7 第七轮（`0.8.2-android.530` / `versionCode 568`）：仓库改名、iOS 发布到 GitHub

- **仓库改名**：GitHub 仓库从 `mint041017-tech/folia-android` 改为 `mint041017-tech/Folia-port`（与工作区同名）。分支名没改，仍是 `perf/capacitor-9`。GitHub 会对旧地址自动跳转，但不要再有人用旧名字新建仓库，否则跳转会失效。
- **应用里的项目信息同步**：帮助页的项目链接与仓库名、AI 帮助提示词里的仓库地址、应用内更新检查的仓库名、更新诊断和登录诊断里的接口地址与「新建问题」链接，一共 5 个源文件里的写死地址全部换成新仓库名（`HelpPage.tsx`、`AiHelpPromptModal.tsx`、`appUpdateClient.ts`、`appUpdateDiagnostics.ts`、`loginDiagnosticReport.ts`），另改了 `test/unit/buildIdentity.test.ts` 里的一处。诊断报告里的「构建来源」取自本地 `origin` 地址，所以本地远端也要指向新名字（已改）。
- **安卓**：这些源码改动对安卓同样生效，但**这一版没有出安卓安装包**。这台 Mac 没有 Java 和安卓 SDK，也没有发布签名的密钥库（`android/keystore.properties` 不存在）；用调试密钥签名的包无法覆盖安装现有的正式版。要出安卓包需要先补齐这两样。
- **安装包**：`Folia-iOS-0.8.2-android.530-unsigned.ipa`（未签名）。
- **自检**：`tsc` 无新增报错（仍是既有的 2 处）；`test/unit/appUpdate`、`buildIdentity`、`androidBridgeProxy` 通过。`test/unit/onlineMusic/omniArchitecture.test.ts` 有一项失败，说的是 `src/nativeBridge/api/*` 等本轮没有改动的文件里平台名出现次数超过登记数，是改动前就有的问题。`xcodebuild`（iphoneos，Release，不签名）通过。没有在真机上安装验证。**未做独立子代理审查**（当前会话派不出子代理）。
