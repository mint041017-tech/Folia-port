import Capacitor
import Foundation
import UniformTypeIdentifiers
import UIKit

/// 本地音乐：用系统「文件」选择器导入音频，复制进 App 私有目录，再以 Capacitor 的
/// `_capacitor_file_` 地址（`WKURLSchemeHandler`，自带 Range）交给 `<audio>`。
///
/// 不移植安卓的 `LocalAudioServer`（127.0.0.1 回环服务）：iOS 的 App 进程进后台会被挂起，
/// 本地服务跟着停摆；文件地址由 WebView 的网络进程读取，没有这个问题（见 `IOS_PORT_PLAN.md` §6.3）。
public extension FoliaNativePlugin {
    private static var importedDirectory: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FoliaImported", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 只接受 App 自己写出的 `imported-*` 文件名，挡掉任何路径穿越。
    private static func importedFileUrl(ref: String) -> URL? {
        guard ref.hasPrefix("imported-"), !ref.contains("/"), !ref.contains("\\"), !ref.contains("..") else { return nil }
        return importedDirectory.appendingPathComponent(ref)
    }

    /// 与安卓 `stableFileId` 同一规则：清洗文件名 + 按内容指纹加一段后缀，重复导入不会生成第二份。
    static func stableFileId(displayName: String, fileSize: Int64) -> String {
        var candidate = displayName.map { ch -> Character in
            ch.isLetter && ch.isASCII || ch.isNumber || ch == "." || ch == "_" || ch == "-" ? ch : "_"
        }.reduce(into: "") { $0.append($1) }
        if candidate.count > 60 { candidate = String(candidate.suffix(60)) }
        let ext = (candidate as NSString).pathExtension
        let base = ext.isEmpty ? candidate : String(candidate.dropLast(ext.count + 1))
        let stamp = String(format: "%x", javaStringHash("\(displayName):\(fileSize)"))
        return "\(base)-\(stamp)\(ext.isEmpty ? "" : "." + ext)"
    }

    /// Java `String.hashCode`：为了和安卓生成的文件名保持同一套指纹。
    private static func javaStringHash(_ value: String) -> Int32 {
        var hash: Int32 = 0
        for scalar in value.unicodeScalars {
            hash = Int32(truncatingIfNeeded: Int64(hash) &* 31 &+ Int64(scalar.value))
        }
        return hash
    }

    static func mimeType(forExtension ext: String) -> String {
        UTType(filenameExtension: ext)?.preferredMIMEType ?? "audio/\(ext.isEmpty ? "mpeg" : ext)"
    }

    /// `_capacitor_file_` 地址：WebView 同源、支持 Range，由网络进程读文件。
    private func webUrl(forFile fileUrl: URL) -> String {
        if let local = bridge?.localURL(fromWebURL: fileUrl) {
            return local.absoluteString
        }
        return "capacitor://localhost/_capacitor_file_\(fileUrl.path)"
    }

    /// 歌里只存 ref，播放时按 ref 现拼地址（安卓那边端口会变，所以也是这么设计的）。
    @objc func localAudioUrl(_ call: CAPPluginCall) {
        guard let ref = call.getString("ref"), let file = Self.importedFileUrl(ref: ref) else {
            call.reject("Invalid audio ref")
            return
        }
        guard FileManager.default.fileExists(atPath: file.path) else {
            call.reject("Audio file is missing")
            return
        }
        call.resolve(["url": webUrl(forFile: file)])
    }

    /// iOS 没有安卓的「所有文件访问」，设备音乐库扫描也不做（需要媒体库权限且 WKWebView 读不了受保护的曲目）。
    @objc func scanLocalAudio(_ call: CAPPluginCall) {
        call.resolve(["tracks": [], "needsAllFilesAccess": false])
    }

    @objc func requestAllFilesAccess(_ call: CAPPluginCall) {
        call.resolve(["granted": false])
    }

    @objc func localAudioServerPort(_ call: CAPPluginCall) {
        call.resolve(["port": 0])
    }

    @objc func copyLocalAudio(_ call: CAPPluginCall) {
        call.resolve(["copied": false, "error": "not supported on ios"])
    }

    /// 安卓把带签名的远程音频包一层本地 Range 服务；iOS 直接让 WebView 自己取（ATS 只许 https，
    /// 所以也不做安卓那条「https 降 http」的绕路）。原样返回，JS 侧照旧拿它播放。
    @objc func registerRemoteAudio(_ call: CAPPluginCall) {
        guard let url = call.getString("url"), !url.isEmpty else {
            call.reject("Missing remote audio url")
            return
        }
        call.resolve(["url": url])
    }

