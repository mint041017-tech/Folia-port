import Capacitor
import Foundation

/// 汽水加密音频的本地解密代理桥（`FoliaQishuiAudio`），对应安卓 `FoliaQishuiAudioPlugin` +
/// `QishuiAudioServer`。协议桥拿到带 spade_a 的加密直链时交给这里。
///
/// 安卓是起一个 127.0.0.1 的 Range 服务边下边解密；iOS 这里一次把整首下载、解密、落到缓存文件，
/// 再把文件的 `_capacitor_file_` 地址交给 `<audio>`（见 `FoliaLocalAudioPlugin.swift` 的说明）。
/// 拿不到密钥或解密失败时 reject，JS 侧继续退回试听片段 —— 与安卓一致。
@objc(FoliaQishuiAudioPlugin)
public class FoliaQishuiAudioPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FoliaQishuiAudioPlugin"
    public let jsName = "FoliaQishuiAudio"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "proxy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise),
    ]

    private static let userAgent = "Folia/0.7.20 (Qishui audio proxy)"
    private static let cdnHostHints = ["qishui.com", "byteimg.com", "douyin", "bytedance"]
    /// 解密文件缓存上限；超过就按修改时间从旧到新删（安卓是内存缓存，这里是磁盘）。
    private static let cacheMaxBytes = 512 * 1024 * 1024

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    private static var cacheDirectory: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("qishui-audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @objc func proxy(_ call: CAPPluginCall) {
        guard let url = call.getString("url"), !url.isEmpty, let target = URL(string: url) else {
            call.reject("url is required")
            return
        }
        let auth = call.getString("auth", "")
        guard !auth.isEmpty else {
            call.reject("auth is required")
            return
        }

        var request = URLRequest(url: target)
        request.setValue(FoliaQishuiAudioPlugin.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(Self.referer(for: target), forHTTPHeaderField: "Referer")
        request.timeoutInterval = 60

        // 先看缓存：同一首重复播放不再下载解密一遍。
        let key = QishuiAudioDecryptor.cacheKey(url, auth)
        if let cached = Self.cachedFile(forKey: key) {
            call.resolve(["url": Self.webUrl(for: cached)])
            return
        }

        session.dataTask(with: request) { data, response, error in
            if let error = error {
                call.reject("Qishui audio fetch failed: \(error.localizedDescription)", nil, error)
                return
            }
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode), let data = data, !data.isEmpty else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                call.reject("Qishui audio fetch failed: HTTP \(status)")
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try QishuiAudioDecryptor.decrypt([UInt8](data), spadeA: auth)
                    let file = Self.cacheDirectory.appendingPathComponent("\(key).\(result.flac ? "flac" : "m4a")")
                    try Data(result.buffer).write(to: file, options: .atomic)
                    Self.pruneCache()
                    call.resolve(["url": Self.webUrl(for: file)])
                } catch {
                    call.reject("Qishui audio decrypt failed: \(error.localizedDescription)", nil, error)
                }
            }
        }.resume()
    }

    @objc func stop(_ call: CAPPluginCall) {
        stopServer()
        call.resolve()
    }

    /// iOS 没有常驻服务，这里只清掉磁盘缓存（安卓的 stop 是关掉回环服务器）。
    private func stopServer() {
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.removeItem(at: FoliaQishuiAudioPlugin.cacheDirectory)
        }
    }

    private static func referer(for audioUrl: URL) -> String {
        let host = audioUrl.host?.lowercased() ?? ""
        for hint in cdnHostHints where host.contains(hint) {
            return "https://www.qishui.com/"
        }
        return "https://music.163.com/"
    }

    private static func cachedFile(forKey key: String) -> URL? {
        for ext in ["flac", "m4a"] {
            let file = cacheDirectory.appendingPathComponent("\(key).\(ext)")
            if FileManager.default.fileExists(atPath: file.path) { return file }
        }
        return nil
    }

    private static func webUrl(for file: URL) -> String {
        "capacitor://localhost/_capacitor_file_\(file.path)"
    }

    private static func pruneCache() {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var entries: [(url: URL, size: Int, date: Date)] = files.compactMap { file in
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > cacheMaxBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries {
            guard total > cacheMaxBytes else { break }
            if (try? manager.removeItem(at: entry.url)) != nil { total -= entry.size }
        }
    }
}
