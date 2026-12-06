import AVFoundation
import Capacitor
import Foundation
import WebKit

/// Folia 的 iOS 原生桥。方法名、参数与返回形状逐条对齐安卓侧
/// `android/app/src/main/java/top/izuna/foliamajor/FoliaNativePlugin.java`，
/// JS 侧 `src/services/nativeAndroidBridge.ts` 的 `type NativePlugin` 是权威签名。
///
/// 两个罐的同步（安卓没有这层，因为 CookieManager 只有一个罐）：
/// - `WKHTTPCookieStore`（主 WebView）是事实源，登录态来自这里；
/// - `HTTPCookieStorage.shared`（URLSession）只在 `httpRequest` 前后镜像一份，
///   原生请求由此带上登录态，响应里的 Set-Cookie 也回写到 WebView。
@objc(FoliaNativePlugin)
public class FoliaNativePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FoliaNativePlugin"
    public let jsName = "FoliaNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "cookiesGetAll", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cookiesGetBatch", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cookiesGet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cookiesSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cookiesRemove", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cookiesRemoveBatch", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "httpRequest", returnType: CAPPluginReturnPromise),
        // 播放与锁屏 / 控制中心（FoliaPlaybackPlugin.swift）
        CAPPluginMethod(name: "updatePlaybackState", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "clearPlaybackState", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getPlaybackDiagnostics", returnType: CAPPluginReturnPromise),
        // 本地音乐（FoliaLocalAudioPlugin.swift）
        CAPPluginMethod(name: "scanLocalAudio", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickAudioFiles", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickAudioFolder", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "deleteImportedAudio", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "copyLocalAudio", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "localAudioServerPort", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "localAudioUrl", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "registerRemoteAudio", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestAllFilesAccess", returnType: CAPPluginReturnPromise),
        // 系统能力与桩（FoliaSystemPlugin.swift）
        CAPPluginMethod(name: "setKeepScreenOn", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "exitApp", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "moveTaskToBack", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "shareTextFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveTextFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "deleteDiagnosticFiles", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getCrashDiagnostics", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "recordPlaybackHeartbeat", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "recordRuntimeDiagnostic", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "clearCrashDiagnostics", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setDisplayFrameRate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getDisplayFrameRateInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getDisplayFrameRateJournal", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "sampleDisplayFrameRate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getPhoneFitLayout", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setPhoneFitLayout", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setAdaptiveLayout", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getAdaptiveLayout", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getDisplayCutout", returnType: CAPPluginReturnPromise),
    ]

    public override func load() {
        super.load()
        installRemoteCommands()
    }

    let followSession: URLSession
    private let manualRedirectDelegate = FoliaManualRedirectDelegate()
    private lazy var manualRedirectSession: URLSession = {
        let configuration = Self.makeSessionConfiguration()
        return URLSession(configuration: configuration, delegate: manualRedirectDelegate, delegateQueue: nil)
    }()

    public override init() {
        followSession = URLSession(configuration: Self.makeSessionConfiguration())
        super.init()
    }

    deinit {
        followSession.finishTasksAndInvalidate()
        manualRedirectSession.finishTasksAndInvalidate()
    }

    private static func makeSessionConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        // Cookie 头由我们自己从 WebView 的罐里注入；不让 URLSession 再按它自己的罐补一份。
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return configuration
    }

    // MARK: - Cookie 罐

    var cookieStore: WKHTTPCookieStore {
        if let store = webView?.configuration.websiteDataStore.httpCookieStore
            ?? bridge?.webView?.configuration.websiteDataStore.httpCookieStore {
            return store
        }
        return WKWebsiteDataStore.default().httpCookieStore
    }

    func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    /// 与安卓 `cookieQueryUrl` 一致：url / domain 二选一，都没有时问 localhost。
    private static func cookieQueryUrl(_ url: String, _ domain: String) -> URL? {
        let raw = !url.isEmpty ? url : (!domain.isEmpty ? (domain.hasPrefix("http") ? domain : "https://\(domain)") : "https://localhost/")
        return URL(string: raw)
    }

    /// 返回形状照抄安卓 `parseCookieHeader`：JS 侧只认 name/value，其余字段按安卓给的固定值。
    private static func cookieJson(_ cookie: HTTPCookie, domain: String) -> JSObject {
        return [
            "name": cookie.name,
            "value": cookie.value,
            "domain": domain,
            "path": "/",
            "secure": true,
            "httpOnly": false,
        ]
    }

    /// 域名后缀 + 路径前缀 + Secure 三项匹配（等价安卓 `CookieManager.getCookie(url)` 的筛选）。
    static func cookie(_ cookie: HTTPCookie, matches url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let domain = cookie.domain.lowercased()
        let domainOk = domain.hasPrefix(".")
            ? (host == String(domain.dropFirst()) || host.hasSuffix(domain))
            : host == domain
        guard domainOk else { return false }
        let path = url.path.isEmpty ? "/" : url.path
        let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
        guard path.hasPrefix(cookiePath) else { return false }
        if cookie.isSecure && url.scheme?.lowercased() != "https" { return false }
        return true
    }

    /// 读取与 URL 匹配（域名 + 路径 + Secure）的全部 cookie，按安卓的形状返回。
    private func readCookies(url: URL, domain: String, completion: @escaping (JSArray) -> Void) {
        onMain {
            self.cookieStore.getAllCookies { cookies in
                let matched = cookies.filter { Self.cookie($0, matches: url) }.map { Self.cookieJson($0, domain: domain) }
                completion(matched)
            }
        }
    }

    @objc func cookiesGetAll(_ call: CAPPluginCall) {
        let domain = call.getString("domain", "")
        guard let url = Self.cookieQueryUrl(call.getString("url", ""), domain) else {
            call.reject("Invalid cookie url")
            return
        }
        readCookies(url: url, domain: domain) { cookies in
            call.resolve(["cookies": cookies])
        }
    }

    @objc func cookiesGetBatch(_ call: CAPPluginCall) {
        let targets = call.getArray("targets", [])
        let items: [(url: URL, domain: String)] = targets.compactMap { entry in
            guard let target = entry as? [String: Any] else { return nil }
            let domain = target["domain"] as? String ?? ""
            guard let url = Self.cookieQueryUrl(target["url"] as? String ?? "", domain) else { return nil }
            return (url, domain)
        }
        // 与 targets 同序；单个目标读取失败时给空数组，不让整批失败。
        let lock = NSLock()
        var results = [JSArray](repeating: [], count: items.count)
        var remaining = items.count
        let finish = { call.resolve(["results": results]) }
        if items.isEmpty { finish(); return }
        for (index, item) in items.enumerated() {
            readCookies(url: item.url, domain: item.domain) { cookies in
                lock.lock()
                results[index] = cookies
                remaining -= 1
                let done = remaining == 0
                lock.unlock()
                if done { finish() }
            }
        }
    }

    @objc func cookiesGet(_ call: CAPPluginCall) {
        let url = call.getString("url", "https://localhost/")
        let name = call.getString("name", "")
        if name.isEmpty {
            call.reject("Missing cookie name")
            return
        }
        guard let queryUrl = URL(string: url) else {
            call.reject("Invalid cookie url")
            return
        }
        readCookies(url: queryUrl, domain: "") { cookies in
            let hit = cookies.first { ($0 as? [String: Any])?["name"] as? String == name }
            call.resolve(["cookie": hit ?? NSNull()])
        }
    }

    @objc func cookiesSet(_ call: CAPPluginCall) {
        let url = call.getString("url", "")
        let name = call.getString("name", "")
        let value = call.getString("value", "")
        if url.isEmpty || name.isEmpty {
            call.reject("Cookie url and name are required")
            return
        }
        guard let target = URL(string: url) else {
            call.reject("Invalid cookie url")
            return
        }
        let domain = call.getString("domain", "")
        let path = call.getString("path", "/")
        let secure = call.getBool("secure", false)

        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .path: path.isEmpty ? "/" : path,
        ]
        // 安卓把 domain 原样写进 Set-Cookie 串；没给时由 URL 的主机推导（不带点 = host-only）。
        properties[.domain] = domain.isEmpty ? (target.host ?? "") : domain
        if secure { properties[.secure] = "TRUE" }
        if let expirationDate = call.getDouble("expirationDate") {
            let maxAge = max(0, expirationDate - Date().timeIntervalSince1970)
            properties[.expires] = Date(timeIntervalSinceNow: maxAge)
        }
        guard let cookie = HTTPCookie(properties: properties) else {
            call.reject("Invalid cookie")
            return
        }
        onMain {
            self.cookieStore.setCookie(cookie) {
                HTTPCookieStorage.shared.setCookie(cookie)
                call.resolve(["ok": true])
            }
        }
    }

    /// 删掉 URL 下同名 cookie（不限 path，安卓只删 path=/ 的那条，这里是超集）。
    private func removeCookies(url: URL, name: String, completion: @escaping (Bool) -> Void) {
        onMain {
            self.cookieStore.getAllCookies { cookies in
                let group = DispatchGroup()
                var removed = false
                for cookie in cookies where cookie.name == name && Self.cookie(cookie, matches: url) {
                    removed = true
                    group.enter()
                    self.cookieStore.delete(cookie) { group.leave() }
                }
                for cookie in HTTPCookieStorage.shared.cookies(for: url) ?? [] where cookie.name == name {
                    HTTPCookieStorage.shared.deleteCookie(cookie)
                }
                group.notify(queue: .main) { completion(removed) }
            }
        }
    }

    @objc func cookiesRemove(_ call: CAPPluginCall) {
        let url = call.getString("url", "")
        let name = call.getString("name", "")
        if url.isEmpty || name.isEmpty {
            call.reject("Cookie url and name are required")
            return
        }
        guard let target = URL(string: url) else {
            call.reject("Invalid cookie url")
            return
        }
        removeCookies(url: target, name: name) { _ in
            call.resolve(["ok": true])
        }
    }

    @objc func cookiesRemoveBatch(_ call: CAPPluginCall) {
        let entries = call.getArray("entries", [])
        let items: [(url: URL, name: String)] = entries.compactMap { entry in
            guard let item = entry as? [String: Any] else { return nil }
            let name = item["name"] as? String ?? ""
            guard let url = URL(string: item["url"] as? String ?? ""), !name.isEmpty else { return nil }
            return (url, name)
        }
        guard !items.isEmpty else {
            call.resolve(["ok": true, "removed": 0])
            return
        }
        let lock = NSLock()
        var removed = 0
        var remaining = items.count
        for item in items {
            removeCookies(url: item.url, name: item.name) { hit in
                lock.lock()
                if hit { removed += 1 }
                remaining -= 1
                let done = remaining == 0
                lock.unlock()
                if done { call.resolve(["ok": true, "removed": removed]) }
            }
        }
    }

    // MARK: - HTTP

    /// 与安卓 `sanitizeCookieHeader` 同义：WebView 罐里可能有中文值的 cookie，
    /// 头值必须是 ASCII，否则整个请求会被拒；把非法字节按 UTF-8 百分号编码而不是丢请求。
    static func sanitizeHeaderValue(_ value: String) -> String {
        guard !value.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 0x20 && $0.value != 0x7F }) else { return value }
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "!")
        allowed.formUnion(CharacterSet(charactersIn: "#" ... "~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func headerEntries(of response: URLResponse) -> [(name: String, value: String)] {
        var entries: [(String, String)] = []
        if let http = response as? HTTPURLResponse {
            for (rawName, rawValue) in http.allHeaderFields {
                let name = String(describing: rawName)
                let value = String(describing: rawValue)
                // 多条 Set-Cookie 在 Foundation 里会被并成一个值，用换行分隔；拆回去让 JS 能逐条读。
                if name.lowercased() == "set-cookie" {
                    for line in value.split(separator: "\n", omittingEmptySubsequences: true) {
                        entries.append((name, String(line)))
                    }
                } else {
                    entries.append((name, value))
                }
            }
        }
        return entries
    }

    /// 安卓 `normalizeCookieForUrl`：有的服务端 Set-Cookie 不带 Path，WK 会拒收，补上 `/`。
    private static func normalizeSetCookie(_ raw: String) -> String {
        let hasPath = raw.split(separator: ";").contains {
            $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("path=")
        }
        return hasPath ? raw : raw + "; Path=/"
    }

    @objc func httpRequest(_ call: CAPPluginCall) {
        let url = call.getString("url", "")
        let method = call.getString("method", "GET").uppercased()
        let bodyText = call.getString("bodyText", "")
        let bodyBase64 = call.getString("bodyBase64", "")
        let redirect = call.getString("redirect", "follow")
        guard !url.isEmpty, let target = URL(string: url) else {
            call.reject("Missing request url")
            return
        }

        var request = URLRequest(url: target)
        request.httpMethod = method
        let headers = call.getObject("headers") ?? [:]
        var hasCookieHeader = false
        for (name, rawValue) in headers {
            guard let value = rawValue as? String else { continue }
            if name.lowercased() == "cookie" {
                hasCookieHeader = true
                let sanitized = Self.sanitizeHeaderValue(value)
                if !sanitized.isEmpty { request.setValue(sanitized, forHTTPHeaderField: name) }
            } else {
                request.setValue(value, forHTTPHeaderField: name)
            }
        }

        // 正文：二进制优先，其次文本。URLSession 允许 GET 带正文（波点的播放接口就这么用）。
        if let bytes = Data(base64Encoded: bodyBase64, options: [.ignoreUnknownCharacters]), !bodyBase64.isEmpty {
            request.httpBody = bytes
        } else if !bodyText.isEmpty {
            request.httpBody = Data(bodyText.utf8)
        } else if ["POST", "PUT", "PATCH"].contains(method) {
            request.httpBody = Data()
        }
        // Content-Type 不在这里补：与安卓一致，完全由调用方的 headers 决定。

        if let timeoutMs = call.getInt("timeoutMs"), timeoutMs > 0 {
            request.timeoutInterval = Double(timeoutMs) / 1000.0
        }

        let sendCookies = call.getBool("sendCookies", true)
        let session = redirect == "manual" ? manualRedirectSession : followSession

        // 与安卓一致：调用方没显式给 Cookie 头且没要求 omit 时，把 WebView 罐里的登录态带上。
        func dispatch(cookieHeader: String?) {
            if let cookieHeader = cookieHeader {
                request.setValue(Self.sanitizeHeaderValue(cookieHeader), forHTTPHeaderField: "Cookie")
            }
            let task = session.dataTask(with: request) { data, response, error in
                if let error = error {
                    call.reject(error.localizedDescription, nil, error)
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    call.reject("Empty response")
                    return
                }
                let body = data ?? Data()
                let entries = Self.headerEntries(of: http)
                let responseHeaders: JSArray = entries.map { ["name": $0.name, "value": $0.value] }
                call.resolve([
                    "status": http.statusCode,
                    "headers": responseHeaders,
                    "bodyBase64": body.base64EncodedString(options: []),
                ])

                // 响应里的 Set-Cookie 回写到 WebView（URLSession 这边不存）。
                let setCookies = entries.filter { $0.name.lowercased() == "set-cookie" }
                guard !setCookies.isEmpty else { return }
                let storeUrl = http.url ?? target
                self.onMain {
                    for entry in setCookies {
                        guard
                            let cookie = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": Self.normalizeSetCookie(entry.value)], for: storeUrl).first
                        else { continue }
                        self.cookieStore.setCookie(cookie, completionHandler: nil)
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                }
            }
            task.resume()
        }

        if sendCookies && !hasCookieHeader {
            onMain {
                self.cookieStore.getAllCookies { cookies in
                    let matched = cookies.filter { Self.cookie($0, matches: target) }
                    for cookie in matched { HTTPCookieStorage.shared.setCookie(cookie) }
                    dispatch(cookieHeader: matched.isEmpty ? nil : matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
                }
            }
        } else {
            dispatch(cookieHeader: nil)
        }
    }
}

/// `redirect: "manual"`：不跟随 3xx，把重定向响应本身交回 JS（酷狗/QQ 的登录跳转要读 Location）。
private final class FoliaManualRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?, URLResponse?) -> Void
    ) {
        completionHandler(nil, response)
    }
}

