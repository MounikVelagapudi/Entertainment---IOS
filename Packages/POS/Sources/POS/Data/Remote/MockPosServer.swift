import Foundation
import os

/// Fake backend ≈ Android's `MockPosInterceptor`. Answers requests itself, so nothing leaves the device --
/// but the network monitor still uses the real (or Sync Lab's simulated) network state.
///
/// Every POST needs an Idempotency-Key; a repeated key gets the first response back (DUPLICATE for
/// transactions), which is how Stripe/PayPal behave too. Full contract in the README.
final class MockPosServer: Sendable {

    /// One HTTP answer: status code + JSON body.
    struct Response: Sendable, Equatable {
        let status: Int
        let body: Data
        var json: String { String(decoding: body, as: UTF8.self) }
    }

    private struct State {
        var transactionRefs: [String: String] = [:]
        var paymentResponses: [String: Response] = [:]
        var refundResponses: [String: Response] = [:]
    }

    let backend: MockBackend
    /// A number in 0..<100 ≈ `random.nextInt(100)`. Injectable so tests can pick outcomes.
    private let randomPercent: @Sendable () -> Int
    private let now: @Sendable () -> Int64
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(
        backend: MockBackend,
        randomPercent: @escaping @Sendable () -> Int = { Int.random(in: 0..<100) },
        now: @escaping @Sendable () -> Int64 = { currentTimeMillis() }
    ) {
        self.backend = backend
        self.randomPercent = randomPercent
        self.now = now
    }

    /// Handles one request ≈ `intercept(chain)`. Pure: no waiting (the URLProtocol adds the latency).
    func handle(method: String, path: String, idempotencyKey: String?, body: Data) -> Response {
        guard method == "POST" else { return error(404, "NOT_FOUND") }
        guard let key = idempotencyKey else { return error(400, "MISSING_IDEMPOTENCY_KEY") }

        switch path {
        case "/v1/transactions": return postTransaction(body, key: key)
        case "/v1/payments": return postPayment(body, key: key)
        case "/v1/refunds": return postRefund(body, key: key)
        default: return error(404, "NOT_FOUND")
        }
    }

    private func postTransaction(_ body: Data, key: String) -> Response {
        // Replay check comes before stock -- a retried sale we already took must not 409.
        if let reference = state.withLock({ $0.transactionRefs[key] }) {
            return accepted(reference, status: 200, statusText: "DUPLICATE")
        }
        // Random 503s only here, so checkout itself stays predictable.
        if randomPercent() < backend.failureRatePercent.value {
            return error(503, "SERVICE_UNAVAILABLE")
        }
        guard let sale = try? JSONDecoder().decode(TransactionRequest.self, from: body) else {
            return error(400, "BAD_REQUEST")
        }
        if let short = backend.tryReserve(sale.items, override: sale.managerOverride) {
            return encode(409, PosErrorResponse(error: "INVENTORY_EXHAUSTED", conflictingBarcode: short, clientTransactionId: sale.clientTransactionId))
        }
        let reference = "TXN-" + key.suffix(8).uppercased()
        state.withLock { $0.transactionRefs[key] = reference }
        return accepted(reference, status: 201, statusText: "ACCEPTED")
    }

    private func postPayment(_ body: Data, key: String) -> Response {
        if let stored = state.withLock({ $0.paymentResponses[key] }) { return stored }
        guard let payment = try? JSONDecoder().decode(PaymentDTO.self, from: body) else {
            return error(400, "BAD_REQUEST")
        }
        let declineCode: String? = switch payment.testCardNumber {
        case "4000000000000002": "generic_decline"
        case "4000000000009995": "insufficient_funds"
        default: nil
        }
        let response: Response
        if let declineCode {
            response = encode(402, PosErrorResponse(error: "card_declined", declineCode: declineCode))
        } else {
            let prefix = payment.provider == "paypal" ? "PAYID-" : "pi_"
            response = encode(200, PaymentResponse(
                id: prefix + UUID().uuidString.lowercased().prefix(12),
                status: "succeeded",
                last4: payment.testCardNumber.map { String($0.suffix(4)) }
            ))
        }
        state.withLock { $0.paymentResponses[key] = response }
        return response
    }

    private func postRefund(_ body: Data, key: String) -> Response {
        if let stored = state.withLock({ $0.refundResponses[key] }) { return stored }
        guard let refund = try? JSONDecoder().decode(RefundDTO.self, from: body) else {
            return error(400, "BAD_REQUEST")
        }
        let response = encode(200, RefundResponse(id: "re_" + refund.paymentReference.suffix(8), status: "succeeded"))
        state.withLock { $0.refundResponses[key] = response }
        return response
    }

    private func accepted(_ reference: String, status: Int, statusText: String) -> Response {
        encode(status, TransactionResponse(reference: reference, status: statusText, receivedAtMillis: now()))
    }

    private func error(_ status: Int, _ code: String) -> Response {
        encode(status, PosErrorResponse(error: code))
    }

    private func encode<T: Encodable>(_ status: Int, _ value: T) -> Response {
        Response(status: status, body: (try? JSONEncoder().encode(value)) ?? Data())
    }
}

/// Plugs `MockPosServer` into `URLSession` ≈ adding `MockPosInterceptor` to the POS module's own OkHttpClient.
/// **`URLProtocol`** answers requests itself instead of using the network (≈ an Interceptor that never calls
/// `chain.proceed()`). Servers are looked up by host, so tests can each have their own.
final class MockPosURLProtocol: URLProtocol, @unchecked Sendable {

    private static let servers = OSAllocatedUnfairLock<[String: MockPosServer]>(initialState: [:])

    static func register(_ server: MockPosServer, host: String) {
        servers.withLock { $0[host] = server }
    }

    /// A `URLSession` whose requests all go to the mock ≈ `OkHttpClient.Builder().addInterceptor(mock)`.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockPosURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host(),
              let server = Self.servers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = server.handle(
            method: request.httpMethod ?? "GET",
            path: url.path(),
            idempotencyKey: request.value(forHTTPHeaderField: "Idempotency-Key"),
            body: request.httpBody ?? Self.readAll(request.httpBodyStream)
        )
        // The simulated latency, without blocking a thread ≈ `Thread.sleep(latency)` in the interceptor.
        let delay = Double(server.backend.latencyMs.value) / 1000
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: response.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    private static func readAll(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
