import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        extractSharedURL { [weak self] urlString in
            DispatchQueue.main.async {
                if let urlString,
                   let encoded = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                   let appURL = URL(string: "ashdgk://import?url=\(encoded)") {
                    self?.openMainApp(url: appURL)
                }
                self?.extensionContext?.completeRequest(returningItems: nil)
            }
        }
    }

    private func extractSharedURL(completion: @escaping (String?) -> Void) {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let provider = item.attachments?.first else {
            completion(nil)
            return
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { data, _ in
                completion((data as? URL)?.absoluteString)
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { data, _ in
                completion(data as? String)
            }
        } else {
            completion(nil)
        }
    }

    private func openMainApp(url: URL) {
        let selector = sel_registerName("openURL:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector) {
                current.perform(selector, with: url)
                return
            }
            responder = current.next
        }
    }
}
