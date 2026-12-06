import Capacitor
import Foundation
import UniformTypeIdentifiers
import UIKit

/// 安卓 `FoliaNativePlugin` 里与音源无关的那批系统能力在 iOS 上的对应实现或桩。
/// 有等价能力的照语义翻译（常亮 / 分享 / 另存为 / 删除诊断文件）；
/// iOS 没有这个概念的（返回键、帧率、沉浸式适配、崩溃追踪）按「空结果」回答，不报错，
/// 让 JS 侧把它当"不可用"而不是"插件坏了"。
public extension FoliaNativePlugin {
    /// 屏幕常亮：`UIApplication.isIdleTimerDisabled`（安卓是窗口标志）。
    @objc func setKeepScreenOn(_ call: CAPPluginCall) {
        let enabled = call.getBool("enabled", false)
        onMain { UIApplication.shared.isIdleTimerDisabled = enabled }
        call.resolve(["enabled": enabled])
    }

    /// iOS 没有应用自己退出的 API（App Store 也禁止 `exit(0)`），只回话不动作；
    /// 用户从上滑手势或 Home 键离开。
    @objc func exitApp(_ call: CAPPluginCall) {
        call.resolve()
    }

    /// 「返回键退到后台」在 iOS 没有对应物（没有返回键），空实现。
    @objc func moveTaskToBack(_ call: CAPPluginCall) {
        call.resolve()
    }

    // MARK: - 导出文件

    /// 与安卓 `sanitizeExportFileName` 一致：只留文件名、挡掉 `..`、没扩展名才补 `.txt`。
    private static func sanitizeExportFileName(_ rawName: String) -> String {
        var name = rawName.trimmingCharacters(in: .whitespaces)
        name = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
        if name.isEmpty || name.contains("..") { name = "folia-export.txt" }
        let hasExtension: Bool = {
            guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
            let ext = name[name.index(after: dot)...]
            return !ext.isEmpty && ext.count <= 12
        }()
        return hasExtension ? name : name + ".txt"
    }

    private static var diagnosticsDirectory: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 分享面板（诊断报告用）：写到缓存目录再拉 `UIActivityViewController`。
    @objc func shareTextFile(_ call: CAPPluginCall) {
        let name = Self.sanitizeExportFileName(call.getString("filename", "folia-diagnostics.txt"))
        let content = call.getString("content", "")
        let title = call.getString("title", "Folia diagnostics")
        guard let presenter = bridge?.viewController else {
            call.reject("Activity is not available")
            return
        }
        let target = Self.diagnosticsDirectory.appendingPathComponent(name)
        do {
            try content.data(using: .utf8)?.write(to: target, options: .atomic)
        } catch {
            call.reject("Could not share diagnostics: \(error.localizedDescription)", nil, error)
            return
        }
        onMain {
            let controller = UIActivityViewController(activityItems: [target], applicationActivities: nil)
            controller.setValue(title, forKey: "subject")
            controller.popoverPresentationController?.sourceView = presenter.view
            controller.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            presenter.present(controller, animated: true) {
                call.resolve()
            }
        }
    }

    /// 「另存为…」：系统导出面板（`UIDocumentPickerViewController` 导出模式），歌单导出走这里。
    private static var exporter: FoliaDocumentExporter?

