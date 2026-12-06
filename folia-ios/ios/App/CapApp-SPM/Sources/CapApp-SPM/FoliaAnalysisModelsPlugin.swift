import Capacitor
import Compression
import CryptoKit
import Foundation
import UniformTypeIdentifiers
import UIKit

// 对应安卓的 `FoliaAnalysisModelsPlugin` + `AnalysisModelDownloader` + `AnalysisModelImporter`
// + `AnalysisModelServer`。插件名、方法名、参数与返回字段保持一致，JS 侧
// （`src/services/analysis/androidModelWeights.ts`）不用分平台。
//
// 与安卓的一处不同：安卓把权重经 127.0.0.1 回环服务交给 WebView；iOS 的 App 进后台会被挂起，
// 本地服务跟着停摆，所以这里直接给 Capacitor 的 `_capacitor_file_` 地址，由 WebView 的网络进程读文件
// （与 `FoliaLocalAudioPlugin` 同一做法）。

/// 一个模型的清单：文件名、字节数、SHA-256、镜像地址（按国内可达性排序，GitHub 放最后）。
struct FoliaAnalysisModelSpec {
    let model: String
    let file: String
    let bytes: Int64
    let sha256: String
    let mirrors: [String]
}

enum FoliaAnalysisModels {
    static let beatThis = FoliaAnalysisModelSpec(
        model: "beat_this",
        file: "beat_this-wgsl.bin",
        bytes: 41_102_271,
        sha256: "6365ae5ba2e42922772da01fbfd0bde8dd20b7362a679018e78a5f251fe8a967",
        mirrors: [
            "https://ghproxy.net/https://github.com/chthollyphile/folia-major/releases/download/models-v1/beat_this-wgsl.bin",
            "https://gh-proxy.com/https://github.com/chthollyphile/folia-major/releases/download/models-v1/beat_this-wgsl.bin",
            "https://github.com/chthollyphile/folia-major/releases/download/models-v1/beat_this-wgsl.bin",
        ]
    )

    static let htdemucs = FoliaAnalysisModelSpec(
        model: "htdemucs",
        file: "htdemucs-wgsl.bin",
        bytes: 91_838_176,
        sha256: "27d5331a74a4e23b18172b3d59d0378e698fd79bc0d0fed3316da77e3a37d8d1",
        mirrors: [
            "https://ghproxy.net/https://github.com/chthollyphile/folia-major/releases/download/models-v1/htdemucs-wgsl.bin",
            "https://gh-proxy.com/https://github.com/chthollyphile/folia-major/releases/download/models-v1/htdemucs-wgsl.bin",
            "https://github.com/chthollyphile/folia-major/releases/download/models-v1/htdemucs-wgsl.bin",
        ]
    )

    static let all = [beatThis, htdemucs]

    /// `htdemucs_gpu` 与 `htdemucs` 是同一份权重（WebGPU 导出）。
    static func spec(for model: String) -> FoliaAnalysisModelSpec? {
        if model == "beat_this" { return beatThis }
        if model == "htdemucs" || model == "htdemucs_gpu" { return htdemucs }
        return nil
    }

    enum ModelError: LocalizedError {
        case noModelDirectory
        case unknownModel(String)
        case notAModel
        case corruptZip
        case truncated
        case couldNotMove

        var errorDescription: String? {
            switch self {
            case .noModelDirectory: return "The app's model directory is unavailable"
            case .unknownModel(let model): return "Unknown analysis model: \(model)"
            case .notAModel: return "Not a Folia analysis model (size or SHA-256 does not match)"
            case .corruptZip: return "The zip file is damaged"
            case .truncated: return "The file ended earlier than expected"
            case .couldNotMove: return "could not move the model into place"
            }
        }
    }

