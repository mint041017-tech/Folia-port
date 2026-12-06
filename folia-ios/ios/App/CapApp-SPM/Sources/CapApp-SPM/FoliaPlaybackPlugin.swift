import Capacitor
import Foundation
import MediaPlayer
import UIKit

/// 锁屏 / 控制中心 / 耳机线控：`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`。
/// 对应安卓的 `FoliaPlaybackService`（前台服务 + MediaSession）；iOS 没有前台服务，
/// 后台靠 `UIBackgroundModes: audio` + 保持活跃的 `.playback` 音频会话，这里只管元数据与遥控。
public extension FoliaNativePlugin {
    private static var remoteCommandsInstalled = false
    private static var artworkCacheUrl = ""
    private static var artworkCache: MPMediaItemArtwork?

    /// 媒体键 → JS 事件名，与安卓 `FoliaPlaybackService.emitMediaAction` 同一组 action。
    func installRemoteCommands() {
        if FoliaNativePlugin.remoteCommandsInstalled { return }
        FoliaNativePlugin.remoteCommandsInstalled = true
        let center = MPRemoteCommandCenter.shared()
        let emit: (String) -> MPRemoteCommandHandlerStatus = { [weak self] action in
            guard let self = self else { return .success }
            self.onMain {
                self.notifyListeners("mediaAction", data: ["action": action])
            }
            return .success
        }
        center.playCommand.addTarget { _ in emit("play") }
        center.pauseCommand.addTarget { _ in emit("pause") }
        center.togglePlayPauseCommand.addTarget { _ in emit("toggle") }
        center.nextTrackCommand.addTarget { _ in emit("next") }
        center.previousTrackCommand.addTarget { _ in emit("previous") }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self = self, let positionEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.onMain {
                self.notifyListeners("mediaAction", data: ["action": "seek", "position": positionEvent.positionTime * 1000])
            }
            return .success
        }
        // 这些命令安卓的 MediaSession 没有对应项，显式禁用，免得锁屏上出现按了没反应的按钮。
        [center.seekForwardCommand, center.seekBackwardCommand, center.skipForwardCommand, center.skipBackwardCommand].forEach {
            $0.isEnabled = false
        }
    }

    @objc func updatePlaybackState(_ call: CAPPluginCall) {
        let title = call.getString("title", "")
        let artist = call.getString("artist", "")
        let album = call.getString("album", "")
        let coverUrl = call.getString("coverUrl", "")
        let playing = call.getBool("playing", false)
        let positionMs = call.getDouble("position") ?? 0
        let durationMs = call.getDouble("duration") ?? 0

        onMain {
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: title.isEmpty ? "Folia" : title,
                MPMediaItemPropertyArtist: artist,
                MPMediaItemPropertyAlbumTitle: album,
                MPMediaItemPropertyPlaybackDuration: max(0, durationMs / 1000),
                MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, positionMs / 1000),
                MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            ]
            if FoliaNativePlugin.artworkCacheUrl == coverUrl, let artwork = FoliaNativePlugin.artworkCache {
                info[MPMediaItemPropertyArtwork] = artwork
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            call.resolve()
        }

        guard !coverUrl.isEmpty, coverUrl != FoliaNativePlugin.artworkCacheUrl else { return }
        loadArtwork(from: coverUrl) { artwork in
            guard let artwork = artwork else { return }
            FoliaNativePlugin.artworkCacheUrl = coverUrl
            FoliaNativePlugin.artworkCache = artwork
            self.onMain {
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }

    @objc func clearPlaybackState(_ call: CAPPluginCall) {
        FoliaNativePlugin.artworkCacheUrl = ""
        FoliaNativePlugin.artworkCache = nil
        onMain {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            call.resolve()
        }
    }

    /// 诊断报告里的播放元数据快照（安卓记录的是通知封面应用情况，iOS 没有那套，只回报当前锁屏信息）。
    @objc func getPlaybackDiagnostics(_ call: CAPPluginCall) {
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        call.resolve([
            "cover": FoliaNativePlugin.artworkCacheUrl,
            "status": info == nil ? "none" : (FoliaNativePlugin.artworkCache == nil ? "metadata-only" : "artwork"),
            "detail": "",
            "at": 0,
            "applied": FoliaNativePlugin.artworkCache != nil,
            "power": ["battery": -1, "charging": false],
        ])
    }

    /// 封面走和 `httpRequest` 同一条 URLSession，并带上 WebView 罐里的 cookie（QQ / 酷狗的封面 CDN 要登录态）。
    private func loadArtwork(from urlString: String, completion: @escaping (MPMediaItemArtwork?) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        func fetch() {
            followSession.dataTask(with: request) { data, _, error in
                guard error == nil, let data = data, let image = UIImage(data: data) else {
                    completion(nil)
                    return
                }
                // 锁屏只显示正方形缩略图，原图可能是 3000px，先缩到 600 再做 artwork，省内存。
                let side = 600.0
                let scale = min(1, side / Double(max(image.size.width, image.size.height)))
                let scaled = scale < 1
                    ? UIGraphicsImageRenderer(size: CGSize(width: image.size.width * scale, height: image.size.height * scale)).image { _ in
                        image.draw(in: CGRect(origin: .zero, size: CGSize(width: image.size.width * scale, height: image.size.height * scale)))
                    }
                    : image
                completion(MPMediaItemArtwork(boundsSize: scaled.size) { _ in scaled })
            }.resume()
        }
        onMain {
            self.cookieStore.getAllCookies { cookies in
                let matched = cookies.filter { Self.cookie($0, matches: url) }
                if !matched.isEmpty {
                    request.setValue(Self.sanitizeHeaderValue(matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")), forHTTPHeaderField: "Cookie")
                }
                fetch()
            }
        }
    }
}
