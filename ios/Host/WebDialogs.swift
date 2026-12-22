import UIKit
import WebKit

extension LabController: WKUIDelegate, WKDownloadDelegate {
    func notify(_ message: String, completion: @escaping () -> Void = {}) {
        guard presentedViewController == nil else { completion(); return }
        let dialog = UIAlertController(title:"GFlight BLE",message:message,preferredStyle:.alert)
        dialog.addAction(UIAlertAction(title:"OK",style:.default) { _ in completion() })
        present(dialog,animated:true)
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        notify(message,completion:completionHandler)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard presentedViewController == nil else { completionHandler(false); return }
        let dialog = UIAlertController(title:"確認",message:message,preferredStyle:.alert)
        dialog.addAction(UIAlertAction(title:"キャンセル",style:.cancel) { _ in completionHandler(false) })
        dialog.addAction(UIAlertAction(title:"OK",style:.default) { _ in completionHandler(true) })
        present(dialog,animated:true)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let name = (suggestedFilename as NSString).lastPathComponent
        guard !name.isEmpty, !name.hasPrefix(".") else { completionHandler(nil); return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            let file = folder.appendingPathComponent(name)
            destinations[ObjectIdentifier(download)] = file
            completionHandler(file)
        } catch { completionHandler(nil) }
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let url = destinations.removeValue(forKey:ObjectIdentifier(download)) else { return }
        let activity = UIActivityViewController(activityItems:[url],applicationActivities:nil)
        activity.popoverPresentationController?.sourceView = view
        activity.popoverPresentationController?.sourceRect = CGRect(x:view.bounds.midX,y:view.bounds.midY,width:1,height:1)
        activity.completionWithItemsHandler = { _,_,_,_ in
            try? FileManager.default.removeItem(at:url.deletingLastPathComponent())
        }
        present(activity,animated:true)
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let url = destinations.removeValue(forKey:ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at:url.deletingLastPathComponent())
        }
        notify("ファイルを保存できませんでした。")
    }
}
