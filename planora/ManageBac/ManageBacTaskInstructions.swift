import Foundation
import WebKit

@MainActor
final class ManageBacTaskInstructions: NSObject, WKNavigationDelegate {
    struct BatchResult: Decodable {
        let url: String
        let instructions: String?
    }

    static func cachedChecks(for tasks: [PlanoraTask], schoolHost: String) -> [URL: Date] {
        var checks: [URL: Date] = [:]
        for task in tasks where task.externalSource == .manageBac && !task.isDeleted {
            guard let checked = task.remoteInstructionsCheckedAt,
                  let url = destination(task.externalURLString, schoolHost: schoolHost) else { continue }
            checks[url] = max(checks[url] ?? .distantPast, checked)
        }
        return checks
    }

    static func syncURLs(for records: [ManageBacTaskRecord], schoolHost: String, mode: ManageBacSyncMode,
                         checked: [URL: Date], now: Date = Date()) -> [URL] {
        let maximum = mode == .quick ? 8 : 16
        let cooldown: TimeInterval = mode == .quick ? 6 * 3_600 : 24 * 3_600
        var ranked: [(url: URL, status: Int, date: Date, index: Int)] = []
        var inline = Set<URL>()
        for (index, record) in records.enumerated() {
            guard let url = destination(record.detailURL, schoolHost: schoolHost) else { continue }
            if normalized(record.instructions) != nil { inline.insert(url) }
            if let last = checked[url], now.timeIntervalSince(last) < cooldown { continue }
            switch record.remoteStatus {
            case .past, .completed:
                continue
            case .overdue:
                ranked.append((url, 1, record.deadline ?? .distantFuture, index))
            default:
                ranked.append((url, 0, record.deadline ?? .distantFuture, index))
            }
        }
        var seen = Set<URL>()
        let ordered = ranked.sorted {
            ($0.status, inline.contains($0.url) ? 1 : 0, $0.date, $0.index)
                < ($1.status, inline.contains($1.url) ? 1 : 0, $1.date, $1.index)
        }
        var urls: [URL] = []
        for candidate in ordered where seen.insert(candidate.url).inserted {
            urls.append(candidate.url)
            if urls.count == maximum { break }
        }
        return urls
    }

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
              parts.percentEncodedPath.range(of: #"^/student/(?:classes/[0-9]+/(?:core_tasks|tasks)|tasks)/[0-9]+/?$"#,
                                             options: .regularExpression) != nil else { return nil }
        parts.query = nil
        parts.fragment = nil
        if parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath.removeLast() }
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
                configuration.defaultWebpagePreferences.allowsContentJavaScript = true
                #if os(macOS)
                configuration.preferences.inactiveSchedulingPolicy = .none
                #endif
                let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: configuration)
                webView = view
                view.navigationDelegate = self
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(15)) } catch { return }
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
        guard matchesTarget(action.request.url), action.request.httpMethod == "GET" else {
            finish(.failure(ManageBacConnectionError.invalidResponse))
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard let http = response.response as? HTTPURLResponse, matchesTarget(http.url),
              response.isForMainFrame, response.canShowMIMEType, (200..<300).contains(http.statusCode) else {
            finish(.failure(ManageBacConnectionError.invalidResponse))
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                let first = try await webView.callAsyncJavaScript(Self.script, arguments: [:], in: nil, contentWorld: .defaultClient)
                if let normalized = Self.normalized(first as? String) {
                    finish(.success(normalized))
                    return
                }
                // Completed or Turbo-rendered tasks may hydrate rich-text previews shortly after didFinish.
                try? await Task.sleep(for: .milliseconds(150))
                let retried = try await webView.callAsyncJavaScript(Self.script, arguments: [:], in: nil, contentWorld: .defaultClient)
                finish(.success(Self.normalized(retried as? String)))
            } catch { finish(.failure(error)) }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(error))
    }

    private func matchesTarget(_ url: URL?) -> Bool {
        guard let target, let url else { return false }
        if Self.destination(url.absoluteString, schoolHost: target.host) == target { return true }
        guard let scheme = url.scheme?.lowercased(), scheme == "https",
              url.host?.lowercased() == target.host?.lowercased() else { return false }
        let lowerPath = url.path.lowercased()
        return lowerPath.hasPrefix("/student/") && !lowerPath.contains("login") && !lowerPath.contains("sign_in")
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

    private static let extractor = #"""
    const instructionMarkers = '[data-task-description],[data-task-instructions],.task-description,.task-instructions,.assignment-description,.f-task-description,.f-task-instructions,[data-testid="task-description"],[data-testid="task-instructions"]';
    const readInstructions = doc => {
      if (doc.querySelector('input[type="password"]')) return null;
      const main = doc.querySelector('main,#main-content,[role="main"]') || doc.body || doc;
      if (!main) return null;
      const ignore = 'nav,aside,footer,form,script,style,template,button,input,[hidden],[aria-hidden="true"],.comments,.submission';
      const headings = 'h1,h2,h3,h4,h5,h6,dt,legend,[role="heading"]';
      const labels = /^(description|instructions|task description|task instructions|assignment description|任务说明|作业说明|任务描述|任務說明|作業說明|任務描述)\s*[:：]?$/i;
      const line = 'p,div,article,section,blockquote,dd,li,h1,h2,h3,h4,h5,h6';
      const readText = node => {
        if (node.nodeType === 3) return (node.nodeValue || '').replace(/\s+/g, ' ');
        if (node.nodeType !== 1 || node.matches(ignore)) return '';
        if (node.matches('br')) return '\n';
        const value = Array.from(node.childNodes, readText).join('');
        if (node.matches(headings) && labels.test(value.trim())) return '';
        return node.matches(line) ? '\n' + value + '\n' : value;
      };
      const text = nodes => nodes.map(readText).join('\n').split('\n')
        .map(value => value.trim()).filter(Boolean).join('\n').trim();
      const usable = value => value.length > 0 && value.length <= 12000 && !labels.test(value);
      for (const heading of main.querySelectorAll('.core-task-details > .h4')) {
        if (heading.closest(ignore) || !labels.test(heading.textContent.trim())) continue;
        const richText = heading.nextElementSibling?.querySelector('[data-controller~="rte-preview"]');
        if (!richText || richText.closest(ignore)) continue;
        const value = text([richText]);
        if (usable(value)) return value;
      }
      for (const node of main.querySelectorAll(instructionMarkers)) {
        if (node.closest(ignore)) continue;
        const value = text([node]);
        if (usable(value)) return value;
      }
      for (const heading of main.querySelectorAll(headings + ',.field-label,.control-label')) {
        if (heading.closest(ignore) || !labels.test(heading.textContent.trim())) continue;
        const blocks = [];
        for (let node = heading.nextElementSibling; node && blocks.length < 12; node = node.nextElementSibling) {
          if (!node.matches('p,div,dd,article,section,ul,ol,blockquote') ||
              node.matches(ignore) || node.querySelector(headings + ',form')) break;
          blocks.push(node);
          // A container is the complete labeled field; don't consume adjacent sections.
          if (!node.matches('p,blockquote')) break;
        }
        const value = text(blocks);
        if (usable(value)) return value;
      }
      return null;
    };
    """#

    static let script = extractor + "\nreturn readInstructions(document);"

    static let batchScript = extractor + #"""

    const tasks = Array.isArray(taskURLs) ? taskURLs.slice(0, 24) : [];
    const results = [];
    const controller = new AbortController();
    const limit = setTimeout(() => controller.abort(), budgetMilliseconds);
    let index = 0;
    const worker = async () => {
      while (index < tasks.length && !controller.signal.aborted) {
        const url = new URL(tasks[index++]);
        if (url.origin !== location.origin ||
            !/^\/student\/(?:classes\/[0-9]+\/(?:core_tasks|tasks)|tasks)\/[0-9]+$/.test(url.pathname) ||
            url.search || url.hash || url.username || url.password) continue;
        let instructions = null;
        const request = new AbortController();
        const stopRequest = () => request.abort();
        controller.signal.addEventListener('abort', stopRequest, { once: true });
        const timeout = setTimeout(stopRequest, 3500);
        try {
          const options = { credentials: 'same-origin', redirect: 'manual',
                            signal: request.signal, headers: { Accept: 'text/html' } };
          let response = await fetch(url, options);
          if (response.type === 'opaqueredirect') response = await fetch(url.href + '/', options);
          if (response.ok && /text\/html/i.test(response.headers.get('content-type') || '') &&
              Number(response.headers.get('content-length') || 0) <= 1500000) {
            const html = await response.text();
            if (html.length <= 1500000) {
              const source = document.createElement('template');
              source.innerHTML = html;
              instructions = readInstructions(source.content);
            }
          }
        } catch (_) {
          // An unavailable detail cannot fail the task-list sync.
        } finally {
          clearTimeout(timeout);
          controller.signal.removeEventListener('abort', stopRequest);
          results.push({ url: url.href, instructions });
        }
      }
    };
    try {
      await Promise.all(Array.from({ length: 6 }, worker));
      return JSON.stringify(results);
    } finally {
      clearTimeout(limit);
    }
    """#
}