    /// 权重放在 Application Support/FoliaModels；不进 iCloud 备份（删了可以重新下载）。
    static var directory: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let url = base.appendingPathComponent("FoliaModels", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = url
            try mutable.setResourceValues(values)
            return url
        } catch {
            return nil
        }
    }

    static func target(for spec: FoliaAnalysisModelSpec) -> URL? {
        directory?.appendingPathComponent(spec.file)
    }

    static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    static func installed(_ spec: FoliaAnalysisModelSpec) -> Bool {
        guard let target = target(for: spec) else { return false }
        return fileSize(target) > 0
    }

    static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 边读边算的 SHA-256。
    static func sha256(of file: URL) throws -> String {
        guard let input = InputStream(url: file) else { throw ModelError.notAModel }
        input.open()
        defer { input.close() }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        while true {
            let read = input.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            hasher.update(data: Data(buffer[0..<read]))
        }
        return hex(hasher.finalize())
    }

    /// 已下载文件是否与清单一致；不存在或损坏都返回 false。
    static func verified(_ spec: FoliaAnalysisModelSpec) -> Bool {
        guard let target = target(for: spec), fileSize(target) == spec.bytes else { return false }
        guard let digest = try? sha256(of: target) else { return false }
        return digest.caseInsensitiveCompare(spec.sha256) == .orderedSame
    }

    static func remove(_ spec: FoliaAnalysisModelSpec) -> Bool {
        guard let target = target(for: spec), installed(spec) else { return false }
        return (try? FileManager.default.removeItem(at: target)) != nil
    }
}

/// 把一段字节流写进临时文件，边写边算 SHA-256；结束时交给 `FoliaAnalysisModelImporter.install`。
private final class FoliaModelTempSink {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-model-import-\(UUID().uuidString).bin")
    private let output: OutputStream
    private var hasher = SHA256()
    private(set) var bytes: Int64 = 0

    init() throws {
        guard let stream = OutputStream(url: url, append: false) else { throw FoliaAnalysisModels.ModelError.notAModel }
        output = stream
        output.open()
    }

    func write(_ data: Data) {
        hasher.update(data: data)
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            _ = output.write(base, maxLength: data.count)
        }
        bytes += Int64(data.count)
    }

    /// 关闭文件并算出摘要；之后文件归调用方处置（`deinit` 不再删它）。
    func finish() -> (bytes: Int64, digest: String) {
        output.close()
        return (bytes, FoliaAnalysisModels.hex(hasher.finalize()))
    }

    func discard() {
        output.close()
        try? FileManager.default.removeItem(at: url)
    }

    deinit {
        // 没被 install 搬走的话（出错、校验不过）顺手删掉。
        try? FileManager.default.removeItem(at: url)
    }
}

