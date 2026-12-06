# Folia iOS 移植方案（决策已锁定）

> 状态：已定方案，不是可交付构建。`folia-android/` 未做任何改动，其版本号与发布规则不受本文影响。
> 依据：`folia-android/` 源码实读 + `_upstream/folia-major` 上游 README + Capacitor 9 官方升级文档 + WebKit/Apple 论坛公开缺陷记录。

## 0. 已定决策

| # | 决策 | 影响 |
|---|---|---|
| 1 | iOS 取消社区模组生态，仅保留内置 | 不注册 `FoliaModsPlugin`；`readCommunityModsEnabled` 恒 false；隐藏模组市场页。**内置音源必须走 `folium/registries/sources.ts`，这条不能动** |
| 2 | 走 Capacitor iOS | 容器层几乎零成本；原生插件层要全部用 Swift 重写 |
| 3 | 砍 Vulkan 舞台 | **零代码成本**，见 §3.1 |
| 4 | 后台音频走 WebView（方案 A） | 不引入原生 `AVAudioEngine`；效果链留在 Web Audio；硬性约束与判定点见 §6.1 |
| 5 | 不支持 YTM、不移植洛雪音源 | iOS 音源为 8 家：网易云 / QQ / 酷狗 / 汽水 / Apple Music / Spotify / 波点 / FnMusic |
| 6 | JS 单源 | `folia-ios/` 的 `webDir` 指向 `../dist`，不复制第二份 JS |

**iOS 范围基线 = Android 能力 − { 原生 Vulkan 舞台、社区模组、洛雪音源、YTM、AI 动感与分轨 }。**
其中"AI 动感与分轨"不是产品决策，是 §6.2 的平台限制；automix 的交叉淡化本身不受影响，只有 stem 分离不行。

---

## 1. 环境硬约束（先确认，否则后面全是空谈）