/// 宿主控制器：在 WebView 建好后把 `FoliaNative` 注册进桥。JS 侧按 `window.Capacitor.Plugins.FoliaNative`
/// 取插件，名字必须与 `jsName` 一致，否则桥整体不装（只在控制台留一条 plugin missing）。
public class FoliaViewController: CAPBridgeViewController {
    open override func capacitorDidLoad() {
        bridge?.registerPluginInstance(FoliaNativePlugin())
        bridge?.registerPluginInstance(FoliaQishuiAudioPlugin())
        bridge?.registerPluginInstance(FoliaAnalysisModelsPlugin())
        super.capacitorDidLoad()
    }

    /// 安卓的 WebView 本来就在状态栏下面，上游因此没有任何顶部安全区留白；iOS 上 Capacitor 把 WebView 铺满整屏，
    /// 首页、导航条和播放条都会压到状态栏和 Home 条底下。这里把 WebView 收进窗口的安全区里，露出的一条是窗口底色（黑）。
    /// 安全区取自 window 而不是 view：view 就是 WebView，改了它的 frame 之后它自己的 safeAreaInsets 会变成 0，
    /// 再读就会在“收进去 / 铺满”之间来回跳。
    open override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let webView, let window = view.window else { return }
        let insets = window.safeAreaInsets
        let top = insets.top
        let bottom = max(insets.bottom, 0)
        guard top > 0 || bottom > 0 else { return }
        let bounds = window.bounds
        let target = CGRect(
            x: bounds.minX,
            y: bounds.minY + top,
            width: bounds.width,
            height: max(bounds.height - top - bottom, 1)
        )
        if webView.frame != target {
            webView.frame = target
        }
        // 露出来的状态栏和 Home 条用窗口底色填：应用是暗色的，这里跟着黑，状态栏文字用浅色。
        window.backgroundColor = .black
        window.overrideUserInterfaceStyle = .dark
    }

    open override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
}

/// 决策 4（后台音频走 WebView）的硬性约束：整个生命周期保持 `.playback` 音频会话活跃，
/// 配合 Info.plist 的 `UIBackgroundModes: audio` 让 WKWebView 里的 `<audio>` 在后台继续播。
public enum FoliaAudioSession {
    public static func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            CAPLog.print("⚡️  [FoliaNative] AVAudioSession activation failed: \(error.localizedDescription)")
        }
    }
}