/// 本地导入：单个 .bin，或一个装着若干 .bin 的 .zip。每个条目边解压边算 SHA-256，
/// 字节数和摘要都对上清单才落盘；对不上的条目跳过。
enum FoliaAnalysisModelImporter {
    /// 返回导入的模型名（beat_this / htdemucs）；一个都没匹配上时抛 `notAModel`。
    static func importFile(at url: URL) throws -> [String] {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw FoliaAnalysisModels.ModelError.notAModel }
        defer { try? handle.close() }
        let magic = (try? handle.read(upToCount: 4)) ?? Data()
        let isZip = magic.count == 4 && magic[magic.startIndex] == 0x50 && magic[magic.startIndex + 1] == 0x4B
            && magic[magic.startIndex + 2] == 0x03 && magic[magic.startIndex + 3] == 0x04
        if isZip {
            return try importZip(handle: handle)
        }
        try handle.seek(toOffset: 0)
        var remaining = Int64.max
        guard let model = try importBytes({ buffer, capacity in
            try read(handle, into: buffer, capacity: capacity, remaining: &remaining)
        }) else {
            throw FoliaAnalysisModels.ModelError.notAModel
        }
        return [model]
    }

    /// 从 FileHandle 读最多 `remaining` 字节到 buffer；0 表示读完。
    private static func read(_ handle: FileHandle, into buffer: UnsafeMutablePointer<UInt8>, capacity: Int, remaining: inout Int64) throws -> Int {
        guard remaining > 0 else { return 0 }
        let want = Int(min(Int64(capacity), remaining))
        guard let data = try handle.read(upToCount: want), !data.isEmpty else { return 0 }
        remaining -= Int64(data.count)
        data.copyBytes(to: buffer, count: data.count)
        return data.count
    }

    /// `fill` 往 buffer 里填最多 capacity 字节并返回实际数量，0 表示结束。
    private static func importBytes(_ fill: (UnsafeMutablePointer<UInt8>, Int) throws -> Int) throws -> String? {
        let sink = try FoliaModelTempSink()
        do {
            var buffer = [UInt8](repeating: 0, count: 256 * 1024)
            while true {
                let count = try fill(&buffer, buffer.count)
                if count <= 0 { break }
                sink.write(Data(buffer[0..<count]))
            }
            let result = sink.finish()
            return try install(sink: sink, bytes: result.bytes, digest: result.digest)
        } catch {
            sink.discard()
            throw error
        }
    }

    /// 按字节数 + SHA-256 找清单里的模型；对得上就搬到位，对不上返回 nil（临时文件由 sink 自己删）。
    private static func install(sink: FoliaModelTempSink, bytes: Int64, digest: String) throws -> String? {
        guard let spec = allSpec(bytes: bytes, digest: digest) else { return nil }
        guard let target = FoliaAnalysisModels.target(for: spec) else { throw FoliaAnalysisModels.ModelError.noModelDirectory }
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.moveItem(at: sink.url, to: target)
        } catch {
            throw FoliaAnalysisModels.ModelError.couldNotMove
        }
        return spec.model
    }

    private static func allSpec(bytes: Int64, digest: String) -> FoliaAnalysisModelSpec? {
        FoliaAnalysisModels.all.first { $0.bytes == bytes && $0.sha256.caseInsensitiveCompare(digest) == .orderedSame }
    }

    // MARK: - zip

    private struct ZipEntry {
        let name: String
        let method: UInt16
        let compressedSize: Int64
        let localHeaderOffset: Int64
    }

    private static func importZip(handle: FileHandle) throws -> [String] {
        var imported: [String] = []
        for entry in try zipEntries(handle: handle) where !entry.name.hasSuffix("/") {
            // 本地文件头里的文件名和扩展字段长度与中央目录里的可能不同，按本地的跳过。
            try handle.seek(toOffset: UInt64(entry.localHeaderOffset))
            guard let header = try handle.read(upToCount: 30), header.count == 30 else { throw FoliaAnalysisModels.ModelError.corruptZip }
            let h = [UInt8](header)
            let nameLength = Int(h[26]) | Int(h[27]) << 8
            let extraLength = Int(h[28]) | Int(h[29]) << 8
            try handle.seek(toOffset: UInt64(entry.localHeaderOffset) + 30 + UInt64(nameLength + extraLength))
            let model: String?
            if entry.method == 0 {
                var remaining = entry.compressedSize
                model = try importBytes { buffer, capacity in
                    try read(handle, into: buffer, capacity: capacity, remaining: &remaining)
                }
            } else if entry.method == 8 {
                let decoder = try RawDeflateDecoder(handle: handle, compressed: entry.compressedSize)
                model = try importBytes { buffer, capacity in try decoder.fill(buffer, capacity: capacity) }
            } else {
                print("[FoliaAnalysisModels] skipped zip entry with unsupported method \(entry.method): \(entry.name)")
                continue
            }
            if let model, !imported.contains(model) { imported.append(model) }
        }
        if imported.isEmpty { throw FoliaAnalysisModels.ModelError.notAModel }
        return imported
    }

    /// zip 的中央目录在文件尾，条目的字节数以它为准。
    private static func zipEntries(handle: FileHandle) throws -> [ZipEntry] {
        let size = try handle.seekToEnd()
        let tailLength = Int(min(size, 66_000))
        try handle.seek(toOffset: size - UInt64(tailLength))
        guard let tail = try handle.read(upToCount: tailLength), tail.count == tailLength else { throw FoliaAnalysisModels.ModelError.corruptZip }
        let t = [UInt8](tail)
        func u16(_ b: [UInt8], _ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ b: [UInt8], _ o: Int) -> Int64 { Int64(u16(b, o)) | Int64(u16(b, o + 2)) << 16 }
        // 从尾部往前找 EOCD（0x06054b50）；它后面最多跟 65535 字节注释。
        var eocd: Int?
        if t.count >= 22 {
            var index = t.count - 22
            while index >= 0 {
                if t[index] == 0x50, t[index + 1] == 0x4B, t[index + 2] == 0x05, t[index + 3] == 0x06 {
                    eocd = index
                    break
                }
                index -= 1
            }
        }
        guard let at = eocd else { throw FoliaAnalysisModels.ModelError.corruptZip }
        let entryCount = u16(t, at + 10)
        let directorySize = u32(t, at + 12)
        let directoryOffset = u32(t, at + 16)
        // 0xFFFFFFFF 是 zip64 的记号；这里的 zip 只有几十 MB，不可能是 zip64。
        guard directoryOffset > 0, directoryOffset < size, directorySize > 0, directoryOffset + directorySize <= size else {
            throw FoliaAnalysisModels.ModelError.corruptZip
        }
        try handle.seek(toOffset: UInt64(directoryOffset))
        guard let directory = try handle.read(upToCount: Int(directorySize)), directory.count == Int(directorySize) else {
            throw FoliaAnalysisModels.ModelError.corruptZip
        }
        let d = [UInt8](directory)
        var entries: [ZipEntry] = []
        var cursor = 0
        for _ in 0..<entryCount {
            guard cursor + 46 <= d.count, d[cursor] == 0x50, d[cursor + 1] == 0x4B, d[cursor + 2] == 0x01, d[cursor + 3] == 0x02 else {
                throw FoliaAnalysisModels.ModelError.corruptZip
            }
            let nameLength = u16(d, cursor + 28)
            let extraLength = u16(d, cursor + 30)
            let commentLength = u16(d, cursor + 32)
            let nameStart = cursor + 46
            guard nameStart + nameLength + extraLength + commentLength <= d.count else { throw FoliaAnalysisModels.ModelError.corruptZip }
            entries.append(ZipEntry(
                name: String(bytes: d[nameStart..<(nameStart + nameLength)], encoding: .utf8) ?? "",
                method: UInt16(u16(d, cursor + 10)),
                compressedSize: u32(d, cursor + 20),
                localHeaderOffset: u32(d, cursor + 42)
            ))
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }
}

