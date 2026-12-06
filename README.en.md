<p align="center">
  <img src="https://github.com/user-attachments/assets/b5d0e863-48be-497b-b0e9-4bd8d8ce9bf0" alt="Folia" width="100%" />
</p>

<div align="center">
<a href="https://trendshift.io/repositories/71740?utm_source=repository-badge&amp;utm_medium=badge&amp;utm_campaign=badge-repository-71740" target="_blank" rel="noopener noreferrer"><img src="https://trendshift.io/api/badge/repositories/71740" alt="chthollyphile%2Ffolia-major | Trendshift" width="250" height="55"/></a>

# Folia for Android / iOS

Lyrics Reimagined // 辞曲新境

[简体中文](README.md) | English

[![GitHub release](https://img.shields.io/github/v/release/mint041017-tech/Folia-port?label=release)](https://github.com/mint041017-tech/Folia-port/releases)
[![GitHub stars](https://img.shields.io/github/stars/mint041017-tech/Folia-port?style=social)](https://github.com/mint041017-tech/Folia-port/stargazers)
[![All Contributors](https://img.shields.io/badge/all_contributors-35-orange.svg?style=flat-square)](CONTRIBUTORS.md)

[User Guide](https://folia-site.cielaniska.top/guide/)
·
[Technical Notes](docs/technical.md)

</div>

> [!IMPORTANT]
> **This repository is an unofficial Android / iOS port of Folia and is not affiliated with the upstream author.**
>
> - Upstream project: [chthollyphile/folia-major](https://github.com/chthollyphile/folia-major)
> - This repository is an Android and iOS port and maintenance fork of the upstream project: on Android it adds a Capacitor Android container, platform bridge, background playback, lock-screen media controls, local music, and other Android features; on iOS it adds a Capacitor iOS shell with Swift native plugins, matching Android except for YouTube Music and LX Music.
> - This repository remains licensed under the upstream project's **AGPL-3.0** license. Third-party components and notices are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## About

Folia is an online music player built around full-screen, immersive lyrics. It supports NetEase Cloud Music, Kugou, QQ Music, Navidrome, and local music libraries; the desktop app also supports Bodian Music, YouTube Music, Spotify, and Qishui Music. Smart lyric matching, AI-generated color themes, and a range of full-screen lyric animations make listening feel different.

## Quick download

Current version: **0.8.2-android.534** (Android versionCode 572; the iOS shell shares the main project's version)

| Platform | Download | Notes |
| --- | --- | --- |
| **Android** | `Folia-v0.8.2-android.534-release.apk` from [latest release](https://github.com/mint041017-tech/Folia-port/releases/latest) | Android 8.0+ (arm64-v8a only); signed with this fork's keystore, so it installs over previous builds |
| **iOS** | `Folia-iOS-<version>-unsigned.ipa` from [pre-releases](https://github.com/mint041017-tech/Folia-port/releases) | iOS 16+; unsigned — sign it with AltStore, Sideloadly, or TrollStore before installing |

Android ships as a normal release (Latest) while iOS ships unsigned as pre-releases; both share the same web source and version number. Desktop builds (Windows / macOS / Linux) are not distributed here — get them from [upstream releases](https://github.com/chthollyphile/folia-major/releases/latest).

## What's new in this fork

Compared to the port base (whycfawa/folia-android 0.8.2-android.522):

**Platform upgrades**

- Capacitor 6 → 9: AGP 9.4 / Gradle 9.8 / compileSdk 37; minimum Android 8.0 (minSdk 26)

**Performance**

- Release APK 20.3 MB → 13.3 MB via R8 shrinking + resource shrinking, with keep rules preserving the Vulkan renderer and the JS bridge
- Startup logging silenced, Service Worker ready 3.8 s → 1.7 s, full-screen lyrics jank ratio 0.03%
- First-bytes pre-buffering for online music: 256 KB is fetched ahead of playback, so songs start without waiting on the remote first packet
- Media-notification artwork decoded at up to 512 px with an LRU cache; lyric stage data serialized per line to cut bridge overhead
- Safe fallback when the Vulkan pipeline is unavailable (some Adreno devices) instead of a native crash

**Experience**

- Startup transition: a smooth entrance between app open and first page, replacing the hard white-screen cut

**Distribution**

- Release builds are signed with this fork's own keystore (30-year validity); later versions install over the old one
- Version and commit hash are shown on the in-app help page; builds carry an "Unofficial build" tag — please report issues to this repository

**iOS port (new)**

- `folia-ios/` is a Capacitor iOS shell; web assets still come from the root `dist` (single source, no `src/` copy). The Swift FoliaNative plugin is split by capability into cookie/HTTP, lock screen and remote controls, local music import, system capabilities, Qishui audio decryption, and analysis models
- Background audio, safe-area handling, an iOS shell settings group, and phone rendering defaults are wired up; sources use the same registry as Android, minus YouTube Music and LX Music
- Beat and stem-separation models work on iOS: mirror downloads and local import, both verified with SHA-256 before use
- Distribution is an unsigned `.ipa`: `xcodebuild` Release output is packed into `Payload/`; sign it yourself before installing

## Showcase

![visualizer](./img/visualizer.png)

### Try it online (community build)

Try Folia in your browser: [folia-ce.cn](https://folia-ce.cn/)

> [!NOTE]
> This is a community-hosted demo, for trying Folia out only. It is deployed from [folia-ce/folia-web](https://github.com/folia-ce/folia-web) and includes the community author's own changes, so it is not identical to the official web version. Please report any issues to that community repository. For everyday use, download the desktop app or deploy your own instance.

### Selected styles

<table>
  <tr>
    <td width="50%">
      <img src="./img/preview-fume.png" alt="Fume preview" />
    </td>
    <td width="50%">
      <img src="./img/preview-lumi.png" alt="Luminous preview" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>Fume</strong></td>
    <td align="center"><strong>Luminous</strong></td>
  </tr>
  <tr>
    <td width="50%">
      <img src="./img/preview-cad.png" alt="Mindscape preview" />
    </td>
    <td width="50%">
      <img src="./img/preview-pat.png" alt="Partita preview" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>Mindscape</strong></td>
    <td align="center"><strong>Partita</strong></td>
  </tr>
  <tr>
    <td width="50%">
      <img src="./img/preview-cappella.jpg" alt="Cappella preview" />
    </td>
    <td width="50%">
      <img src="./img/preview-tilt.png" alt="Tilt preview" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>Cappella</strong></td>
    <td align="center"><strong>Tilt</strong></td>
  </tr>
    <tr>
    <td width="50%">
      <img src="./img/preview-diorama.png" alt="Diorama preview" />
    </td>
    <td width="50%">
      <img src="./img/preview-pendolo.png" alt="Pendolo preview" />
    </td>
  </tr>
  <tr>
    <td align="center"><strong>Diorama</strong></td>
    <td align="center"><strong>Pendolo</strong></td>
  </tr>
</table>

Each lyric animation has its own typography, mood, and tunable parameters, giving full-screen lyrics the richness of a lyric video while staying responsive to any window size.

## Features

| Feature | Description |
| --- | --- |
| Online search and playback | Search for songs, artists, or albums and play them; covers and lyrics load automatically. |
| Local music | Import local audio files. Folia stores the index locally and never uploads file contents. See [Local Library Management](docs/local-library-management.md) (Chinese). |
| Smart lyric matching | Local songs are matched to online lyrics and covers automatically; you can correct matches by hand. |
| Local lyric files | Loads `.lrc`, `.vtt`, `.ttml`, `.qrc`, `.yrc`, and `.krc` files with the same name in the same folder, as well as embedded LRC lyrics. Supports the enhanced word-by-word formats produced by LDDC. |
| Now Playing integration | Connects to a local [Now Playing](https://github.com/Widdit/now-playing-service/) service to take song, timeline, and lyric data from external players and drive Folia's stage view and full-screen lyrics. |
| AI themes | Generates immersive backgrounds and visual parameters from a song's mood and lyrics. |
| Multi-platform | Provides a web deployment option and supports packaged desktop distribution. |
| Mods (experimental) | Folium mods can add lyric animations, backgrounds, player-page layers, commands, and more, and can install officially verified mods from the [mod market](https://folium-compound.cielaniska.top). See [Mods](#mods-folium-v1x). |

## Get Folia

The desktop app bundles both frontend and backend, so it works right after install.

### One-click deployment (upstream)

### One-click deployment

To put the web app online quickly, follow the [Vercel deployment guide](https://folia-site.cielaniska.top/guide/deploy-vercel).

[![Deploy with Vercel](https://vercel.com/button)](https://vercel.com/new/clone?repository-url=https://github.com/chthollyphile/folia-major)

Folia also deploys to Cloudflare in one click; adapt the Vercel guide accordingly.

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/chthollyphile/folia-major)

On Vercel and Cloudflare, QQ Music no longer needs a separate, always-on API instance: set `VITE_QQ_API_BASE` to `/api/qq` and add a `QQ_SESSION_SECRET` (a server-side secret, **without the `VITE_` prefix**). This setup supports login by scanning a QR code with WeChat or mobile QQ (mobile QQ requires qq-music-api 3.3.3 or later), and you must log in before playback. On Cloudflare you can also bind a Durable Object so QQ QR login uses a long-lived connection and gains QR login with the QQ Music app. For full steps, platform differences, and troubleshooting, see the [QQ Music deployment guide](docs/qq-music-deployment.md) (Chinese).

Self-hosters can use the [Docker Compose full-stack deployment](deploy/docker/README.md). Access to local music folders requires a trusted HTTPS secure context; the deployment docs cover NAS reverse proxies and certificate requirements.

### Direct download

- **Windows / macOS / Linux**: Download the latest installers from the [Releases page](https://github.com/chthollyphile/folia-major/releases/latest).
- **Arch Linux**: Install [folia-major-bin](https://aur.archlinux.org/packages/folia-major-bin) from the AUR.
- **Flatpak**: A community-maintained third-party Flatpak is available on [Flatpark](https://flatpark.org/apps/top.izuna.foliamajor/).
- **Android**: This repository's stable APK is under [Quick download](#quick-download) and on [Releases](https://github.com/mint041017-tech/Folia-port/releases).
- **iOS**: Unsigned builds are described under [iOS](#ios-unsigned-builds) below; sign them yourself before installing.

> [!IMPORTANT]
> If GitHub Releases is slow from mainland China, download from [Quark](https://pan.quark.cn/s/6e4c6fa3bc6f) or [Baidu](https://pan.baidu.com/s/1f0x3g-8PMcNCO-TJ5z1rPw?pwd=flia) instead. These links host stable installers for Windows and Apple silicon only.

> [!WARNING]
> **Kaspersky installed, and Folia opens to a black window with a crash dialog?**
>
> Kaspersky does not recognize the unsigned `Folia.exe`, puts it in a restricted group, and its System Watcher stops the page process.
>
> Fix: in Kaspersky, add `Folia.exe` to "Trusted applications" and tick "Do not monitor application activity", then quit Folia and open it again. Moving it to the Trusted group alone does not help. See [#1346](https://github.com/chthollyphile/folia-major/issues/1346).

For Linux packages, the Wayland / Hyprland remote control window, and other desktop details, see [Technical Notes](docs/technical.md) (Chinese).

### iOS (unsigned builds)

The iOS app is a Capacitor shell: `folia-ios/` holds the shell only, the `ios/` project and `cap sync` run in that directory, and the web assets always come from the repository's `dist`. Full steps are in [folia-ios/README.md](folia-ios/README.md).

| Item | Details |
| --- | --- |
| Package | `Folia-iOS-<version>-unsigned.ipa` under Releases → Pre-releases. It is unsigned: sign it yourself with AltStore, Sideloadly, or TrollStore before installing. |
| Requirements | iOS 16 or later |
| Build environment | Xcode 27 + Node 24 (Capacitor 9): `npm run build:capacitor:ios`, then `cd folia-ios && npm run cap:sync`, then `xcodebuild` in Release for an unsigned build |
| Sources | Same registry as Android minus YouTube Music and LX Music; NetEase, Kugou, QQ, Bodian, Spotify, Qishui, Apple Music, and FnMusic are included |
| Working today | Background audio, lock-screen and remote controls, local music import, Qishui encrypted-track decryption, beat and stem-separation models, safe-area handling |
| Verification | Simulator launch and native methods pass; on-device end-to-end checks (online search playback, lock-screen artwork, file import, Qishui tracks) are still pending |

### Build from source (Android)

Requires Node 24 (Capacitor CLI), JDK 21, and Android SDK 37 (with NDK 28.2):

```bash
npm i
npm run cap:sync:android                  # build the web bundle and sync it into android/
cd android && ./gradlew assembleRelease   # point FOLIA_JAVA_HOME at JDK 21
```

- Release signing reads `android/keystore.properties` (`storeFile` / `storePassword` / `keyAlias` / `keyPassword`); without it the build produces an unsigned APK.
- Output: `android/app/build/outputs/apk/release/app-release.apk`, `arm64-v8a` only. Debug builds also include `x86_64` for emulator smoke tests.
- When releasing, bump both `version` in `package.json` and `versionCode` in `android/app/build.gradle`.

### Mobile

| Option | Details |
| --- | --- |
| **PWA (recommended)** | Deploy the web or self-hosted version, then add it to your home screen from Chrome for Android or iOS Safari to use it as a PWA. |
| **Android (this repository)** | Stable APK under [Quick download](#quick-download); see [Build from source (Android)](#build-from-source-android) to build it yourself. |
| **Other Android ports** | [maimai993/folia-sonnet](https://github.com/maimai993/folia-sonnet) · [whycfawa/folia-android](https://github.com/whycfawa/folia-android) |
| **Build it yourself (Android)** | If you are comfortable with the tooling, package the web version as an installable APK with Capacitor. See the example repository [chthollyphile/folia-sonnet](https://github.com/chthollyphile/folia-sonnet). |
| **iOS (this repository)** | Unsigned `.ipa`, see [iOS](#ios-unsigned-builds); sign it yourself before installing. |
> [!NOTE]
> Mods are experimental. Node-based mods are not available on mobile. They are off by default; turn them on in **Settings → Mods → Mod system**.

Folium is Folia's mod platform. Mods can add lyric animation modes and background types, overlay content on the player page, add buttons and markers to the progress bar, register commands and settings sections, rewrite lyrics before they are displayed, and use native capabilities such as ffmpeg through a Node entry point. Mods run as trusted code: you confirm each mod in a native window before it is enabled, and confirm again after its files change.

- **Mod market**: [folium-compound.cielaniska.top](https://folium-compound.cielaniska.top) hosts official mods and reviewed community mods. Download the zip and drag it into the Mods panel to install.
- **Verification**: Every mod in the market carries a Folium signature and shows as **Verified** after install. Early-access mods that passed only the security review show as **Preview**. Third-party mods without a signature show as **Unverified** and still work.
- **Developing and contributing**: The [mod development and contribution guide](docs/folium/contributing.md) walks from your first mod and local debugging through submitting to the market, review and signing, and publishing updates.
- **API reference**: The [Folium API reference](docs/folium/api.md) is generated from the contract file and organized by registries, contexts, events, and services.
- **Platform spec**: The [Folium spec](mods/README.md) covers manifest fields, permissions, registry semantics, events, the security model, and versioning.
- **Example mods**: The repository's [`mods/`](mods/) folder covers lyric animations, tuning, the progress bar, player-page layers, and transparent video export.

## Sync Server

Folia offers an optional official sync server, `sync-server`, that syncs appearance settings and the AI theme library across devices. You host it yourself; it suits anyone who wants their color themes on every device.

Deployment options:

- **Cloudflare Workers / D1**: Serverless, no servers to maintain. Recommended.
  [![Deploy to Cloudflare Workers](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/chthollyphile/folia-major/tree/main/sync-server)
- **Docker**: See the [Docker deployment folder](deploy/docker/README.md) for the image and Compose setup.
- **Self-hosted Node.js**: Uses SQLite; suits local machines or environments where Docker is inconvenient.

For environment variables, token setup, and deployment steps, see the [Sync Server deployment guide](https://folia-site.cielaniska.top/guide/deploy-sync). Once deployed, enter the server URL and `SYNC_TOKEN` in **Settings → Connections** to turn on sync.

## Local music and matching

Folia reads audio metadata plus lyrics and covers from the same folder, and can fill in song details from NetEase Cloud Music, QQ Music, or Kugou. Automatic matching tries NetEase, then QQ, then Kugou. When a match is wrong, you can pick another candidate, restore the local data from the first import, or merge and split artist and album entries.

For importing, rescanning, matching, entry editing, playlists, caching, and troubleshooting, see [Local Library Management](docs/local-library-management.md) (Chinese).

## Contributors

Thanks to everyone who has filed issues, reported bugs, suggested ideas, tested, or written code. Contributions are tracked under the all-contributors specification.

The list is long, so see [Contributors](CONTRIBUTORS.md).

## Legal and disclaimer

This project was developed with extensive AI assistance and may still contain subtle or hard-to-spot problems. We apologize for any inconvenience.

The project mainly showcases playback animation, interface design, and the engineering behind them. Copyright in the online streams, lyrics, album art, and other content shown in the app belongs to the respective rights holders.

This repository and its source code are for personal study, technical exchange, and non-profit testing only. Do not use them for commercial purposes. Users bear sole responsibility for any copyright dispute or other liability arising from distributing, modifying, or redistributing online resources; the developers accept no liability.

Please respect digital rights and support licensed music through official platforms whenever you can.

## Acknowledgements

Special thanks to these projects and resources:

- [chenmozhijin/LDDC](https://github.com/chenmozhijin/LDDC)
- [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced)
- [chenglou/pretext](https://github.com/chenglou/pretext)
- [MakcRe/KuGouMusicApi](https://github.com/MakcRe/KuGouMusicApi)
- [paper-design/shaders](https://github.com/paper-design/shaders)
- [yakult-green-tea/qq-music-api](https://github.com/yakult-green-tea/qq-music-api)

Folia uses the [Apple Music-like Lyrics TTML word-by-word lyrics database](https://github.com/amll-dev/amll-ttml-db) for high-quality lyric files. Thanks to its authors and contributors.

## License

Folia is open source under the `AGPL-3.0` license.