    @objc func saveTextFile(_ call: CAPPluginCall) {
        let name = Self.sanitizeExportFileName(call.getString("filename", "folia-export.txt"))
        let content = call.getString("content", "")
        let mimeType = call.getString("mimeType", "text/plain").split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "text/plain"
        guard let presenter = bridge?.viewController else {
            call.reject("Activity is not available")
            return
        }
        if let exporter = Self.exporter, exporter.isPresenting {
            call.reject("Save dialog is already open")
            return
        }
        let type = UTType(mimeType: mimeType) ?? (UTType(filenameExtension: (name as NSString).pathExtension) ?? .plainText)
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try content.data(using: .utf8)?.write(to: target, options: .atomic)
        } catch {
            call.reject("Could not open the save dialog: \(error.localizedDescription)", nil, error)
            return
        }
        onMain {
            let picker = UIDocumentPickerViewController(forExporting: [target], asCopy: true)
            let exporter = FoliaDocumentExporter(call: call)
            picker.delegate = exporter
            Self.exporter = exporter
            presenter.present(picker, animated: true)
        }
    }

    /// 删掉缓存目录里导出过的诊断 txt，返回实际删除数。
    @objc func deleteDiagnosticFiles(_ call: CAPPluginCall) {
        let directory = Self.diagnosticsDirectory
        var deleted = 0
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files where (try? FileManager.default.removeItem(at: file)) != nil {
                deleted += 1
            }
        }
        call.resolve(["deleted": deleted])
    }

    // MARK: - 诊断桩（iOS 没有安卓那套 CrashDiagnostics / 心跳）

    @objc func getCrashDiagnostics(_ call: CAPPluginCall) {
        call.resolve(["history": [], "heartbeat": "", "previousHeartbeat": "", "serviceHeartbeat": "", "previousServiceHeartbeat": ""])
    }

    @objc func recordPlaybackHeartbeat(_ call: CAPPluginCall) {
        call.resolve()
    }

    @objc func recordRuntimeDiagnostic(_ call: CAPPluginCall) {
        call.resolve()
    }

    @objc func clearCrashDiagnostics(_ call: CAPPluginCall) {
        call.resolve()
    }

    // MARK: - 帧率（iOS 没有设置刷新率的 API，只回报当前屏幕刷新率）

    private static var displayRefreshRate: Double {
        onMainSync { Double(UIScreen.main.maximumFramesPerSecond) } ?? 60
    }

    @objc func setDisplayFrameRate(_ call: CAPPluginCall) {
        let requested = call.getInt("fps") ?? 0
        let fps = requested <= 0 ? 0 : min(144, max(24, requested))
        call.resolve(["fps": fps, "viewReadback": 0, "windowPreferred": 0, "windowMin": 0, "windowMax": 0, "windowModeId": 0])
    }

    @objc func getDisplayFrameRateInfo(_ call: CAPPluginCall) {
        let rate = Self.displayRefreshRate
        call.resolve([
            "refreshRate": rate,
            "modeId": 0,
            "modeRefreshRate": rate,
            "modeWidth": 0,
            "modeHeight": 0,
            "supportedModes": ["0:\(rate)Hz"],
            "preferredRefreshRate": 0,
            "preferredMinRefreshRate": 0,
            "preferredMaxRefreshRate": 0,
            "requestedFrameRate": 0,
            "resumed": true,
            "screenOn": true,
            "unsupported": "ios",
        ])
    }

    @objc func getDisplayFrameRateJournal(_ call: CAPPluginCall) {
        call.resolve(["samples": []])
    }

    @objc func sampleDisplayFrameRate(_ call: CAPPluginCall) {
        call.resolve(["samples": [], "requestedFrameRate": 0])
    }

    // MARK: - 手机适配 / 挖孔（安卓专属概念，iOS 由 SwiftUI 安全区处理）

    @objc func getPhoneFitLayout(_ call: CAPPluginCall) {
        call.resolve(["enabled": false, "orientation": "portrait", "unsupported": "ios"])
    }

    @objc func setPhoneFitLayout(_ call: CAPPluginCall) {
        call.resolve(["enabled": false, "orientation": "portrait", "unsupported": "ios"])
    }

    @objc func setAdaptiveLayout(_ call: CAPPluginCall) {
        call.resolve(["enabled": false, "unsupported": "ios"])
    }

    @objc func getAdaptiveLayout(_ call: CAPPluginCall) {
        call.resolve(["enabled": false, "unsupported": "ios"])
    }

    /// 挖孔信息：iOS 的安全区由系统处理，回报全 0 与 `available: false`，诊断报告据此写"iOS 无此概念"。
    @objc func getDisplayCutout(_ call: CAPPluginCall) {
        call.resolve([
            "available": false,
            "sdk": 0,
            "layoutInDisplayCutoutMode": 0,
            "hasCutout": false,
            "safeInsets": ["left": 0, "top": 0, "right": 0, "bottom": 0],
            "boundingRects": [],
            "screenHeightPx": 0,
            "decorHeightPx": 0,
            "contentHeightPx": -1,
            "webViewHeightPx": -1,
            "webViewPaddingTopPx": 0,
            "contentPaddingTopPx": 0,
        ])
    }
}

/// 导出面板的委托：保存成功 / 用户取消都要回到 JS，否则界面上的「导出」会一直灰着。
final class FoliaDocumentExporter: NSObject, UIDocumentPickerDelegate {
    private let call: CAPPluginCall
    private var finished = false

    init(call: CAPPluginCall) {
        self.call = call
    }

    var isPresenting: Bool { !finished }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finish(saved: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(saved: false)
    }

    private func finish(saved: Bool) {
        guard !finished else { return }
        finished = true
        call.resolve(["saved": saved])
    }
}

/// 在主线程同步取一个值（只用于读屏幕这类必须回主线程的小查询，别在主线程里调）。
func onMainSync<T>(_ work: @escaping () -> T) -> T? {
    if Thread.isMainThread { return work() }
    var value: T?
    DispatchQueue.main.sync(execute: { value = work() })
    return value
}
