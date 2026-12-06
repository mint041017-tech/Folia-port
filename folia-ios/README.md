# folia-ios — Capacitor iOS 壳

这个目录**只放壳**：web 资源永远是工程根目录的 `dist`（即 `../dist`）。不要在这里复制 `src/`，也不要把主工程的 web 代码搬过来——单一来源是这套移植的前提（理由见 `../IOS_PORT_PLAN.md` §1、§2）。

`webDir` 指向父目录的相对路径（`../dist`），所以**必须先在工程根目录出包**，再回来 sync。

`package.json` 的 `version` 跟主工程保持一致（当前 `0.8.2-android.524`）：仓库规则是"任何可交付改动都递增版本号"，壳工程与它同批交付，不单独编号。

## 当前状态（2026-12-06，Mac 侧）

- `ios/` 已生成并提交进仓库（Capacitor 9：SwiftUI 入口 + SPM，`App.xcodeproj` 部署目标 iOS 16.0）。
- `FoliaNative` Swift 插件已落地：`ios/App/CapApp-SPM/Sources/CapApp-SPM/` 下按能力拆成 `FoliaNativePlugin`（cookie / http）、`FoliaPlaybackPlugin`（锁屏 / 线控）、`FoliaLocalAudioPlugin`（本地导入）、`FoliaSystemPlugin`（常亮 / 分享 / 另存 / 各类桩）；`WKHTTPCookieStore`（事实源）与 `HTTPCookieStorage` 双向同步。
- `FoliaQishuiAudio`：`QishuiAudioDecryptor.swift` + `FoliaQishuiAudioPlugin.swift`，汽水加密音频下载解密后以文件地址播放。
- `FoliaAnalysisModels`：`FoliaAnalysisModelsPlugin.swift`，Beat This! / HTDemucs 权重的下载（镜像 + SHA-256 校验）、本地导入（.bin / .zip）与文件地址，对应安卓的同名插件。
- 注册点：同目录 `FoliaViewController` 在 `capacitorDidLoad` 里 `registerPluginInstance`；`App/CapacitorView.swift` 用它替代默认控制器。
- `Info.plist` 已加 `UIBackgroundModes: audio`；`AppDelegate` 启动即激活 `.playback` 音频会话（决策 4）。
- 已验证：`xcodebuild`（iphonesimulator）编译通过；iPhone 18 Pro 模拟器启动、加载 `dist`、原生方法全部正常响应、8 家音源注册（无 ytm / 洛雪）。
- 未验证（需真机或手动操作）：应用内搜索播放走 `httpRequest` 的端到端、锁屏按钮与封面、文件导入后的播放、汽水加密曲目、§6.1 后台音频两个判定点。

## Mac 上的日常流程

```bash
# 1) 在仓库根装依赖（需要 Node 24；本机若无可用 brew/nvm，可下载官方便携版放到 ~/.local/share）
npm ci

# 2) 回到壳工程（首次才需要 cap add）
cd folia-ios
npm install
npx cap add ios                     # 仅首次：生成 ios/，App ID = top.izuna.foliamajor

# 3) 每次改完 web 都跑：先 build 再 sync（= npm run web && cap sync ios）
npm run cap:sync

# 4) 打开 Xcode
npm run cap:open

# 5) 命令行编译（模拟器，不签名）
cd ios/App && xcodebuild -project App.xcodeproj -scheme App -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## iOS 插件的写法约定（已落地，新增方法时照做）

- Swift 文件放 `ios/App/CapApp-SPM/Sources/CapApp-SPM/`（已是 SPM 编译目标，不用改 pbxproj）；App 目标里通过 `import CapApp_SPM` 引用。
- 新方法要在 `pluginMethods` 里登记（`CAPPluginMethod(name:returnType: CAPPluginReturnPromise)`），**并且方法本身要标 `@objc`**（放在 extension 里也一样），否则 JS 调到会报 `does not respond to method call`。
- `CAPPluginCall` 的取值器：`getString` / `getBool` / `getInt` / `getDouble` / `getArray` / `getObject`（没有 `getBoolean`）；`JSArray` 元素是 `any JSValue`，取字段先 `as? [String: Any]`。
- 不要加 `updatePlaybackState`，除非同时把 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` 写完（P2）。

完整的接手清单与验证记录见 `../IOS_HANDOVER.md`；决策与风险见 `../IOS_PORT_PLAN.md`。

## 为什么 `cap:*` 脚本只在这里

`cap add ios` / `cap sync ios` 会生成并写入 iOS 工程目录。放在工程根目录（`folia-android`）下会把它和 `android/` 混在同一层，而 iOS 工程必须在 macOS 上生成、且不应和安卓构建互相干扰。所以根 `package.json` 只保留 `build:capacitor:ios`（只产 web 包，跨平台可跑）。

## 应用图标

`Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png` 是用安卓的 `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_foreground.png` 生成的：纯黑底，标志按安卓自适应图标的显示比例放大（108dp 画布只露出中间 72dp，即 1.5 倍）居中。安卓图标改了之后要重新生成这张图（1024×1024，不能带透明通道），iOS 才会和安卓保持一致。

## 未签名安装包

```bash
npm run build:capacitor:ios          # 仓库根目录
cd folia-ios && npx cap sync ios
cd ios/App && xcodebuild -project App.xcodeproj -scheme App -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath ../DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO "CODE_SIGN_IDENTITY=" build
# 产物在 ios/DerivedData/Build/Products/Release-iphoneos/App.app；放进 Payload/ 目录压缩成 .ipa 即可
```

这样得到的是没有签名的包，需要用 AltStore、Sideloadly、TrollStore 等工具自行签名后才能安装。
