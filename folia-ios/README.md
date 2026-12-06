# folia-ios — Capacitor iOS 壳

这个目录**只放壳**：web 资源永远是工程根目录的 `dist`（即 `../dist`）。不要在这里复制 `src/`，也不要把主工程的 web 代码搬过来——单一来源是这套移植的前提（理由见 `../IOS_PORT_PLAN.md` §1、§2）。

`webDir` 指向父目录的相对路径（`../dist`），所以**必须先在工程根目录出包**，再回来 sync。

`package.json` 的 `version` 跟主工程保持一致（当前 `0.8.2-android.524`）：仓库规则是"任何可交付改动都递增版本号"，壳工程与它同批交付，不单独编号。

## 当前状态（2026-12-06，Mac 侧）

- `ios/` 已生成并提交进仓库（Capacitor 9：SwiftUI 入口 + SPM，`App.xcodeproj` 部署目标 iOS 16.0）。
- `FoliaNative` Swift 插件已落地：`ios/App/CapApp-SPM/Sources/CapApp-SPM/FoliaNativePlugin.swift`，7 个方法与安卓同名同形状；`WKHTTPCookieStore`（事实源）与 `HTTPCookieStorage` 双向同步。
- 注册点：同目录 `FoliaViewController` 在 `capacitorDidLoad` 里 `registerPluginInstance`；`App/CapacitorView.swift` 用它替代默认控制器。
- `Info.plist` 已加 `UIBackgroundModes: audio`；`AppDelegate` 启动即激活 `.playback` 音频会话（决策 4）。
- 已验证：`xcodebuild`（iphonesimulator）编译通过；iPhone 18 Pro 模拟器启动、加载 `dist`、`cookiesGetBatch` / `cookiesRemove` 过桥成功、8 家音源注册（无 ytm / 洛雪）。
- 未验证（需真机或手动操作）：应用内搜索走 `httpRequest` 的端到端、§6.1 后台音频两个判定点。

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
- 新方法要在 `pluginMethods` 里登记（`CAPPluginMethod(name:returnType: CAPPluginReturnPromise)`），否则 JS 调到会报 unimplemented。
- `CAPPluginCall` 的取值器：`getString` / `getBool` / `getInt` / `getDouble` / `getArray` / `getObject`（没有 `getBoolean`）。
- 不要加 `updatePlaybackState`，除非同时把 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` 写完（P2）。

完整的接手清单与验证记录见 `../IOS_HANDOVER.md`；决策与风险见 `../IOS_PORT_PLAN.md`。

## 为什么 `cap:*` 脚本只在这里

`cap add ios` / `cap sync ios` 会生成并写入 iOS 工程目录。放在工程根目录（`folia-android`）下会把它和 `android/` 混在同一层，而 iOS 工程必须在 macOS 上生成、且不应和安卓构建互相干扰。所以根 `package.json` 只保留 `build:capacitor:ios`（只产 web 包，跨平台可跑）。
