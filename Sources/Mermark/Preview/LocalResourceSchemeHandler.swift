import Foundation
import UniformTypeIdentifiers
import WebKit

final class LocalResourceSchemeHandler: NSObject, WKURLSchemeHandler {
    private let lock = NSLock()
    private var _baseDirectory: URL?

    var baseDirectory: URL? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _baseDirectory
        }
        set {
            lock.lock()
            _baseDirectory = newValue?.standardizedFileURL
            lock.unlock()
        }
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard
            let requestURL = urlSchemeTask.request.url,
            let baseDirectory,
            requestURL.host == "local"
        else {
            fail(urlSchemeTask, code: .fileNoSuchFile)
            return
        }

        let rawPath = String(requestURL.path.dropFirst())
        guard let decodedPath = rawPath.removingPercentEncoding, !decodedPath.isEmpty else {
            fail(urlSchemeTask, code: .fileNoSuchFile)
            return
        }

        let fileURL = baseDirectory.appendingPathComponent(decodedPath).standardizedFileURL
        let basePath = baseDirectory.path.hasSuffix("/") ? baseDirectory.path : baseDirectory.path + "/"
        guard fileURL.path.hasPrefix(basePath) else {
            fail(urlSchemeTask, code: .fileReadNoPermission)
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let contentType = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            let response = URLResponse(
                url: requestURL,
                mimeType: contentType,
                expectedContentLength: data.count,
                textEncodingName: nil
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func fail(_ task: WKURLSchemeTask, code: CocoaError.Code) {
        task.didFailWithError(CocoaError(code))
    }
}
