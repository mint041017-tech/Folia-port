<p align="center">
  <img src="https://github.com/user-attachments/assets/b5d0e863-48be-497b-b0e9-4bd8d8ce9bf0" alt="Folia" width="100%" />
</p>

<div align="center">
<a href="https://trendshift.io/repositories/71740?utm_source=repository-badge&amp;utm_medium=badge&amp;utm_campaign=badge-repository-71740" target="_blank" rel="noopener noreferrer"><img src="https://trendshift.io/api/badge/repositories/71740" alt="chthollyphile%2Ffolia-major | Trendshift" width="250" height="55"/></a>

# Folia for Android / iOS

Lyrics Reimagined // 辞曲新境

简体中文 | [English](README.en.md)

[![GitHub release](https://img.shields.io/github/v/release/mint041017-tech/Folia-port?label=release)](https://github.com/mint041017-tech/Folia-port/releases)
[![GitHub stars](https://img.shields.io/github/stars/mint041017-tech/Folia-port?style=social)](https://github.com/mint041017-tech/Folia-port/stargazers)
<!-- ALL-CONTRIBUTORS-BADGE:START - Do not remove or modify this section -->
[![All Contributors](https://img.shields.io/badge/all_contributors-35-orange.svg?style=flat-square)](CONTRIBUTORS.md)
<!-- ALL-CONTRIBUTORS-BADGE:END -->

[使用指南](https://folia-site.cielaniska.top/guide/)
·
[技术说明](docs/technical.md)

</div>

> [!IMPORTANT]
> **本仓库是 Folia 的非官方 Android / iOS 移植 fork，由岁禾（Suihe）维护，与上游作者无关。**
>
> - 上游项目：[chthollyphile/folia-major](https://github.com/chthollyphile/folia-major)
> - Android 移植基础：[whycfawa/folia-android](https://github.com/whycfawa/folia-android)（本仓库在其 0.8.2-android.522 基础上继续维护）
> - 本仓库基于上游项目进行 Android 与 iOS 移植和维护：Android 侧是 Capacitor Android 容器、平台桥、后台播放、锁屏媒体控制与本地音乐；iOS 侧是 Capacitor iOS 壳与 Swift 版原生插件，能力对齐安卓，音源少 YouTube Music 与洛雪两家。
> - 本仓库仍按上游项目的 **AGPL-3.0** 许可证发布，第三方组件与许可见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

## 项目简介

Folia是一个以全屏沉浸式歌词播放为核心的在线音乐播放器，支持网易云、酷狗、QQ 音乐、Navidrome 和本地音乐库，桌面端还支持波点音乐、YouTube Music、Spotify 和汽水音乐，通过智能歌词匹配，AI生成配色主题，以及多种全屏歌词动画为用户提供独特的听歌体验。


## 快速下载

当前版本：**0.8.2-android.534**（Android 构建号 572；iOS 壳与主工程同版本）

| 平台 | 下载 | 说明 |
| --- | --- | --- |
| **Android** | [Releases 最新版](https://github.com/mint041017-tech/Folia-port/releases/latest) 里的 `Folia-v0.8.2-android.534-release.apk` | Android 8.0+（仅 arm64-v8a）；独立 keystore 签名，与旧版同签名，可直接覆盖安装 |
| **iOS** | [Releases 预发布](https://github.com/mint041017-tech/Folia-port/releases) 里的 `Folia-iOS-<版本>-unsigned.ipa` | iOS 16+；未签名，需用 AltStore / Sideloadly / TrollStore 自行签名后安装 |

Android 走正式发布（Latest），iOS 以 Pre-release 分发未签名包；两端共用同一份 web 源码与版本号。桌面端（Windows / macOS / Linux）不在本仓库分发，请到上游 [chthollyphile/folia-major/releases](https://github.com/chthollyphile/folia-major/releases/latest) 下载。

## 本版本的特性

相对移植基础版（whycfawa/folia-android 0.8.2-android.522），本版本的主要变化：

**平台升级**

- Capacitor 6 → 9：AGP 9.4 / Gradle 9.8 / compileSdk 37，最低支持 Android 8.0（minSdk 26）

**性能优化**

- 正式包体积 20.3 MB → 13.3 MB：R8 代码收缩 + 资源压缩，保留 Vulkan 渲染与 JS 桥的反射入口
- 启动日志清零、Service Worker 就绪 3.8 s → 1.7 s、全屏歌词帧抖动占比 0.03%
- 在线音乐首段字节预缓冲：切歌时先取 256 KB 到本地，起播不等远端首包
- 媒体通知封面解码限制到 512 px + LRU 缓存；歌词舞台数据按行缓存序列化，减少跨桥开销
- Vulkan 管线不可用（部分 Adreno 机型）时安全回退，不再触发原生崩溃

**体验**

- 启动过渡动画：应用打开到页面就绪之间有一段平滑的入场过渡，不再白屏硬切

**分发**

- 正式包使用独立 keystore 签名（30 年有效期），后续版本可覆盖安装
- 版本号与提交哈希写入帮助页「版本」信息，构建来源带「非官方构建」标记，问题反馈请到本仓库

**iOS 移植（新增）**

- `folia-ios/` 是 Capacitor iOS 壳，web 资源仍取自根目录的 `dist`（单源，不复制 `src/`）；Swift 版 FoliaNative 插件按能力拆成 cookie / HTTP、锁屏与线控、本地音乐导入、系统能力、汽水音频解密、分析模型六块
- 后台音频、安全区适配、iOS 外壳设置分组与手机渲染默认值已接好；音源与安卓共用同一份注册表，少 YouTube Music 与洛雪
- 智能节拍与分轨模型在 iOS 可用：支持线上镜像下载与本地导入，落盘前做 SHA-256 校验
- 分发为未签名 `.ipa`：`xcodebuild` 以 Release 出包后压成 Payload，安装前需自行签名

## 展示

![visualizer](./img/visualizer.png)

### 在线体验（社区版）

在浏览器里直接试用：[folia-ce.cn](https://folia-ce.cn/)

> [!NOTE]
> 这是社区部署的演示站，仅供体验，部署来源为 [folia-ce/folia-web](https://github.com/folia-ce/folia-web)。它包含社区作者自己的改动，与官方 Web 版并不完全一致；使用中遇到问题请反馈到该社区仓库。长期使用建议下载桌面版或自行部署。

### 部分主题预览

<table>
  <tr>
    <td width="50%">
      <img src="./img/preview-fume.png" alt="Fume 主题预览" />
    </td>
    <td width="50%">
      <img src="./img/preview-lumi.png" alt="Lumi 主题预览" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>浮名</strong></td>
    <td align="center"><strong>流光</strong></td>
  </tr>
  <tr>
    <td width="50%">
      <img src="./img/preview-cad.png" alt="Cad 主题预览" />
    </td>
    <td width="50%">
      <img src="./img/preview-pat.png" alt="Pat 主题预览" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>心象</strong></td>
    <td align="center"><strong>云阶</strong></td>
  </tr>
  <tr>
    <td width="50%">
      <img src="./img/preview-cappella.jpg" alt="群唱 主题预览" />
    </td>
    <td width="50%">
      <img src="./img/preview-tilt.png" alt="Tilt 主题预览" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>群唱</strong></td>
    <td align="center"><strong>倾诉</strong></td>
  </tr>
    <tr>
    <td width="50%">
      <img src="./img/preview-diorama.png" alt="镜台 主题预览" />
    </td>
    <td width="50%">
      <img src="./img/preview-pendolo.png" alt="时计 主题预览" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>镜台</strong></td>
    <td align="center"><strong>时计</strong></td>
  </tr>
</table>

不同的歌词动画具有不同的排版氛围和可调参数，让全屏歌词拥有如同文字PV般的丰富视觉效果，同时又能兼顾响应式布局，自动适配不同窗口尺寸。

## 核心能力

| 模块 | 说明 |
| --- | --- |
| 在线搜索与播放 | 搜索歌曲、歌手或专辑后即可播放，并自动加载相关封面与歌词。 |
| 本地音乐支持 | 可导入本地音频文件，在本地安全保存索引信息，不上传文件内容。详细用法见 [本地音乐库管理](docs/local-library-management.md)。 |
| 智能歌词匹配 | 本地歌曲可自动匹配在线歌词与封面，也支持手动修正匹配结果。 |
| 本地歌词文件识别 | 自动加载同目录同名 `.lrc`、`.vtt`、`.ttml`、`.qrc`、`.yrc`、`.krc` 歌词文件，或歌词文件内嵌 LRC 歌词。适配 LDDC 生成的增强型逐字歌词格式。 |
| Now Playing 接入 | 支持通过本机 [Now Playing](https://github.com/Widdit/now-playing-service/) 服务接入外部播放器的歌曲、时间轴与歌词信息，并驱动 Folia 的舞台视图与全屏歌词渲染。 |
| AI 主题生成 | 基于歌曲情绪与歌词内容生成沉浸式背景与视觉参数。 |
| 多端体验 | 提供 Web 部署方式，同时支持桌面端打包分发。 |
| 模组系统（实验性） | 桌面版可通过 Folium 模组添加歌词动画、背景、播放页图层、命令等，并从 [模组市场](https://folium-compound.cielaniska.top) 安装官方认证的模组。详见 [模组系统](#模组系统folium-v1x)。 |

## 获取方式

桌面版内置前后端运行环境，适合希望即装即用的用户。


### One-click deployment (upstream)

如果你希望快速上线 Web 版本，请阅读 [Vercel 一键部署指南](https://folia-site.cielaniska.top/guide/deploy-vercel) 来创建项目

[![Deploy with Vercel](https://vercel.com/button)](https://vercel.com/new/clone?repository-url=https://github.com/chthollyphile/folia-major) 

项目也支持一键部署到 Cloudflare，请参考 Vercel 的部署教程进行相应调整。

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/chthollyphile/folia-major)

Vercel 与 Cloudflare 上的 QQ 音乐不再需要额外部署一个常驻 API 实例：把 `VITE_QQ_API_BASE` 填成 `/api/qq`，再配一个 `QQ_SESSION_SECRET`（服务端密钥，**不加 `VITE_` 前缀**）即可。这种形态支持微信扫码和手机 QQ 扫码登录（手机 QQ 扫码要 qq-music-api 3.3.3 或更高版本），且播放前必须先登录；Cloudflare 上可以再绑定一个 Durable Object，让 QQ 扫码改走长连接，并多一个 QQ 音乐 App 扫码。完整步骤、平台差异和排错方法见 [QQ 音乐部署指南](docs/qq-music-deployment.md)。

自托管用户可以使用 [Docker Compose 全栈部署](deploy/docker/README.md)。本地音乐目录访问依赖可信 HTTPS 安全上下文，部署文档包含 NAS 反向代理和证书要求。

### 直接下载

- **Windows / macOS / Linux**: 最新版本的安装包请前往 [Releases 页面](https://github.com/chthollyphile/folia-major/releases/latest) 下载。
- **Arch Linux**: 可通过 AUR 获取 [folia-major-bin](https://aur.archlinux.org/packages/folia-major-bin)。
- **Flatpak**: 社区提供的第三方 flatpak，详情见 [Flatpark](https://flatpark.org/apps/top.izuna.foliamajor/)。
- **Android**: 本仓库的正式包见 [快速下载](#快速下载)，或直接去 [Releases](https://github.com/mint041017-tech/Folia-port/releases)。
- **iOS**: 未签名安装包见下方 [iOS](#ios未签名安装包)，需自行签名后安装。

> [!IMPORTANT]
> 如果国内网络从 GitHub Releases 下载较慢，可以使用 [夸克网盘](https://pan.quark.cn/s/6e4c6fa3bc6f) 或 [百度云](https://pan.baidu.com/s/1f0x3g-8PMcNCO-TJ5z1rPw?pwd=flia) 下载。网盘链接仅提供 Windows 与 Apple silicon 的正式版安装包.

> [!WARNING]
> **装了卡巴斯基，Folia 打开后是黑窗口并弹出崩溃提示？**
>
> 卡巴斯基不认识没有代码签名的 `Folia.exe`，会把它放进受限制的组，由「系统监控」拦下页面进程。
>
> 解决办法：在卡巴斯基的「受信任的应用程序」里添加 `Folia.exe`，并勾选「不监控应用程序活动」，然后退出 Folia 再重新打开。只把信任组改成「受信任」不管用。详见 [#1346](https://github.com/chthollyphile/folia-major/issues/1346)。

Linux 包、Wayland / Hyprland 遥控窗和桌面端细节见 [技术与开发说明](docs/technical.md)。

### iOS（未签名安装包）

iOS 走 Capacitor 壳：`folia-ios/` 只放壳，`ios/` 工程和 `cap sync` 都在这个目录里跑，web 资源永远是根目录 `dist` 的产物。完整步骤见 [folia-ios/README.md](folia-ios/README.md)。

| 项 | 说明 |
| --- | --- |
| 安装包 | Releases 预发布里的 `Folia-iOS-<版本>-unsigned.ipa`，未签名，需用 AltStore / Sideloadly / TrollStore 等工具自行签名后安装 |
| 系统要求 | iOS 16 及以上 |
| 构建环境 | Xcode 27 + Node 24（Capacitor 9）：`npm run build:capacitor:ios` 出 web 包，`cd folia-ios && npm run cap:sync` 同步，再用 `xcodebuild` 以 Release 出未签名包 |
| 音源 | 与安卓共用同一份注册表，少 YouTube Music 与洛雪；网易云、酷狗、QQ、波点、Spotify、汽水、Apple Music、FnMusic 都有 |
| 已实现 | 后台音频、锁屏 / 线控、本地音乐导入、汽水加密曲目解密、智能节拍与分轨模型、安全区适配 |
| 验证状态 | 模拟器启动与原生方法已通过；真机上的在线搜索播放、锁屏封面、文件导入和汽水曲目仍待验证 |

### 从源码构建（Android）

需要 Node 24（Capacitor CLI 要求）、JDK 21、Android SDK 37（含 NDK 28.2）：

```bash
npm i
npm run cap:sync:android                  # 出 web 包并同步进 android/
cd android && ./gradlew assembleRelease   # JDK 21 用 FOLIA_JAVA_HOME 传入
```

- 正式包签名读 `android/keystore.properties`（`storeFile` / `storePassword` / `keyAlias` / `keyPassword`）；缺这个文件时产出的是未签名包。
- 产物在 `android/app/build/outputs/apk/release/app-release.apk`，只带 `arm64-v8a`；调试包额外带 `x86_64`，方便模拟器冒烟测试。
- 发版时同时递增 `package.json` 的 `version` 与 `android/app/build.gradle` 的 `versionCode`，两者必须一起改。

### 移动端

| 方式 | 说明 |
| --- | --- |
| **PWA（推荐）** | 部署 Web 版本或自托管版本后，在 Chrome for Android / iOS Safari 中将网页添加到主屏幕，即可作为 PWA 应用使用。 |
| **Android（本仓库）** | 正式包见 [快速下载](#快速下载)；从源码出包见 [从源码构建（Android）](#从源码构建android)。 |
| **其它 Android 移植** | [maimai993/folia-sonnet](https://github.com/maimai993/folia-sonnet) · [whycfawa/folia-android](https://github.com/whycfawa/folia-android) |
| **自行打包（Android）** | 有一定技术基础的用户可以用 Capacitor 将 Web 版本打包为可安装的 APK，参考示范仓库 [chthollyphile/folia-sonnet](https://github.com/chthollyphile/folia-sonnet)。 |
| **iOS（本仓库）** | 未签名 `.ipa`，见 [iOS](#ios未签名安装包)，需自行签名后安装。 |
> [!NOTE]
> 模组系统是实验性功能，node模组在移动版不可用，默认关闭，需要在「设置 → 模组 → 模组系统」中开启。

Folium 是 Folia 的模组平台。模组可以添加新的歌词动画模式和背景类型、在播放页上叠加内容、给进度条加按钮和标记、注册命令与设置分区、在歌词显示前改写歌词，也可以通过 Node 入口调用 ffmpeg 等本地能力。模组以可信代码运行，每个模组在启用前都要在原生窗口中确认，文件变化后需要重新确认。

- **模组市场**：[folium-compound.cielaniska.top](https://folium-compound.cielaniska.top) 提供官方模组和经过审查的社区模组，下载 zip 后拖进模组面板即可安装。
- **官方认证**：市场里的模组都带有 Folium 签名，安装后显示「官方认证」；只通过安全审查的先行测试模组显示「先行测试」；没有签名的第三方模组显示「未验证」，同样可以使用。
- **开发与贡献**：[模组开发与贡献指南](docs/folium/contributing.md)，从写第一个模组、本地调试，到提交到模组市场、审查与签名、发布更新。
- **API 参考**：[Folium API 参考](docs/folium/api.md)，由契约文件生成的完整接口文档，按注册表、上下文、事件、服务等分类查询。
- **平台规范**：[Folium 规范](mods/README.md)，包括清单字段、权限、注册表语义、事件、安全模型与版本策略。
- **示范模组**：仓库的 [`mods/`](mods/) 目录，覆盖歌词动画、调参、进度条、播放页图层与透明视频导出。

## Sync Server

Folia 提供了可选的官方同步服务端 `sync-server`，用于在多个设备之间同步外观设置与 AI 主题库。服务端由用户自行托管，适合希望跨设备同步配色主题的用户。

支持以下部署方式：

- **Cloudflare Workers / D1**：免服务器运维的 Serverless 部署，推荐使用。
  [![Deploy to Cloudflare Workers](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/chthollyphile/folia-major/tree/main/sync-server)
- **Docker**：镜像与 Compose 入口见 [Docker 部署目录](deploy/docker/README.md)。
- **Node.js 自托管**：使用 SQLite，适合本地或不方便使用 Docker 的环境。

详细的环境变量、Token 配置与部署步骤请参阅 [Sync-Server 部署指南](https://folia-site.cielaniska.top/guide/deploy-sync)。部署完成后，在 Folia 的「设置 → 连接与集成」中填写服务端地址和 `SYNC_TOKEN` 即可启用同步。

## 本地音乐与匹配说明

Folia 会读取音频文件元数据、同目录歌词和封面，并可通过网易云、QQ 音乐或酷狗音乐补全歌曲信息。自动匹配按网易云、QQ、酷狗依次回退；匹配不准确时，可以手动选择候选、恢复首次导入的本地信息，或进一步合并、拆分艺术家与专辑实体。

完整的导入、重扫、匹配、实体编辑、歌单、缓存和故障排查说明见 [本地音乐库管理](docs/local-library-management.md)。


## 贡献者

感谢所有为本项目进行 Issue 提交、Bug 报告、想法建议、测试与代码编写的贡献者，均依据 all-contributors 规范进行统计

由于列表过长，贡献记录请见 [贡献者名单](CONTRIBUTORS.md)。

## 法律与免责声明

本项目在 AI 的广泛协助下开发，因此仍可能存在细微或不易察觉的问题。若给你带来不便，敬请理解。

本项目主要用于展示播放动效、界面设计与相关工程实现。应用中涉及的在线音乐流媒体、歌词、专辑封面及其他内容，其版权均归对应权利人所有。

本仓库及其源代码仅供个人学习、技术交流与非营利测试使用。请勿将其用于商业盈利用途。若因对在线资源的传播、加工或再分发而引发版权纠纷或其他责任，均由使用者自行承担，项目开发者不承担相关责任。

请始终尊重数字版权，并在条件允许时通过官方平台支持正版音乐。

## 致谢

特别感谢以下项目和资源：

- [chenmozhijin/LDDC](https://github.com/chenmozhijin/LDDC)
- [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced)
- [chenglou/pretext](https://github.com/chenglou/pretext)
- [MakcRe/KuGouMusicApi](https://github.com/MakcRe/KuGouMusicApi)
- [paper-design/shaders](https://github.com/paper-design/shaders)
- [yakult-green-tea/qq-music-api](https://github.com/yakult-green-tea/qq-music-api)

本项目接入了 [Apple Music-like Lyrics TTML 逐词歌词库](https://github.com/amll-dev/amll-ttml-db) 以提供高质量的歌词文件，感谢此歌词库的作者和贡献者们。

## 许可证

本项目基于 `AGPL-3.0` 许可证开源。