/// zip 条目用的 raw DEFLATE（RFC 1951）解码，分块读入、分块吐出，内存不随条目大小增长。
/// `Compression` 框架的 `COMPRESSION_ZLIB` 是不带 zlib 头尾的 raw DEFLATE，与 zip 的 method 8 对应。
final class RawDeflateDecoder {
    private let chunk = 256 * 1024
    private var stream: compression_stream
    private let src: UnsafeMutablePointer<UInt8>
    private let dst: UnsafeMutablePointer<UInt8>
    private var pendingStart = 0
    private var pendingEnd = 0
    private var remaining: Int64
    private var finished = false
    private let handle: FileHandle

    init(handle: FileHandle, compressed: Int64) throws {
        self.handle = handle
        self.remaining = compressed
        src = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        dst = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        stream = compression_stream(dst_ptr: dst, dst_size: chunk, src_ptr: src, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            src.deallocate()
            dst.deallocate()
            throw FoliaAnalysisModels.ModelError.corruptZip
        }
    }

    deinit {
        compression_stream_destroy(&stream)
        src.deallocate()
        dst.deallocate()
    }

    /// 把解压出的字节填进 buffer，返回数量；0 表示这个条目读完了。
    func fill(_ buffer: UnsafeMutablePointer<UInt8>, capacity: Int) throws -> Int {
        if finished { return 0 }
        while pendingStart == pendingEnd {
            if stream.src_size == 0 && remaining > 0 {
                let want = Int(min(Int64(chunk), remaining))
                guard let data = try handle.read(upToCount: want), !data.isEmpty else { throw FoliaAnalysisModels.ModelError.truncated }
                remaining -= Int64(data.count)
                data.copyBytes(to: src, count: data.count)
                stream.src_ptr = UnsafePointer(src)
                stream.src_size = data.count
            }
            let atEnd = remaining == 0 && stream.src_size == 0
            let inputBefore = stream.src_size
            stream.dst_ptr = dst
            stream.dst_size = chunk
            let status = compression_stream_process(&stream, atEnd ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            guard status != COMPRESSION_STATUS_ERROR else { throw FoliaAnalysisModels.ModelError.corruptZip }
            let produced = chunk - stream.dst_size
            pendingStart = 0
            pendingEnd = produced
            if status == COMPRESSION_STATUS_END || (atEnd && produced == 0) {
                finished = true
                break
            }
            // 既没吐出字节又没吃进字节，再转也是空转。
            guard produced > 0 || stream.src_size < inputBefore else { throw FoliaAnalysisModels.ModelError.corruptZip }
        }
        let count = min(capacity, pendingEnd - pendingStart)
        guard count > 0 else { return 0 }
        buffer.update(from: dst + pendingStart, count: count)
        pendingStart += count
        return count
    }
}

/// 一次镜像下载：用下载任务的委托拿进度，落盘后把文件搬到调用方指定的位置（系统在委托返回后会删掉原文件）。
private final class FoliaMirrorDownload: NSObject, URLSessionDownloadDelegate {
    private let spec: FoliaAnalysisModelSpec
    private let progress: FoliaAnalysisModelDownloader.Progress
    private let part: URL
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var reported = 0.0

