import SwiftUI
import WebKit

// The browser link opens a local copy of the same index.html. No web server or
// externally supplied URL is ever passed to the privileged view.
struct LabView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> LabController { LabController() }
    func updateUIViewController(_ uiViewController: LabController, context: Context) {}
    static func dismantleUIViewController(_ controller: LabController, coordinator: ()) {
        controller.shutdown()
    }
}

@MainActor
final class LabController: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let page = Bundle.main.url(forResource:"index",withExtension:"html")
    private var web: WKWebView?
    private let session = UUID().uuidString
    private var ready = false
    var destinations: [ObjectIdentifier:URL] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let page,
              let picker = Bundle.main.url(forResource:"isolated", withExtension:"js"),
              let bridge = Bundle.main.url(forResource:"adapter", withExtension:"js"),
              let isolated = try? String(contentsOf:picker,encoding:.utf8),
              let adapter = try? String(contentsOf:bridge,encoding:.utf8) else {
            let label = UILabel()
            label.text = "実験ファイルがありません。ビルド設定を確認してください。"
            label.numberOfLines = 0
            view = label
            return
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        let scripts = config.userContentController
        scripts.addScriptMessageHandler(self, contentWorld:.defaultClient, name:"flight")
        scripts.addUserScript(WKUserScript(source:isolated, injectionTime:.atDocumentEnd,
                                          forMainFrameOnly:true, in:.defaultClient))
        scripts.addUserScript(WKUserScript(source:"(() => { const gflightBundledPage=true;\n" + adapter + "\n})();",
                                          injectionTime:.atDocumentEnd,forMainFrameOnly:true,in:.page))
        let browser = WKWebView(frame:.zero,configuration:config)
        web = browser
        view = browser
        browser.navigationDelegate = self
        browser.uiDelegate = self
        browser.loadFileURL(page,allowingReadAccessTo:page)
    }

    func shutdown() {
        ready = false
        Radio.shared.clear("画面終了")
        web?.configuration.userContentController.removeScriptMessageHandler(forName:"flight", contentWorld:.defaultClient)
        web?.stopLoading()
        web = nil
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard ready, message.name == "flight", message.webView === web,
              message.frameInfo.isMainFrame, web?.url == page,
              var m = message.body as? Message, let key = m["key"] as? String,
              key.count == 32, key.allSatisfy({ $0.isHexDigit }),
              let op = m["op"] as? String,
              ["scan","list","open","watch","tx","tick","close"].contains(op),
              UIApplication.shared.applicationState != .background || op == "close" else {
            replyHandler(nil,"実験画面を前面にしてください"); return
        }
        m["owner"] = session + "-" + key
        Radio.shared.handle(m) { response in replyHandler(response,nil) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload && navigationAction.request.url?.scheme == "blob" &&
           navigationAction.sourceFrame.isMainFrame && ready {
            decisionHandler(.download)
        } else if !ready && navigationAction.targetFrame?.isMainFrame == true && navigationAction.request.url == page {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = webView.url == page
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        Radio.shared.clear("表示プロセス停止")
        notify("実験画面が停止しました。機体の状態を直接確認してください。")
    }
}