| 项 | 要求 | 依据 |
|---|---|---|
| Xcode | **27 或更新** | [Capacitor 9 升级指南](https://capacitorjs.com/docs/updating/9-0) |
| iOS 部署目标 | **16.0+** | 同上 |
| Node | **24+**（现有 Android 侧已经是 Node 24） | 同上 |
| Capacitor | **9.x**（与 Android 侧 `9.1.0` 对齐，不可混大版本） | `folia-android/android/variables.gradle` |
| macOS | Xcode 27 所要求的最低版本；Apple Silicon 优先（`arm64` 原生构建） | Xcode 发布说明 |
| 账号 | 付费开发者 99 USD/年（免费证书 7 天过期，装一次重签一次） | 侧载事实约束 |

> 现有链路是 Windows-only（JDK 21 / Gradle 9.8.2 / SDK 37 / NDK 28 / adb）。iOS 侧所有构建、`cap sync`、真机调试必须在 macOS + Xcode 上做；Windows 只能做 JS 与工程文件准备。

---

## 2. 工程拓扑：单 JS 源 + 独立 iOS 原生工程

推荐结构（"单开一个文件夹"落在原生工程上，不复制 JS）：

```
folia-android/                   # 仓库根（git 仓库就在这里，iOS 的东西都随它提交）
├─ src/                          # 唯一的 TS/React 源码
├─ dist/                         # FOLIA_BUILD_TARGET=capacitor 的构建产物
├─ folia-ios/                    # 新增，只放 iOS 侧
│   ├─ capacitor.config.json     # webDir: "../dist"
│   ├─ package.json              # @capacitor/core、@capacitor/ios、@capacitor/cli、splash-screen 等
│   ├─ ios/App/App.xcodeproj     # Capacitor 9 SwiftUI 入口（App.swift / CapacitorView.swift）——Mac 上 cap add 生成
│   ├─ ios/App/App/*.swift       # FoliaNative / Playback / Cookies 等自写插件
│   ├─ ios/App/App/Info.plist    # UIBackgroundModes、ATS、用途声明
│   └─ README.md                 # 构建与侧载步骤
├─ IOS_PORT_PLAN.md              # 本文件
└─ IOS_HANDOVER.md               # 交接报告（Windows 侧已完成 + Mac 接手清单）
```

为什么不让 `folia-ios/` 自带一份 `src/`：

- 上传上游合并只发生一次（`src`），不会出现两份 JS 各自漂移。
- `webDir` 指向 `../dist`，`cap sync ios` 把同一份产物拷进 Xcode 工程，两端行为天然一致。
- 代价：`folia-ios/` 单独拿出来不能构建，必须先 `npm run build:capacitor:ios`。这是可接受的一步耦合，换来长期可维护性。

构建脚本（`build:capacitor:ios` 留在仓库根 `package.json`，因为它只产 web 包、跨平台可跑；`cap add` / `cap sync` 放壳工程，因为 iOS 工程必须在 macOS 上生成）：

```json
// 仓库根 package.json
"build:capacitor:ios": "cross-env FOLIA_BUILD_TARGET=capacitor VITE_NETEASE_API_BASE=extension VITE_KUGOU_API_BASE=extension VITE_QQ_API_BASE=extension vite build"

// folia-ios/package.json（已实建，与此处一致）
"web":       "npm --prefix .. run build:capacitor:ios",
"cap:add":   "cap add ios",
"cap:sync":  "npm run web && cap sync ios",
"cap:open":  "cap open ios"
```

`folia-ios/` 已在 Windows 上建好（`package.json` / `capacitor.config.json` / `README.md` / `.gitignore`），`ios/` 目录要在 Mac 上 `npm run cap:add` 才生成。

---

## 3. 三处"看起来要改、其实不用改"的地方

### 3.1 砍 Vulkan 舞台 = 零代码成本

原生舞台本来就是 opt-in 且 Android 专属：

- `src/components/visualizer/NativeStageBridge.tsx` 开头 `if (!IS_ANDROID_WEBVIEW) return undefined;`
- 另受 `useDesktopSettingsStore.nativeStageEnabled` 控制，默认路径是 Web 渲染器。
- iOS 上 `Capacitor.getPlatform() === 'ios'`，这段判断天然为假。

所以 iOS 侧要做的事只有两件：不注册 `FoliaNativeStagePlugin`、设置页不显示"原生舞台"开关。**不需要删 `android/app/src/main/cpp/` 下的 Vulkan 工程，也不需要动 Web 渲染器。**

### 3.2 取消社区模组 = 半天工作量

- 不注册 `FoliaModsPlugin`（Android 侧的 zip 安装入口）。
- `mods/android/androidModPrefs.ts` 的 `readCommunityModsEnabled` 在 iOS 分支返回 `false`（社区模组本来就是默认关的）。
- 设置页 `settingsNavModel.ts:95` 的 `mods` 分区在 iOS 隐藏。
- **保留** `src/mods/folium/registries/sources.ts`、`sourceDtos.ts`、`sourceAdapter/`：内置九家音源全部经这里注册（`web/androidSources.ts` → `registerFoliumSource`），删掉等于删掉所有在线音源。
- 保留进度条/面板/舞台的挂载点（`FoliumProgressButtons` 等），它们在没有模组时渲染为空，改动它们只会和上游合并打架。

### 3.3 砍洛雪沙箱 = 需要单独决策（不是"砍模组"的附带项）

`src/services/onlineMusic/web/androidLx/backend.ts` 里 `load/call/search` 全部经 `FoliaLxSandbox`，洛雪音源的实现载体就是沙箱本身。iOS 上不是"顺手砍掉"，而是两条路：

- **不移植**：iOS 没有洛雪音源。这是取消社区模组之外唯一真实的音源损失。
- **移植**：不改网络层，而是往沙箱页面注入 `fetch`/`XHR` shim，把请求转成 `FoliaNative.httpRequest`（同名接口，见 §5）。可行，但要处理 `<img>`/`<script>`/WebSocket 等非 fetch 路径，属于中等风险工作。

建议首发不移植，把它列为 P5 可选。

---

## 4. JS 侧改造清单

### 4.1 构建期分叉

现状只有一处平台分支：`vite.config.ts:215` `process.env.FOLIA_BUILD_TARGET === 'capacitor'`。

**实际做法（已实现，优于本文件原来的"复制一份 iosSources.ts"）：**

- 不新建 `iosSources.ts`（复制等于两份注册表各自漂移）。而是把 `registerAndroidSources` 抽成 `registerSources(target: 'android' | 'ios')`，循环里按排除表 `continue`，导出 `registerAndroidSources` 与 `registerIOSSources`。
- 排除表放新文件 `src/services/onlineMusic/web/iosSourceFilter.ts`：`IOS_EXCLUDED_SOURCE_IDS = new Set(['ytm', 'lxmusic'])`。这样 `androidSources.ts` 的 `ANDROID_SOURCE_REGISTRARS` 与安卓逐字一致，`omniArchitecture` 的平台名计数也不变。
- `build:capacitor:ios`：不带 `node dev/android/lxSandboxAsset.mjs` 前置（那个脚本只往安卓 assets 拷洛雪沙箱）。
- 结果：iOS 注册 8 家（appleMusic / bodian / fnmusic / kugou / netease / qq / qishui / spotify），少 ytm 与 lxmusic。

### 4.2 平台判定层

`src/platform/runtime.ts` 原来只有 `isCapacitorAndroid()`。已新增（命名随仓内既有 `isIOSSafari` / `IOS_*` 风格）：

```ts
export const isCapacitorIOS = (): boolean => capacitorGlobal()?.getPlatform?.() === 'ios';
```

注意现有实现有个坑：`isCapacitorAndroid()` 里 `|| capacitor?.isNativePlatform?.() === true` 会让 **iOS 也返回 true**。已拆开，否则 iOS 会误走 Android 分支。（没有加 `isCapacitorNative`：目前没有调用方，多导出一个没人用的函数反而会被 lint 判为无用。）

### 4.3 桥门面（关键设计：同名同接口）

iOS 侧注册的 Capacitor 插件**沿用 `FoliaNative` 这个名字和完全相同的 7 个方法**：

```
cookiesGetAll / cookiesGetBatch / cookiesGet / cookiesSet / cookiesRemove / cookiesRemoveBatch / httpRequest
```

外加 Android 侧实际用到的那批：`updatePlaybackState`、`localAudioServerPort`、`registerRemoteAudio`、`setDisplayFrameRate`、`scanLocalAudio`、`pickAudioFiles`、`pickAudioFolder`、`setKeepScreenOn`、`exitApp`、`saveTextFile`、`shareTextFile`、`getPlaybackDiagnostics` 等。

这样 JS 侧 `registerPlugin<FoliaNativePlugin>('FoliaNative')` 一个都不用改，平台差异全部压在 Swift 里。代价：iOS 的 Swift 类要按 Android 的方法名和返回形状逐个对齐（`folia-android/src/services/nativeAndroidBridge.ts:92-103` 是权威签名）。

需要新增/改名的 JS 文件：

| 文件 | 处理 |
|---|---|
| `src/services/nativeAndroidBridge.ts` | 保留原文件名；内部参数化成 `installNativeBridge(target)`，导出 `installNativeAndroidBridge` / `installNativeIOSBridge`。**不新增 `nativeIosBridge.ts` 镜像**——镜像文件等于两份，违反"不许 fork" |
| `src/services/onlineMusic/web/androidBridgeFetch.ts` | **保持原名、不改**：它幂等，且只劫持 `https://folia-bridge.invalid/` 这一个内部 URL，iOS 侧同名同逻辑可直接复用 |
| `src/services/onlineMusic/web/androidSources.ts` | 抽成 `registerSources(target)`，导出 `registerAndroidSources` / `registerIOSSources`；排除表在 `iosSourceFilter.ts` |
| `src/services/androidDisplayFrameRate.ts` | iOS 侧不做帧率控制（安卓专属），保留原样 |
| `src/services/androidKeepScreenOn.ts` | iOS 版用 `UIApplication.shared.isIdleTimerDisabled` |
| `src/services/androidPhoneLayout.ts` | iOS 版用 `safeAreaInsets` + `UIWindowScene` |
| `src/services/analysis/androidModelWeights.ts` | iOS 版；若决定不做 automix，直接返回全 false |
| `src/services/onlineMusic/appleMusic/appleMusicAndroidBridge.ts` | 新增 iOS 版（MusicKit）；现有实现自带 `getPlatform() !== 'android'` 空转，iOS 上不崩 |
| `src/services/onlineMusic/fnmusic/fnmusicAndroidBridge.ts` | 直接复用（纯 fetcher），自带平台判定 |
| `src/services/onlineMusic/ytm/android/*`（11 个文件） | **不移植**（决策⑤）：整目录 iOS 不加载 |
| `src/mods/android/*`（5 个文件） | iOS 不加载；`androidModPrefs` 需要 iOS 分支常量 |

### 4.4 启动链路

`src/mods/runtime/mainWindowStart.ts` 是首屏启动链路的一部分（等音源组 3 秒、装 `lyrics.transform` / `playback.beforePlay` 钩子、恢复模组选择、拉市场更新）。iOS 上没有模组，这段需要一条短路分支：`source.start.firstScreenMs` 的等待保留（内置音源仍要等），其余模组 client 与市场直接跳过。

这是**唯一一处会改到核心启动链路**的地方，也是与上游合并最容易冲突的地方，建议用"iOS 平台判定 + 空实现"的方式包一层，而不是删代码。

---

## 5. 原生 Swift 清单（逐插件对照）

Android 侧 10 个 `@CapacitorPlugin`，iOS 侧按"必须 / 可替代 / 砍掉"三类处理。

| Android 插件 | iOS 方案 | 难度 | 备注 |
|---|---|---|---|
| `FoliaNativePlugin` cookies 六件套 | `WKHTTPCookieStore` 作单一事实源；`URLSession` 请求手工注入 `Cookie` 头 | 中 | iOS 的 `WKHTTPCookieStore` 与 `HTTPCookieStorage` 不同步，必须选一个当权威。选前者，与主 WebView 同罐 |
| `FoliaNativePlugin.httpRequest` | `URLSession` + 上面的 Cookie 注入 | 低 | 请求/响应形状照 `nativeAndroidBridge.ts:98-103` |
| 帧率四件套 | `CADisplayLink` 节流 + JS 侧 rAF 门控 | 中 | iOS 无"设置刷新率"API，只能跳过回调 |
| `scanLocalAudio` / `pickAudioFiles` / `pickAudioFolder` | `MPMediaLibrary`（系统音乐库，需用途声明）或 `UIDocumentPickerViewController(UTType.audio / .folder)` | 中 | 两条路语义不同，见 §6.3 |
| `localAudioServerPort` / `registerRemoteAudio` | 自定义 `WKURLSchemeHandler` 或极简 localhost server | **高** | 后台会挂起 app 进程，见 §7.2 |
| 播放状态四件套 / 诊断 | `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` | 中 | 23KB 的 `FoliaPlaybackService` 大部分是 Android MediaSession 样板 |
| `setKeepScreenOn` / `exitApp` / `saveTextFile` / `shareTextFile` / `moveTaskToBack` | `isIdleTimerDisabled` / `exit(0)` / `FileManager` + `UIActivityViewController` | 低 | `moveTaskToBack` iOS 无等价，空实现 |
| `getPhoneFitLayout` / `setAdaptiveLayout` / `getDisplayCutout` | `safeAreaInsets` / `UIWindowScene` | 低 | 语义可直接翻译 |
| `FoliaNativeStagePlugin` + Vulkan | **砍** | — | 本来就是 Android opt-in |
| `FoliaLxSandboxPlugin` | **砍**（首发）或 JS fetch shim | 中 | 见 §3.3 |
| `FoliaModsPlugin` | **砍** | — | 决策 1 |
| `FoliaColorOsLyricsPlugin` | **砍** | — | ColorOS 专属，iOS 无对应系统能力 |
| `FoliaAppleMusicPlugin` | MusicKit JS（需 Developer Token + MusicKit 标识符）或 hidden WKWebView 共用同一 cookie store | 中-高 | MusicKit JS 是官方正路，比 Android 的隐藏 WebView 更稳 |
| `FoliaYtmPlugin` + `YtmSignInActivity` | **砍** | — | 决策 5；`src/services/onlineMusic/ytm/android/*` 11 个文件在 iOS 不加载 |
| `FoliaQishuiAudioPlugin` | `CryptoKit` AES-CTR + 本地环回 | 中 | 纯密码学，直译即可 |
| `FoliaFnMusicPlugin` | `URLSession` | 低 | |
| `FoliaAnalysisModelsPlugin` | `FileManager` 下载/校验 + 本地 serving | 中 | 前提是决定做 automix，见 §9 |
| `FoliaPlaybackService`（23KB，前台服务） | `AVAudioSession(.playback)` + `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` + `UIBackgroundModes: audio` | 中 | 没有"前台服务"这个概念，靠音频会话保活 |
| `apkupdater`（Cordova 插件） | **砍** | — | iOS 无自更新能力，见 §8 |

---

## 6. 三处必须先在真机验证的高风险点

这三项决定方案的最终形状，**建议在 P0 就各做一个最小验证，任何一个不通都要改架构**。

### 6.1 WKWebView 的后台音频（最高风险）

- 现象：`<audio>` + `AudioContext`（`usePlaybackAudioBridge.ts` 的效果链、`playbackGraph.ts` 的连接）在 Android 上靠前台服务保活；iOS 没有这个机制。
- 已知问题：开启后台音频模式后，WKWebView 后台播放可能触发 `RBSServiceErrorDomain Code=1`（WebKit 断言失败）崩溃（[相关整理](https://www.volcengine.com/article/45249)）。缓解手段是全程保持 `AVAudioSession` 活跃、进入后台后不碰 WKWebView 的 UI 方法、同一时刻只有一个音频元素在播。
- **更深的坑**：`AudioContext` 在后台可能被挂起，EQ / ReplayGain / automix 效果链会失效——这正好是本项目的核心卖点之一。
- 两条路：
  - **A（省事）**：保持 `<audio>` 在 WKWebView 里播，接受"后台可能丢效果链、且要小心避开崩溃路径"。
  - **B（正确）**：原生 `AVAudioEngine` + `AVAudioUnitEQ` 播放，JS 只订阅播放位置与状态。这要改 `usePlaybackAudioBridge` 的位置来源，工作量 2-3 周，但后台稳定性与延迟都最好。
- **决策 4：走 A。** 不引入原生 `AVAudioEngine`，`<audio>` + `AudioContext` 原样留在 WKWebView 里。
- 随之而来的硬性约束：`Info.plist` 加 `UIBackgroundModes: audio`；`AppDelegate` 里 `AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)` + `setActive(true)`，并在整个 App 生命周期保持活跃；进后台后禁止再调会促发 WKWebView 求值/渲染的方法（含 `evaluateJavaScript`）；同一时刻只允许一个 `<audio>` 在播。
- P0 必须跑出 A 的两个判定点：① 后台连续 30 分钟不崩、不掉音；② 切后台再切回，`AudioContext.state` 仍是 `running` 且效果链仍在生效。**②不通过就要回头谈 B**——"有声音但效果全丢"对这个项目等于功能残废，比没有更糟。

### 6.2 WebGPU 在 WKWebView 里不可用（影响"智能动感模式"）

- 依据：WebKit bug 284621「WebGPU Enabled but WKWebView doesn't have GPU Access」，以及 Apple 论坛的「WebGPU for WebView on iOS not supported」。属已知缺陷，不是配置问题。
- 影响：`src/services/analysis/beatThisGpu.ts`、`htdemucsWgsl/`、`drumStem.ts`、`automix/stems.ts` 这条链在 iOS 上跑不起来；i18n 里本来就写了「需要支持 WebGPU 的显卡，节拍效果不会生效」。
- CPU 回退不存在：Android/Electron 的 CPU 路径是 `electron/analysis/worker.cjs` 里的 MNN，iOS 没有这份原生推理。
- 结论：**iOS 首发不包含智能动感模式（beat FX）与 automix 分轨**。要做只有两条路：把 ONNX 模型转 CoreML（原生插件，工作量大但性能最好），或找纯 JS/WASM 推理（性能差，不推荐）。
- 建议：P0 只验证一件事——目标 iOS 版本的 WKWebView 里 `navigator.gpu.requestAdapter()` 是否返回非空。返回 null 就按"不含 AI 动感"定方案。

### 6.3 本地音频服务的后台可靠性

- Android：`LocalAudioServer.java`（46KB）在 app 进程里跑 Range 服务，前台服务保证进程活着，`<audio>` 指向 `127.0.0.1:port`。
- iOS：app 进程进后台会被挂起，本地 server 随之停摆；`WKURLSchemeHandler` 跑在 app 进程，同样受限。
- 可选路径：
  - 本地文件 → 读进内存/临时文件 → `blob:` URL（现有 `blobUrlFromNativeAudioUrl` 已有这条能力），完全绕开 server。
  - 远程音频 → 直接给 `<audio>` 原始 URL，让 WebKit 自己的网络进程去取；需要自定义头（Referer/UA）时才走桥。
  - 兜底 → 原生 `AVPlayer`。
- 建议：iOS 侧**不移植 `LocalAudioServer`**，改用 blob + 直连 URL 的组合，把"本地 Range 服务"整块替换掉。

---

## 7. 性能还原策略

### 7.1 渲染

- 砍 Vulkan 后唯一路径是 Pixi 8 的 WebGL2（`loadPixi.ts` 已经把 `preferredFragmentPrecision` 抬到 `highp`）。WKWebView 的 WebGL2 走 Metal，是 Safari 同一套栈，性能基线不差。
- 帧率：iOS 没有改刷新率的 API，用 `CADisplayLink` 节流 + JS rAF 门控实现 30/60 档；120Hz 在 ProMotion 机型上要实测收益，默认不冲 120。
- 画布：`devicePixelRatio` 上限 2，按机型降后处理分辨率（Tempera/Sonnet 的噪声与光晕 pass 最贵）。
- 内存：WKWebView 有内存上限，纹理池与 `pixiSceneCache` 的常驻项要按机型档位收缩。

### 7.2 桥接往返

- 保持现有的批量接口（`cookiesGetBatch`、`cookiesSet` 批量）与 1.5s Cookie 缓存，不要退化成逐条调用。
- `httpRequest` 走 `URLSession`，注意 `URLSession` 的 HTTP 缓存与 `WKWebView` 的缓存是两套，封面图这类高频请求要显式走 WebView 直连，别都塞进桥。

### 7.3 启动

- iOS 没有模组，`mainWindowStart` 里等的 3 秒音源组可以按"内置音源实际注册完成"提前结束，不必等满。
- `capacitor.config` 用本地 `webDir`，首屏不依赖网络。

---

## 8. 分发与侧载

- **侧载方式决定更新机制**：Android 有 `apkupdater` 做应用内自更新，iOS 没有等价能力。
  - 免费证书：7 天重签，只能自己用。
  - 付费开发者 + AltStore/SideStore：需要重签流程，可自动化但不适合分发给别人。
  - 企业证书（299 USD/年 + D-U-N-S）：可内部分发，但有被封风险。
  - TestFlight：90 天，需要一个 App Store Connect 记录，但不需要完整审核（外部测试要简审）。
- 应用内"检查更新"只能做到**提示 + 打开下载页**，不能静默安装。这一点要在产品上接受。
- 侧载通路的利好：App Store 2.5.2（下载并执行外部代码）不再是最硬的门槛，所以洛雪沙箱、社区模组在**技术上**是可以留的——现在砍掉它们是产品选择，不是合规被迫。这条要写进决策记录，避免以后误以为"iOS 不允许"。

---

## 9. 还原度预期

| 能力 | iOS 预期 | 说明 |
|---|---|---|
| 八家内置音源（网易云/QQ/酷狗/汽水/Apple/Spotify/波点/FnMusic） | 90-100% | 桥同名同接口，搜索/播放/歌单/账号基本可全量；决策 5 已排除 YTM 与洛雪 |
| 歌词动画（全部内置样式） | 100% | 走 Web 渲染器，与桌面同一条路径 |
| 本地音乐 | 90% | 系统音乐库或文件导入，取决于选哪条路 |
| 后台播放 + 锁屏控制 | 70-90% | 走 A（决策 4）；锁屏控制靠原生 `MPRemoteCommandCenter`，与音频源无关 |
| EQ / ReplayGain / 效果链 | 前台 100%；后台取决于 §6.1 的判定点② | 效果链原样保留，不做原生重写 |
| 智能动感 / automix 分轨 | **0%** | WebGPU 不可用，无 CPU 回退；automix 交叉淡化本身不受影响 |
| 原生 Vulkan 舞台 | 0%（决策 3） | 用 WebGL2 替代 |
| 洛雪音源 | 0%（决策 5） | 见 §3.3 |
| 社区模组 | 0%（决策） | 内置音源不受影响 |
| ColorOS 歌词联动 | 0% | 无对应系统能力 |
| 应用内自更新 | 0% | 只能提示 + 跳转 |

---

## 10. 阶段与验收

| 阶段 | 内容 | 出口标准 | 估时 |
|---|---|---|---|
| P0 环境与骨架 | Mac + Xcode 27 + `cap sync ios` 跑通空壳；§6.1 后台音频与 §6.3 本地音频两项最小验证（`folia-ios/` 壳工程与 `build:capacitor:ios` 已在 Windows 上做完，此阶段只需在 Mac 上生成 `ios/` 并验证空壳） | 白屏 App 能启动、能加载 `dist`；§6.1 的两个判定点有结论 | 3-5 天 |
| P1 桥与音源 | `FoliaNative` Swift 版（cookies + httpRequest）；音源注册按 `iosSourceFilter.ts` 的排除表走（已在 Windows 上做完，此处只是 Swift 插件落地后它真正生效） | 网易云能搜索、能播、能显示歌词 | 1-2 周 |
| P2 播放与后台 | 播放状态、锁屏控制（`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`）、后台音频（方案 A）、本地音乐导入 | 锁屏能控制；切后台不断音且效果链仍在 | 1.5-2 周 |
| P3 视觉器 | WebGL2 渲染路径在真机上的帧率与内存调优；帧率档、DPR 档 | 稳定 60fps、无明显发热降频 | 1-2 周 |
| P4 其余平台 | Apple Music(MusicKit) / 汽水 / FnMusic / Spotify / 波点（YTM 与洛雪已排除） | 按优先级逐个通 | 共 3-4 周 |
| P5 打包侧载 | 签名、安装包、更新提示、README | 能在目标设备上装、能重复装 | 3-5 天 |

总量口径：

- **能日常听歌**（P0-P2 + P1 覆盖网易云/QQ/酷狗）：**3.5-5 周**（1 人，熟悉代码后）。决策 4 砍掉的正是原估算里最贵的原生音频引擎改造。
- **对齐范围基线**（P0-P5 全走完）：**约 2.5 个月**。
- **如日后要 AI 动感/分轨**：再加 **1.5-2 个月**（CoreML 独立课题）；届时还要回头重估决策 4——原生引擎与 CoreML 是同一方向的改动。

---

## 11. 决策记录与剩余待办

**已定（2026-12-05）**

1. 后台音频走 WebView（方案 A），不引入原生 `AVAudioEngine`。
2. 不支持 YTM，不移植洛雪音源。
3. JS 单源，`folia-ios/` 不自带 `src/`。
4. 取消社区模组生态、砍 Vulkan 舞台、走 Capacitor iOS、侧载分发、保证高性能。

**剩余待办（按 P0 顺序）**

1. **P0 实测 §6.1 的两个判定点。** 这是唯一可能推翻决策 4 的事项。
2. 确定侧载形态：免费证书（7 天）/ 付费开发者 + AltStore / TestFlight。三者的更新流程不同，直接决定 §8 的实现。
3. 确定 Apple Music 走 MusicKit JS 还是 hidden WKWebView（前者需 Developer Token + MusicKit 标识符）。
4. 确认目标机型下限（决定 §7 的 DPR 与后处理降级档位）。

---

## 参考

- [Capacitor 9 升级指南（Xcode 27 / iOS 16 / Node 24 / SwiftUI 入口）](https://capacitorjs.com/docs/updating/9-0)
- [WebKit bug 284621：WebGPU Enabled but WKWebView doesn't have GPU Access](https://lists.webkit.org/archives/list/webkit-unassigned@lists.webkit.org/thread/PX7JRAACHJK67GVISSW2ELHZLVFEEOOG/)
- [Apple 论坛：WebGPU for WebView on iOS not supported](https://developer.apple.com/forums/thread/781602)
- [Apple 论坛：WebGPU Enabled but WKWebView doesn't have GPU Access](https://developer.apple.com/forums/thread/770862)
- [NSAllowsLocalNetworking](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowslocalnetworking)
- [WKWebView 后台音频与 RBSServiceErrorDomain Code=1 的资料整理](https://www.volcengine.com/article/45249)
- [WebGPU 主流浏览器支持情况](https://web.dev/blog/webgpu-supported-major-browsers)