    init(spec: FoliaAnalysisModelSpec, progress: @escaping FoliaAnalysisModelDownloader.Progress, part: URL) {
        self.spec = spec
        self.progress = progress
        self.part = part
    }

    func run(_ mirror: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            self.continuation = continuation
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 45
            configuration.timeoutIntervalForResource = 900
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            self.session = session
            var request = URLRequest(url: mirror)
            request.setValue("Folia-iOS", forHTTPHeaderField: "User-Agent")
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let now = Date()
        guard now.timeIntervalSince1970 - reported >= 0.25 || totalBytesWritten == totalBytesExpectedToWrite else { return }
        reported = now.timeIntervalSince1970
        progress(totalBytesWritten, totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : spec.bytes)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        try? FileManager.default.removeItem(at: part)
        do {
            try FileManager.default.moveItem(at: location, to: part)
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let error {
            finish(.failure(error))
        } else {
            finish(.success(part))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        switch result {
        case .success(let url): continuation.resume(returning: url)
        case .failure(let error): continuation.resume(throwing: error)
        }
    }
}

/// 模型下载：按镜像顺序尝试，每个都校验字节数与 SHA-256，不过就换下一个，不给运行时留半份或错文件。
enum FoliaAnalysisModelDownloader {
    typealias Progress = (_ done: Int64, _ total: Int64) -> Void

    /// 成功返回落盘文件；失败抛错（调用方把原因带回界面）。
    static func download(_ spec: FoliaAnalysisModelSpec, force: Bool, progress: @escaping Progress) async throws -> URL {
        guard let target = FoliaAnalysisModels.target(for: spec) else { throw FoliaAnalysisModels.ModelError.noModelDirectory }
        if force {
            _ = FoliaAnalysisModels.remove(spec)
        } else if FoliaAnalysisModels.installed(spec) {
            return target
        }
        let part = FileManager.default.temporaryDirectory.appendingPathComponent("\(spec.file).part-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: part) }
        var lastError: Error = ModelError.unknownModel(spec.model)
        for mirror in spec.mirrors {
            guard let mirrorUrl = URL(string: mirror) else { continue }
            do {
                let downloader = FoliaMirrorDownload(spec: spec, progress: progress, part: part)
                _ = try await downloader.run(mirrorUrl)
                guard FoliaAnalysisModels.fileSize(part) == spec.bytes else {
                    throw ModelError.wrongSize(FoliaAnalysisModels.fileSize(part), spec.bytes)
                }
                guard let digest = try? FoliaAnalysisModels.sha256(of: part), digest.caseInsensitiveCompare(spec.sha256) == .orderedSame else {
                    throw ModelError.shaMismatch
                }
                try? FileManager.default.removeItem(at: target)
                do {
                    try FileManager.default.moveItem(at: part, to: target)
                } catch {
                    throw ModelError.couldNotMove
                }
                print("[FoliaAnalysisModels] downloaded \(spec.file) from \(mirror)")
                return target
            } catch {
                lastError = error
                print("[FoliaAnalysisModels] mirror failed: \(mirror) \(error.localizedDescription)")
            }
        }
        throw lastError
    }

    enum ModelError: LocalizedError {
        case unknownModel(String)
        case wrongSize(Int64, Int64)
        case shaMismatch
        case couldNotMove

        var errorDescription: String? {
            switch self {
            case .unknownModel(let model): return "Unknown analysis model: \(model)"
            case .wrongSize(let got, let wanted): return "wrong size: \(got), wanted \(wanted)"
            case .shaMismatch: return "SHA-256 mismatch"
            case .couldNotMove: return "could not move the model into place"
            }
        }
    }
}

/// 系统文件选择器：选一个或多个 .bin（或装着它们的 .zip），导入结果一次性回给 JS。
final class FoliaModelImportPicker: NSObject, UIDocumentPickerDelegate {
    private let call: CAPPluginCall
    private var finished = false

    init(call: CAPPluginCall) {
        self.call = call
    }

    var isPresenting: Bool { !finished }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        guard !finished else { return }
        finished = true
        call.resolve(["canceled": true])
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !finished else { return }
        finished = true
        DispatchQueue.global(qos: .userInitiated).async { [call] in
            var imported: [String] = []
            var failed: [String] = []
            for url in urls {
                do {
                    for model in try FoliaAnalysisModelImporter.importFile(at: url) where !imported.contains(model) {
                        imported.append(model)
                    }
                } catch {
                    print("[FoliaAnalysisModels] model import failed: \(url.lastPathComponent) \(error.localizedDescription)")
                    failed.append(error.localizedDescription)
                }
            }
            call.resolve(["imported": JSArray(imported), "failed": JSArray(failed)])
        }
    }
}

/// 模型桥：权重在不在、取地址、下载（进度经 downloadProgress 事件回传）、校验、删除、本地导入。
public class FoliaAnalysisModelsPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FoliaAnalysisModelsPlugin"
    public let jsName = "FoliaAnalysisModels"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "present", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "url", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "importModels", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "verify", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "status", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "download", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "delete", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "dispose", returnType: CAPPluginReturnPromise),
    ]

