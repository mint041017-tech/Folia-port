# folia-ios — Capacitor iOS 壳

这个目录**只放壳**：web 资源永远是工程根目录的 `dist`（即 `../dist`）。不要在这里复制 `src/`，也不要把主工程的 web 代码搬过来——单一来源是这套移植的前提（理由见 `../IOS_PORT_PLAN.md` §1、§2）。

`webDir` 指向父目录的相对路径（`../dist`），所以**必须先在工程根目录出包**，再回来 sync。

`package.json` 的 `version` 跟主工程保持一致（当前 `0.8.2-android.523`）：仓库规则是"任何可交付改动都递增版本号"，壳工程与它同批交付，不单独编号。

## 只有 Mac 上才能做的部分

```bash
# 1) 先出 iOS 用的 web 包并同步（Windows 上也能跑到 build 那步）
cd ..                    # 到仓库根（folia-android）
npm i

# 2) 回到壳工程，加 iOS 工程
cd folia-ios
npm i
npx cap add ios                     # 首次：生成 ios/，App ID = top.izuna.foliamajor

# 3) 每次改完 web 都跑：先 build 再 sync（= npm run web && cap sync ios）
npm run cap:sync

# 4) 打开 Xcode
npm run cap:open
```

## 加完 `ios/` 之后要手改的

- `ios/App/App/Info.plist`：加 `UIBackgroundModes → audio`（后台播放）；若启用本地 HTTP 音频流，再加 `NSAppTransportSecurity → NSAllowsLocalNetworking = true`。
- 写 Swift 版 `FoliaNative` 插件：**7 个方法，签名照抄** `../src/services/nativeAndroidBridge.ts` 的 `type NativePlugin`（`cookiesGetAll` / `cookiesGetBatch` / `cookiesGet` / `cookiesSet` / `cookiesRemove` / `cookiesRemoveBatch` / `httpRequest`）。
  - JS 名必须是 `FoliaNative`（`jsName` → `"FoliaNative"`）。`getPlugin()` 按 `window.Capacitor.Plugins.FoliaNative` 取，名字不对桥整体不装。
  - `WKHTTPCookieStore`（WKWebView）与 `HTTPCookieStorage`（URLSession）是两个罐，必须双向同步。
  - 不要加 `updatePlaybackState`，除非同时把 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` 写完。

完整的接手清单与验证记录见 `../IOS_HANDOVER.md` §5；决策与风险见 `../IOS_PORT_PLAN.md`。

## 为什么 `cap:*` 脚本只在这里

`cap add ios` / `cap sync ios` 会生成并写入 iOS 工程目录。放在工程根目录（`folia-android`）下会把它和 `android/` 混在同一层，而 iOS 工程必须在 macOS 上生成、且不应和安卓构建互相干扰。所以根 `package.json` 只保留 `build:capacitor:ios`（只产 web 包，跨平台可跑）。
