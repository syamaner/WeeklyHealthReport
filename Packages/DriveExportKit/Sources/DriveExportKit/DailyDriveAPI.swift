import Foundation

/// A thrown value that may carry a server-requested delay before the next attempt.
public protocol RetryAfterCarrying {
    var retryAfter: Duration? { get }
}

/// Thrown by `DailyDriveAPI` for a rate-limit response (429, or 403 with the reason
/// `userRateLimitExceeded`) in place of `DailyDriveAPI.Failure.httpStatus`, so the parsed
/// `Retry-After` delay can travel with it. `failure` is the status the API would otherwise
/// have thrown; `DailyDriveAPI.Failure.unwrapped(_:)` returns it.
public struct DailyDriveRateLimitResponse: Error, RetryAfterCarrying, Equatable, Sendable {
    public let failure: DailyDriveAPI.Failure
    public let retryAfter: Duration?

    public init(failure: DailyDriveAPI.Failure, retryAfter: Duration?) {
        self.failure = failure
        self.retryAfter = retryAfter
    }
}

public struct DailyDriveAPI: DailyDriveSessionTransporting, @unchecked Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case invalidResponse
        case httpStatus(Int, String?)

        /// The API failure inside `error`: the error itself, or the status a rate-limit
        /// carrier holds. Nil for any other error.
        public static func unwrapped(_ error: Error) -> Failure? {
            if let failure = error as? Failure { return failure }
            if let limited = error as? DailyDriveRateLimitResponse { return limited.failure }
            return nil
        }
    }

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            configuration.timeoutIntervalForResource = 60
            configuration.waitsForConnectivity = false
            self.session = URLSession(configuration: configuration)
        }
    }

    public func account(accessToken: String) async throws -> DailyDriveAccount {
        let fields = "user(permissionId,displayName,emailAddress)"
        let url = try endpoint("https://www.googleapis.com/drive/v3/about", query: [
            URLQueryItem(name: "fields", value: fields)
        ])
        let data = try await request(url: url, accessToken: accessToken)
        struct Response: Decodable {
            struct User: Decodable {
                let permissionId: String
                let displayName: String?
                let emailAddress: String?
            }
            let user: User
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        return DailyDriveAccount(
            id: response.user.permissionId,
            displayName: response.user.displayName ?? "Google account",
            emailAddress: response.user.emailAddress ?? "Address unavailable"
        )
    }

    public func createFolder(
        id: String,
        accessToken: String,
        accountID: String
    ) async throws -> DailyDriveFolder {
        let url = try endpoint("https://www.googleapis.com/drive/v3/files", query: [
            URLQueryItem(name: "fields", value: Self.folderFields)
        ])
        let body = try JSONSerialization.data(withJSONObject: [
            "id": id,
            "name": DailyDriveConsentPolicy.defaultExportFolderName,
            "mimeType": DailyDriveConsentPolicy.folderMIMEType
        ], options: [.sortedKeys])
        return try await folderRequest(
            url: url,
            method: "POST",
            body: body,
            accessToken: accessToken,
            accountID: accountID
        )
    }

    public func folder(
        id: String,
        accessToken: String,
        accountID: String
    ) async throws -> DailyDriveFolder {
        let url = try fileEndpoint(id: id, query: [
            URLQueryItem(name: "fields", value: Self.folderFields)
        ])
        return try await folderRequest(
            url: url,
            method: "GET",
            body: nil,
            accessToken: accessToken,
            accountID: accountID
        )
    }

    public func generateFileID(accessToken: String) async throws -> String {
        let url = try endpoint("https://www.googleapis.com/drive/v3/files/generateIds", query: [
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "space", value: "drive"),
            URLQueryItem(name: "type", value: "files")
        ])
        let data = try await request(url: url, accessToken: accessToken)
        struct Response: Decodable { let ids: [String] }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.ids.count == 1, let id = response.ids.first, !id.isEmpty else {
            throw Failure.invalidResponse
        }
        return id
    }

    public func createFile(
        _ descriptor: DailyDriveUploadDescriptor,
        content: Data,
        accessToken: String
    ) async throws {
        let url = try endpoint("https://www.googleapis.com/upload/drive/v3/files", query: [
            URLQueryItem(name: "uploadType", value: "multipart"),
            URLQueryItem(name: "fields", value: Self.fileFields)
        ])
        let metadata: [String: Any] = [
            "id": descriptor.id,
            "name": descriptor.name,
            "mimeType": "application/json",
            "parents": [descriptor.parentID],
            "appProperties": descriptor.appProperties
        ]
        _ = try await uploadRequest(
            url: url,
            method: "POST",
            metadata: metadata,
            content: content,
            accessToken: accessToken
        )
    }

    public func updateFile(
        _ descriptor: DailyDriveUploadDescriptor,
        content: Data,
        accessToken: String
    ) async throws {
        let url = try uploadFileEndpoint(id: descriptor.id, query: [
            URLQueryItem(name: "uploadType", value: "multipart"),
            URLQueryItem(name: "fields", value: Self.fileFields)
        ])
        let metadata: [String: Any] = [
            "name": descriptor.name,
            "mimeType": "application/json",
            "appProperties": descriptor.appProperties
        ]
        _ = try await uploadRequest(
            url: url,
            method: "PATCH",
            metadata: metadata,
            content: content,
            accessToken: accessToken
        )
    }

    public func fileMetadata(id: String, accessToken: String) async throws -> DailyDriveFileMetadata {
        let url = try fileEndpoint(id: id, query: [
            URLQueryItem(name: "fields", value: Self.fileFields)
        ])
        let data = try await request(url: url, accessToken: accessToken)
        return try decodeFile(data)
    }

    public func fileContent(id: String, accessToken: String) async throws -> Data {
        let url = try fileEndpoint(id: id, query: [URLQueryItem(name: "alt", value: "media")])
        return try await request(url: url, accessToken: accessToken)
    }

    public func revoke(token: String) async throws -> Int {
        guard let url = URL(string: "https://oauth2.googleapis.com/revoke") else {
            throw Failure.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        return http.statusCode
    }

    private func folderRequest(
        url: URL,
        method: String,
        body: Data?,
        accessToken: String,
        accountID: String
    ) async throws -> DailyDriveFolder {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data = try await self.request(request)
        struct File: Decodable {
            struct Capabilities: Decodable { let canAddChildren: Bool? }
            let id: String
            let name: String?
            let mimeType: String
            let trashed: Bool?
            let driveId: String?
            let isAppAuthorized: Bool?
            let capabilities: Capabilities?
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        return DailyDriveFolder(
            id: file.id,
            accountID: accountID,
            name: file.name ?? "Unnamed folder",
            mimeType: file.mimeType,
            trashed: file.trashed ?? false,
            driveID: file.driveId,
            isAppAuthorized: file.isAppAuthorized ?? false,
            canAddChildren: file.capabilities?.canAddChildren ?? false
        )
    }

    private func request(url: URL, accessToken: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return try await self.request(request)
    }

    private func request(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let failure = Self.httpFailure(statusCode: http.statusCode, data: data)
            if Self.isRateLimit(failure) {
                throw DailyDriveRateLimitResponse(
                    failure: failure,
                    retryAfter: Self.retryAfterDelay(
                        header: http.value(forHTTPHeaderField: "Retry-After"),
                        responseDate: http.value(forHTTPHeaderField: "Date")
                    )
                )
            }
            throw failure
        }
        return data
    }

    /// The rate-limit responses the coordinator treats as rate limits today: 429, and 403
    /// with the reason `userRateLimitExceeded`. Other 403 reasons, `rateLimitExceeded`
    /// included, stay plain statuses.
    static func isRateLimit(_ failure: Failure) -> Bool {
        switch failure {
        case .httpStatus(429, _): true
        case .httpStatus(403, "userRateLimitExceeded"): true
        default: false
        }
    }

    /// Parses `Retry-After` as delta-seconds, or as an HTTP date measured against the
    /// response's `Date` header. Anything else, including an HTTP date without a readable
    /// `Date` header, is nil. A date already past gives zero.
    public static func retryAfterDelay(header: String?, responseDate: String?) -> Duration? {
        guard let value = header?.trimmingCharacters(in: .whitespaces), !value.isEmpty else {
            return nil
        }
        if value.allSatisfy(\.isASCII), value.allSatisfy(\.isNumber) {
            guard let seconds = Int64(value) else { return nil }
            return .seconds(seconds)
        }
        guard let retryDate = httpDate(value),
              let responseDate = responseDate.flatMap(httpDate) else {
            return nil
        }
        let interval = retryDate.timeIntervalSince(responseDate)
        return .seconds(max(0, Int64(interval.rounded(.up))))
    }

    private static func httpDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: value.trimmingCharacters(in: .whitespaces))
    }

    private func uploadRequest(
        url: URL,
        method: String,
        metadata: [String: Any],
        content: Data,
        accessToken: String
    ) async throws -> Data {
        let boundary = "whr-\(UUID().uuidString)"
        let metadataData = try JSONSerialization.data(
            withJSONObject: metadata,
            options: [.sortedKeys]
        )
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(metadataData)
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: application/json\r\n\r\n".utf8))
        body.append(content)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(
            "multipart/related; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )
        return try await self.request(request)
    }

    private func decodeFile(_ data: Data) throws -> DailyDriveFileMetadata {
        struct File: Decodable {
            struct Capabilities: Decodable { let canEdit: Bool? }
            let id: String
            let name: String?
            let mimeType: String
            let parents: [String]?
            let trashed: Bool?
            let driveId: String?
            let isAppAuthorized: Bool?
            let capabilities: Capabilities?
            let appProperties: [String: String]?
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        return DailyDriveFileMetadata(
            id: file.id,
            name: file.name ?? "",
            mimeType: file.mimeType,
            parents: file.parents ?? [],
            trashed: file.trashed ?? false,
            driveID: file.driveId,
            isAppAuthorized: file.isAppAuthorized ?? false,
            canEdit: file.capabilities?.canEdit ?? false,
            appProperties: file.appProperties ?? [:]
        )
    }

    private func endpoint(_ raw: String, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(string: raw) else { throw Failure.invalidResponse }
        components.queryItems = query
        guard let url = components.url else { throw Failure.invalidResponse }
        return url
    }

    private func fileEndpoint(id: String, query: [URLQueryItem]) throws -> URL {
        guard let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            throw Failure.invalidResponse
        }
        return try endpoint("https://www.googleapis.com/drive/v3/files/\(encoded)", query: query)
    }

    private func uploadFileEndpoint(id: String, query: [URLQueryItem]) throws -> URL {
        guard let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            throw Failure.invalidResponse
        }
        return try endpoint(
            "https://www.googleapis.com/upload/drive/v3/files/\(encoded)",
            query: query
        )
    }

    private static func httpFailure(statusCode: Int, data: Data) -> Failure {
        struct Envelope: Decodable {
            struct Body: Decodable {
                struct Detail: Decodable { let reason: String? }
                let errors: [Detail]?
            }
            let error: Body
        }
        let reason = (try? JSONDecoder().decode(Envelope.self, from: data))?
            .error.errors?.first?.reason
        return .httpStatus(statusCode, reason)
    }

    private static let folderFields =
        "id,name,mimeType,trashed,driveId,isAppAuthorized,capabilities(canAddChildren)"
    private static let fileFields =
        "id,name,mimeType,parents,trashed,driveId,isAppAuthorized,capabilities(canEdit),appProperties"
}
