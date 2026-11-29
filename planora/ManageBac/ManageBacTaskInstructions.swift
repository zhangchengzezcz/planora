import Foundation
import WebKit

@MainActor
final class ManageBacTaskInstructions: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var target: URL?
    private var result: CheckedContinuation<String?, any Error>?
    private var timeout: Task<Void, Never>?

    static func normalized(_ text: String?) -> String? {
        guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, value.utf16.count <= 12_000 else { return nil }
        return value
    }

    static func destination(_ address: String?, schoolHost: String?) -> URL? {
        guard let address, let schoolHost, let school = ManageBacWebSession.schoolHomeURL(for: schoolHost),
              var parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              parts.host?.lowercased() == school.host, parts.user == nil, parts.password == nil,
              parts.port == nil,
              parts.percentEncodedPath.range(of: #"^/student/(?:classes/[0-9]+/core_tasks|tasks)/[0-9]+/?$"#,
                                             options: .regularExpression) != nil else { return nil }
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    func read(_ address: URL, schoolHost: String) async throws -> String? {
        guard result == nil, let url = Self.destination(address.absoluteString, schoolHost: schoolHost)
        else { throw ManageBacConnectionError.unsupportedAddress }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.result = continuation
                target = url
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .default()
                configuration.defaultWebpagePreferences.allowsContentJavaScript = false
                #if os(macOS)
                configuration.preferences.inactiveSchedulingPolicy = .none
                #endif
                let view = WKWebView(frame: .zero, configuration: configuration)
                webView = view
                view.navigationDelegate = self
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(12)) } catch { return }
                    self?.finish(.failure(ManageBacConnectionError.invalidResponse))
                }
                view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.failure(CancellationError())) }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true else { return .cancel }
        guard action.request.url == target, action.request.httpMethod == "GET" else {
            finish(.failure(ManageBacConnectionError.invalidResponse))
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard let http = response.response as? HTTPURLResponse, http.url == target,
              response.isForMainFrame, response.canShowMIMEType, (200..<300).contains(http.statusCode) else {
            finish(.failure(ManageBacConnectionError.invalidResponse))
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                let value = try await webView.callAsyncJavaScript(Self.script, arguments: [:], in: nil, contentWorld: .defaultClient)
                finish(.success(Self.normalized(value as? String)))
            } catch { finish(.failure(error)) }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(error))
    }

    private func finish(_ value: Result<String?, any Error>) {
        let continuation = result
        result = nil
        timeout?.cancel()
        timeout = nil
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        webView = nil
        target = nil
        continuation?.resume(with: value)
    }

    static let script = #"""
    const main = document.querySelector('main, #main-content, [role="main"]');
    if (!main || document.querySelector('input[type="password"]')) return null;
    const marked = main.querySelectorAll('[data-task-description], [data-task-instructions], .task-description, .task-instructions, .assignment-description, .f-task-description, .f-task-instructions');
    const labels = /^(description|instructions|task description|task instructions|assignment description|任务说明|作业说明|任务描述|任務說明|作業說明|任務描述)\s*[:：]?$/i;
    const adjacent = Array.from(main.querySelectorAll('h2,h3,h4,h5,dt,[role="heading"]'))
      .filter(node => labels.test(node.innerText.trim()))
      .map(node => node.nextElementSibling).filter(node => node && node.matches('p,div,dd,article,section,ul,ol'));
    for (const node of [...marked, ...adjacent]) {
      if (node.closest('form, nav, aside, footer, [hidden], [aria-hidden="true"]') ||
          node.querySelector('form,nav,aside,footer,h1,h2,h3,h4,h5,[role="heading"],input')) continue;
      const text = node.innerText?.trim();
      if (text && text.length <= 12000 && !labels.test(text)) return text;
    }
    return null;
    """#
}
