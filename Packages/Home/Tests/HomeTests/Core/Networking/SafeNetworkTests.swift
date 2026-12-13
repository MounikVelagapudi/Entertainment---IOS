// CORE › Data › Networking: `SafeNetwork` = retry + HTTP status → AppResult + URLError → AppError.
// ≈ Android's `SafeNetworkTest` for `safeCall { }` / `mapExceptionToResult` (no real network: closures play the server).

import Foundation
import Testing
@testable import Home

/// ≈ tests for `SafeNetwork.kt` (Android has none; these pin the mapping table).
@Suite struct SafeNetworkTests {
    @Test func `given a 2xx with a body then it is success`() async {
        #expect(await SafeNetwork.safeCall { APIResponse.ok(5) } == .success(5))
    }

    @Test func `given a 2xx with no body then it is an empty response error`() async {
        #expect(await SafeNetwork.safeCall { APIResponse<Int>(code: 204, body: nil, errorBody: nil) } == .error(.network(.emptyResponseError)))
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, AppResult<Int>.error(.network(.noInternetError))),
        (.cannotFindHost, .error(.network(.noInternetError))),
        (.cannotConnectToHost, .error(.network(.connectionError))),
        (.secureConnectionFailed, .error(.network(.connectionError))),
        (.timedOut, .error(.network(.timeoutError))),
        (.badServerResponse, .failure(.networkFailure(.ioFailure))),
    ])
    func `given url errors then they map like the Android exception table`(code: URLError.Code, expected: AppResult<Int>) {
        #expect(SafeNetwork.mapErrorToResult(URLError(code)) == expected)
    }

    @Test func `given bad json then it is a malformed json failure`() async {
        let result: AppResult<Int> = await SafeNetwork.safeCall {
            _ = try JSONDecoder().decode(Int.self, from: Data("nope".utf8))
            return .ok(1)
        }
        #expect(result == .failure(.networkFailure(.malformedJsonFailure)))
    }

    @Test func `given transient failures then it retries twice with 400 ms gaps, then gives up`() async {
        let attempts = StateStream(0)
        let sleeps = StateStream<[Duration]>([])
        let result: AppResult<Int> = await SafeNetwork.safeCall(sleep: { d in sleeps.update { $0.append(d) } }) {
            attempts.update { $0 += 1 }
            throw URLError(.timedOut)
        }
        #expect(attempts.value == 3 && sleeps.value == [.milliseconds(400), .milliseconds(400)])
        #expect(result == .error(.network(.timeoutError)))
    }

    @Test func `given a transient failure then a later success wins`() async {
        let attempts = StateStream(0)
        let result: AppResult<Int> = await SafeNetwork.safeCall(sleep: { _ in }) {
            attempts.update { $0 += 1 }
            if attempts.value == 1 { throw URLError(.cannotConnectToHost) }
            return .ok(7)
        }
        #expect(result == .success(7) && attempts.value == 2)
    }

    @Test func `given a non transient failure then it does not retry`() async {
        let attempts = StateStream(0)
        let _: AppResult<Int> = await SafeNetwork.safeCall(sleep: { _ in }) { attempts.update { $0 += 1 }; throw URLError(.badURL) }
        #expect(attempts.value == 1)
    }

    @Test func `given a parsable error body then the status picks the error type`() {
        let body = try! JSONEncoder().encode(ErrorResponse(httpStatusCode: 401, message: "Not Authenticated", serviceErrorCode: 75001))
        #expect(SafeNetwork.responseToResult(APIResponse<Int>(code: 401, body: nil, errorBody: body))
                == .error(.api(.unAuthenticatedError(code: 401, serviceErrorCode: 75001, message: "Not Authenticated"))))
        #expect(SafeNetwork.responseToResult(APIResponse<Int>(code: 404, body: nil, errorBody: body))
                == .failure(.apiFailure(.notFoundFailure(code: 401, serviceErrorCode: 75001, message: "Not Authenticated"))))
        #expect(SafeNetwork.responseToResult(APIResponse<Int>(code: 500, body: nil, errorBody: body))
                == .failure(.apiFailure(.internalServerFailure(code: 401, serviceErrorCode: 75001, message: "Not Authenticated"))))
        #expect(SafeNetwork.responseToResult(APIResponse<Int>(code: 418, body: nil, errorBody: body))
                == .failure(.apiFailure(.serverFailure(code: 401, serviceErrorCode: 75001, message: "Not Authenticated"))))
    }

    @Test func `given a tmdb style error body then it falls back to the status code and raw text`() {
        let body = Data(#"{"status_code":7,"status_message":"Invalid API key"}"#.utf8)
        guard case .error(.api(.unAuthenticatedError(let code, let service, let message))) =
                SafeNetwork.responseToResult(APIResponse<Int>(code: 401, body: nil, errorBody: body)) else {
            Issue.record("wrong case"); return
        }
        #expect(code == 401 && service == 401 && message.contains("Invalid API key"))
    }

    @Test func `given an error status with no body then it is an empty response failure`() {
        #expect(SafeNetwork.responseToResult(APIResponse<Int>(code: 500, body: nil, errorBody: nil)) == .failure(.networkFailure(.emptyResponseFailure)))
    }

    @Test func `given no api key then the client answers 401 with a how-to message`() async throws {
        let response = try await URLSessionHomeScreenAPI(apiKey: "").getTrendingMovies()
        #expect(response.code == 401)
        let result = SafeNetwork.responseToResult(response)
        #expect(result.appError?.description.contains("TMDB API key missing") == true)
    }

    @Test func `given errors then the description matches kotlin's toString`() {
        #expect(AppError.network(.noInternetError).description == "NoInternetError")
        #expect(AppError.networkFailure(.malformedJsonFailure).description == "MalformedJsonFailure")
    }
}
