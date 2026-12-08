import Foundation
import GxuFoundation

public struct DataEnvelope<T: Decodable & Sendable>: Decodable, Sendable {
    public let data: T
    public init(data: T) { self.data = data }
}

public protocol BackendAPI: Sendable {
    func get<T: Decodable & Sendable>(_ path: String, query: [String: String], auth: AuthSystem?, as type: T.Type) async throws -> T
    func post<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem?, as type: T.Type) async throws -> T
}

public extension BackendAPI {
    func getData<T: Decodable & Sendable>(_ path: String, query: [String: String] = [:], auth: AuthSystem? = .jw, as type: T.Type) async throws -> T {
        try await get(path, query: query, auth: auth, as: DataEnvelope<T>.self).data
    }

    func postData<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem? = .jw, as type: T.Type) async throws -> T {
        try await post(path, body: body, auth: auth, as: DataEnvelope<T>.self).data
    }
}

public protocol SessionRenewer: Sendable {
    func renew(_ system: AuthSystem) async throws
    func renew(_ system: AuthSystem, rejectedToken: String?) async throws
}

public extension SessionRenewer {
    func renew(_ system: AuthSystem, rejectedToken: String?) async throws {
        try await renew(system)
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

public extension URLSession {
    static func makeNoRedirect(configuration: URLSessionConfiguration = .default, timeout: TimeInterval = 15) -> URLSession {
        configuration.timeoutIntervalForRequest = timeout
        return URLSession(configuration: configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GxuError.network("无效的服务器响应") }
            return (data, http)
        } catch let error as GxuError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            ErrorLog.shared.recordRequest(method: request.httpMethod ?? "GET", url: request.url, failure: "network error \((error as? URLError)?.code.rawValue ?? 0)")
            throw GxuError.network("网络连接失败，请检查网络后重试")
        }
    }
}

public final class BackendClient: BackendAPI {
    public let baseURL: URL
    private let session: URLSession
    private let renewer: (any SessionRenewer)?
    private let tokenProvider: (@Sendable (AuthSystem) -> String?)?

    public init(
        baseURL: URL = GxuConfig.backendBaseURL, session: URLSession,
        renewer: (any SessionRenewer)? = nil, tokenProvider: (@Sendable (AuthSystem) -> String?)? = nil
    ) {
        self.baseURL = baseURL
        self.session = session
        self.renewer = renewer
        self.tokenProvider = tokenProvider
    }

    public static func makeSession(configuration: URLSessionConfiguration = .default) -> URLSession {
        URLSession.makeNoRedirect(configuration: configuration, timeout: 10)
    }

    public var cookieStorage: HTTPCookieStorage {
        session.configuration.httpCookieStorage ?? .shared
    }

    public func get<T: Decodable & Sendable>(_ path: String, query: [String: String], auth: AuthSystem?, as type: T.Type) async throws -> T {
        try GxuJSON.decode(type, from: try await send(try makeRequest("GET", path, query: query), auth: auth))
    }

    public func post<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem?, as type: T.Type) async throws -> T {
        try GxuJSON.decode(type, from: try await send(try makeRequest("POST", path, body: try GxuJSON.encode(body)), auth: auth))
    }

    public func rawPost<Body: Encodable & Sendable>(_ path: String, body: Body) async throws -> (Data, HTTPURLResponse) {
        try await session.performRequest(try makeRequest("POST", path, body: try GxuJSON.encode(body)))
    }

    private func makeRequest(_ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false) else {
            throw GxuError.invalidData("无效的请求地址")
        }
        if !query.isEmpty { components.percentEncodedQuery = QueryString.encode(query) }
        guard let url = components.url else { throw GxuError.invalidData("无效的请求地址") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest, auth: AuthSystem?) async throws -> Data {
        let requestToken = auth.flatMap { tokenProvider?($0) }
        var (data, response) = try await session.performRequest(authorized(request, token: requestToken))
        if let auth, SessionExpiry.isIndicatedBy(response, data: data) {
            guard let renewer else { throw GxuError.sessionExpired(auth) }
            try await renewer.renew(auth, rejectedToken: requestToken)
            (data, response) = try await session.performRequest(authorized(request, token: tokenProvider?(auth)))
            if SessionExpiry.isIndicatedBy(response, data: data) { throw GxuError.sessionExpired(auth) }
        }
        guard (200..<300).contains(response.statusCode) else {
            ErrorLog.shared.recordRequest(method: request.httpMethod ?? "GET", url: request.url, failure: "HTTP \(response.statusCode)")
            throw GxuError.http(status: response.statusCode, message: GxuJSON.errorMessage(in: data))
        }
        return data
    }

    private func authorized(_ request: URLRequest, token: String?) -> URLRequest {
        guard let token else { return request }
        var request = request
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}

public enum SessionExpiry {
    public static func isIndicatedBy(_ response: HTTPURLResponse, data: Data) -> Bool {
        if response.statusCode == 401 { return true }
        if (300..<400).contains(response.statusCode) {
            let location = response.value(forHTTPHeaderField: "Location")?.lowercased() ?? ""
            return location.contains("login") || location.contains("slogin")
        }
        let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.contains("html") {
            let prefix = String(decoding: data.prefix(4096), as: UTF8.self).lowercased()
            return prefix.contains("login_slogin") || prefix.contains("用户登录") || prefix.contains("统一身份认证")
        }
        return false
    }
}