    @objc func deleteImportedAudio(_ call: CAPPluginCall) {
        var deleted: [String] = []
        var failed: [String] = []
        for entry in call.getArray("refs", []) {
            guard let ref = entry as? String else { continue }
            guard let target = Self.importedFileUrl(ref: ref) else {
                failed.append(ref)
                continue
            }
            // 已经不在了也算成功：重复删除不该被当成错误。
            if !FileManager.default.fileExists(atPath: target.path) || (try? FileManager.default.removeItem(at: target)) != nil {
                deleted.append(ref)
            } else {
                failed.append(ref)
            }
        }
        call.resolve(["deleted": deleted, "failed": failed])
    }

    private static var picker: FoliaDocumentPicker?

    /// 逐个挑文件；整个文件夹由 `pickAudioFolder` 走同一个选择器的目录模式。
    @objc func pickAudioFiles(_ call: CAPPluginCall) {
        presentAudioPicker(call, foldersOnly: false)
    }

    @objc func pickAudioFolder(_ call: CAPPluginCall) {
        presentAudioPicker(call, foldersOnly: true)
    }

    private func presentAudioPicker(_ call: CAPPluginCall, foldersOnly: Bool) {
        if let picker = Self.picker, picker.isPresenting {
            call.reject("Audio picker is already open")
            return
        }
        guard let presenter = bridge?.viewController else {
            call.reject("Activity is not available")
            return
        }
        onMain {
            let types: [UTType] = foldersOnly ? [.folder] : [.audio]
            let controller = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
            controller.allowsMultipleSelection = true
            let picker = FoliaDocumentPicker(call: call, foldersOnly: foldersOnly, importedDirectory: Self.importedDirectory)
            controller.delegate = picker
            Self.picker = picker
            presenter.present(controller, animated: true)
        }
    }
}

/// 文件选择器的委托：选完后在后台线程把音频复制进私有目录，再一次性回给 JS。
final class FoliaDocumentPicker: NSObject, UIDocumentPickerDelegate {
    private let call: CAPPluginCall
    private let foldersOnly: Bool
    private let importedDirectory: URL
    private var finished = false

    init(call: CAPPluginCall, foldersOnly: Bool, importedDirectory: URL) {
        self.call = call
        self.foldersOnly = foldersOnly
        self.importedDirectory = importedDirectory
    }

    var isPresenting: Bool { !finished }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(tracks: [], cancelled: true, failures: [], picked: 0)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !finished else { return }
        finished = true
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var sources: [URL] = []
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                        for case let child as URL in enumerator where Self.isAudio(child) {
                            sources.append(child)
                        }
                    }
                } else if Self.isAudio(url) {
                    sources.append(url)
                }
            }
            var tracks: JSArray = []
            var failures: JSArray = []
            var copied = 0
            for source in sources {
                let accessed = source.startAccessingSecurityScopedResource()
                defer { if accessed { source.stopAccessingSecurityScopedResource() } }
                do {
                    let values = try source.resourceValues(forKeys: [.fileSizeKey])
                    let size = Int64(values.fileSize ?? 0)
                    let displayName = source.lastPathComponent
                    let safeName = FoliaNativePlugin.stableFileId(displayName: displayName, fileSize: size)
                    let target = importedDirectory.appendingPathComponent(safeName)
                    let existingSize = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? -1
                    // 已导入过同名同大小的副本就不再拷一遍；大小对不上说明上次没拷完，重拷。
                    if existingSize != size {
                        if FileManager.default.fileExists(atPath: target.path) {
                            try FileManager.default.removeItem(at: target)
                        }
                        try FileManager.default.copyItem(at: source, to: target)
                    }
                    tracks.append([
                        "id": safeName,
                        "fileName": displayName,
                        "fileSize": values.fileSize ?? 0,
                        "mimeType": FoliaNativePlugin.mimeType(forExtension: source.pathExtension.lowercased()),
                        "url": "capacitor://localhost/_capacitor_file_\(target.path)",
                    ])
                    copied += 1
                } catch {
                    failures.append(["uri": source.absoluteString, "message": error.localizedDescription])
                }
            }
            let result: JSObject = [
                "tracks": tracks,
                "port": 0,
                "picked": sources.count,
                "copied": copied,
                "failures": failures,
                "cancelled": false,
                "resultCode": -1,
            ]
            call.resolve(result)
        }
    }

    private static let audioExtensions: Set<String> = ["mp3", "flac", "wav", "m4a", "aac", "ogg", "opus", "ape", "wma"]

    private static func isAudio(_ url: URL) -> Bool {
        if audioExtensions.contains(url.pathExtension.lowercased()) { return true }
        return (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .audio)) ?? false
    }

    private func finish(tracks: JSArray, cancelled: Bool, failures: JSArray, picked: Int) {
        guard !finished else { return }
        finished = true
        call.resolve([
            "tracks": tracks,
            "port": 0,
            "picked": picked,
            "copied": tracks.count,
            "failures": failures,
            "cancelled": cancelled,
            "resultCode": cancelled ? 0 : -1,
        ])
    }
}
