// SUPPORT › A fake HTTP server for the REAL `URLSession` code ≈ OkHttp's `MockWebServer` (or an Interceptor).
//
// **`URLProtocol`** is Apple's hook for intercepting requests: register it on a `URLSessionConfiguration`
// and every request that session makes comes here instead of the internet. Tests set `respond` to choose the
// answer, then read `requests` to check what was sent ≈ `mockWebServer.enqueue(...)` + `takeRequest()`.

import Foundation

/// **`nonisolated`**: the URL loading system calls this class on its own background thread, not the main one.
nonisolated final class StubURLProtocol: URLProtocol {
    /// One stub per test session, keyed by a header, so parallel tests don't see each other's answers.
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) -> (Int, Data)] = [:]
    nonisolated(unsafe) private static var recorded: [String: [URLRequest]] = [:]
    private static let lock = NSLock()
    private static let idHeader = "X-Stub-Id"

    /// A `URLSession` whose requests are answered by `respond` ≈ `OkHttpClient` pointed at a MockWebServer.
    static func session(_ respond: @escaping @Sendable (URLRequest) -> (Int, Data)) -> (URLSession, id: String) {
        let id = UUID().uuidString
        lock.withLock { handlers[id] = respond; recorded[id] = [] }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpAdditionalHeaders = [idHeader: id]       // tags every request from this session
        return (URLSession(configuration: config), id)
    }

    /// Requests the session made, in order ≈ `mockWebServer.takeRequest()`.
    static func requests(_ id: String) -> [URLRequest] { lock.withLock { recorded[id] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: Self.idHeader) ?? ""
        let handler = Self.lock.withLock { () -> (@Sendable (URLRequest) -> (Int, Data))? in
            Self.recorded[id, default: []].append(request)
            return Self.handlers[id]
        }
        let (code, body) = handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