    private struct DownloadState {
        var bytes: Int64 = 0
        var total: Int64 = 0
        var percent: Int = 0
    }

    // 只在主线程上读写。
    private var downloading: Set<String> = []
    private var states: [String: DownloadState] = [:]
    private var importPicker: FoliaModelImportPicker?

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private func spec(_ call: CAPPluginCall) -> FoliaAnalysisModelSpec? {
        FoliaAnalysisModels.spec(for: call.getString("model") ?? "")
    }

    private func requireSpec(_ call: CAPPluginCall) -> FoliaAnalysisModelSpec? {
        guard let spec = spec(call) else {
            call.reject("Unknown analysis model: \(call.getString("model") ?? "")")
            return nil
        }
        return spec
    }

    @objc func present(_ call: CAPPluginCall) {
        let demucs = FoliaAnalysisModels.installed(FoliaAnalysisModels.htdemucs)
        let answer: JSObject = [
            "beat_this": FoliaAnalysisModels.installed(FoliaAnalysisModels.beatThis),
            "htdemucs": demucs,
            "htdemucs_gpu": demucs,
        ]
        call.resolve(answer)
    }

    /// `_capacitor_file_` 地址：与页面同源、带 Range，由 WebView 的网络进程读文件。
    @objc func url(_ call: CAPPluginCall) {
        guard let spec = requireSpec(call) else { return }
        guard FoliaAnalysisModels.installed(spec), let target = FoliaAnalysisModels.target(for: spec) else {
            call.reject("Analysis model is not downloaded: \(spec.file)", "model-missing")
            return
        }
        if let local = bridge?.localURL(fromWebURL: target) {
            call.resolve(["url": local.absoluteString])
            return
        }
        call.resolve(["url": "capacitor://localhost/_capacitor_file_\(target.path)"])
    }

