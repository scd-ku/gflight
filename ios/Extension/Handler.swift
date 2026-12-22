import Foundation
import SafariServices

final class Handler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let input = item?.userInfo?[SFExtensionMessageKey] as? Message ?? [:]
        DispatchQueue.main.async {
            Radio.shared.handle(input) { result in
                let response = NSExtensionItem()
                response.userInfo = [SFExtensionMessageKey: result]
                context.completeRequest(returningItems: [response], completionHandler: nil)
            }
        }
    }
}

