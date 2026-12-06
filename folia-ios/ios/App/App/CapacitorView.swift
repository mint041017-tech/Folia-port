import SwiftUI
import Capacitor
import CapApp_SPM

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        // FoliaViewController 在 capacitorDidLoad 里注册 FoliaNative 插件（见 CapApp-SPM/Sources）。
        FoliaViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}