    @objc func verify(_ call: CAPPluginCall) {
        guard let spec = requireSpec(call) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let target = FoliaAnalysisModels.target(for: spec)
            let installed = FoliaAnalysisModels.installed(spec)
            call.resolve([
                "installed": installed,
                "valid": installed && FoliaAnalysisModels.verified(spec),
                "bytes": Int(target.map { FoliaAnalysisModels.fileSize($0) } ?? 0),
            ])
        }
    }

    /// 当前下载状态；页面切走再回来时用它恢复进度，而不是误显示「重新下载」。
    @objc func status(_ call: CAPPluginCall) {
        onMain {
            var result: JSObject = [:]
            for model in ["beat_this", "htdemucs"] {
                let state = self.states[model]
                var item: JSObject = [:]
                item["downloading"] = state != nil
                item["bytes"] = Int(state?.bytes ?? 0)
                item["total"] = Int(state?.total ?? 0)
                item["percent"] = state?.percent ?? 0
                result[model] = item
            }
            call.resolve(result)
        }
    }

    /// 下载一个模型；进度经 downloadProgress 事件回传。
    @objc func download(_ call: CAPPluginCall) {
        guard let spec = requireSpec(call) else { return }
        let force = call.getBool("force") ?? false
        onMain {
            let model = spec.model
            if self.downloading.contains(model) {
                call.reject("This model is already downloading", "download-in-progress")
                return
            }
            self.downloading.insert(model)
            self.states[model] = DownloadState()
            let finish: () -> Void = {
                self.downloading.remove(model)
                self.states[model] = nil
            }
            let progress: FoliaAnalysisModelDownloader.Progress = { done, total in
                let percent = total > 0 ? Int(min(100, done * 100 / total)) : -1
                self.onMain {
                    self.states[model] = DownloadState(bytes: done, total: total, percent: percent)
                    self.notifyListeners("downloadProgress", data: ["model": model, "bytes": done, "total": total, "percent": percent])
                }
            }
            Task.detached(priority: .userInitiated) {
                do {
                    let file = try await FoliaAnalysisModelDownloader.download(spec, force: force, progress: progress)
                    self.onMain {
                        finish()
                        call.resolve(["downloaded": true, "model": model, "bytes": Int(FoliaAnalysisModels.fileSize(file))])
                    }
                } catch {
                    self.onMain {
                        finish()
                        call.reject(error.localizedDescription)
                    }
                }
            }
        }
    }

    /// 删除已下载的模型；下次用之前会重新提示下载。
    @objc func delete(_ call: CAPPluginCall) {
        guard let spec = requireSpec(call) else { return }
        call.resolve(["deleted": FoliaAnalysisModels.remove(spec), "model": spec.model])
    }

    /// iOS 不开本地服务，没有东西要停。
    @objc func dispose(_ call: CAPPluginCall) {
        call.resolve()
    }

    /// 打开系统文件选择器，导入一个或多个模型 .bin（或装着它们的 .zip）。
    @objc func importModels(_ call: CAPPluginCall) {
        if let picker = importPicker, picker.isPresenting {
            call.reject("A model import is already open")
            return
        }
        guard let presenter = bridge?.viewController else {
            call.reject("Activity is not available")
            return
        }
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
        controller.allowsMultipleSelection = true
        let picker = FoliaModelImportPicker(call: call)
        controller.delegate = picker
        importPicker = picker
        presenter.present(controller, animated: true)
    }
}
