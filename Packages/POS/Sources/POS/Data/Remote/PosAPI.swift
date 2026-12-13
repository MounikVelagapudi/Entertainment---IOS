import Foundation

/// The POS backend's endpoints ≈ Android's Retrofit `interface PosApi`. Served by `MockPosServer` (see README).
/// Failures are thrown: `URLError` (≈ IOException) or `PosAPIError.http` (≈ HttpException).
protocol PosAPI: Sendable {
    func postTransaction(idempotencyKey: String, body: TransactionRequest) async throws -> TransactionResponse

    /// Stands in for "backend creates + confirms a PaymentIntent / captures a PayPal order".
    /// Card data never goes through our API in the real thing.
    func createPayment(idempotencyKey: String, body: PaymentDTO) async throws -> PaymentResponse

    func createRefund(idempotencyKey: String, body: RefundDTO) async throws -> RefundResponse
}

/// A non-2xx answer, with its body so callers can read the error code ≈ Retrofit's `HttpException`
/// (`e.code()` + `e.response()?.errorBody()`).
struct PosAPIError: Error, Equatable {
    let code: Int
    let body: Data

    /// Reads the JSON error body ≈ `json.decodeFromString<PosErrorResponse>(errorBody)`, `nil` if unreadable.
    var errorResponse: PosErrorResponse? { try? JSONDecoder().decode(PosErrorResponse.self, from: body) }
}

// MARK: - JSON shapes ≈ the `@Serializable` DTOs in PosApi.kt. `Codable` ignores unknown keys (≈ ignoreUnknownKeys).

struct TransactionRequest: Codable, Sendable, Equatable {
    let clientTransactionId: String
    let createdAtMillis: Int64
    let currency: String
    let totalCents: Int64
    let items: [TransactionItemDTO]
    var paymentMethod: String = "CASH"
    var paymentReference: String? = nil
    var managerOverride: Bool = false
}

struct TransactionItemDTO: Codable, Sendable, Equatable {
    let barcode: String
    let name: String
    let unitPriceCents: Int64
    let quantity: Int
}

struct TransactionResponse: Codable, Sendable, Equatable {
    let reference: String
    let status: String
    let receivedAtMillis: Int64
}

/// Error body for 4xx. 409 + INVENTORY_EXHAUSTED is the offline-oversell case.
struct PosErrorResponse: Codable, Sendable, Equatable {
    let error: String
    var conflictingBarcode: String? = nil
    var clientTransactionId: String? = nil
    var declineCode: String? = nil
}

struct PaymentDTO: Codable, Sendable, Equatable {
    /// stripe_terminal | stripe | paypal
    let provider: String
    let amountCents: Int64
    var currency: String = "USD"
    /// Test card number for the simulator; a real integration never sends a card number.
    var testCardNumber: String? = nil
}

struct PaymentResponse: Codable, Sendable, Equatable {
    let id: String
    let status: String
    var last4: String? = nil
}

struct RefundDTO: Codable, Sendable, Equatable {
    let paymentReference: String
    let amountCents: Int64
}

struct RefundResponse: Codable, Sendable, Equatable {
    let id: String
    let status: String
}

/// The real HTTP client ≈ what Retrofit generates from `PosApi` (+ the POS module's own OkHttpClient).
/// Its `URLSession` sends everything to `MockPosURLProtocol`, so nothing leaves the device.
struct URLSessionPosAPI: PosAPI {
    static let baseURL = URL(string: "https://pos.mock.local/")!

    let baseURL: URL
    let session: URLSession

    func postTransaction(idempotencyKey: String, body: TransactionRequest) async throws -> TransactionResponse {
        try await post("v1/transactions", key: idempotencyKey, body: body)
    }

    func createPayment(idempotencyKey: String, body: PaymentDTO) async throws -> PaymentResponse {
        try await post("v1/payments", key: idempotencyKey, body: body)
    }

    func createRefund(idempotencyKey: String, body: RefundDTO) async throws -> RefundResponse {
        try await post("v1/refunds", key: idempotencyKey, body: body)
    }

    private func post<Body: Encodable, Response: Decodable>(_ path: String, key: String, body: Body) async throws -> Response {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "Idempotency-Key") // ≈ `@Header("Idempotency-Key")`
        request.httpBody = try JSONEncoder().encode(body)             // ≈ `@Body`
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else { throw PosAPIError(code: http.statusCode, body: data) }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
