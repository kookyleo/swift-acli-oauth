import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

// MARK: - OAuth Configuration

public struct AtlassianOAuthConfig: Sendable {
    public let clientID: String
    public let clientSecret: String
    public let redirectURI: String
    public let scopes: [String]

    public static let authorizationURL = "https://auth.atlassian.com/authorize"
    public static let tokenURL = "https://auth.atlassian.com/oauth/token"
    public static let accessibleResourcesURL = "https://api.atlassian.com/oauth/token/accessible-resources"
    public static let userInfoURL = "https://api.atlassian.com/me"

    public init(
        clientID: String,
        clientSecret: String,
        redirectURI: String,
        scopes: [String] = ["read:me", "read:jira-user", "read:jira-work", "offline_access"]
    ) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
        self.scopes = scopes
    }

    public var scopeString: String {
        scopes.joined(separator: " ")
    }
}

// MARK: - Token Response

public struct AtlassianTokenResponse: Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let tokenType: String
    public let scope: String?
    public let expiresIn: Int?
    public let expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case scope
        case expiresIn = "expires_in"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try container.decode(String.self, forKey: .accessToken)
        refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken)
        tokenType = try container.decode(String.self, forKey: .tokenType)
        scope = try container.decodeIfPresent(String.self, forKey: .scope)
        expiresIn = try container.decodeIfPresent(Int.self, forKey: .expiresIn)

        if let expiresIn = expiresIn {
            expiresAt = Date().addingTimeInterval(TimeInterval(expiresIn))
        } else {
            expiresAt = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accessToken, forKey: .accessToken)
        try container.encodeIfPresent(refreshToken, forKey: .refreshToken)
        try container.encode(tokenType, forKey: .tokenType)
        try container.encodeIfPresent(scope, forKey: .scope)
        try container.encodeIfPresent(expiresIn, forKey: .expiresIn)
    }

    /// Check if the token is expired or will expire soon
    public func isExpired(threshold: TimeInterval = 60) -> Bool {
        guard let expiresAt = expiresAt else {
            return false
        }
        return Date().addingTimeInterval(threshold) >= expiresAt
    }
}

// MARK: - Accessible Resource (Jira/Confluence Site)

public struct AtlassianResource: Codable, Sendable {
    public let id: String
    public let url: String
    public let name: String
    public let scopes: [String]
    public let avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, url, name, scopes
        case avatarUrl = "avatarUrl"
    }
}

// MARK: - Atlassian User

public struct AtlassianUser: Codable, Sendable {
    public let accountId: String
    public let accountType: String?
    public let email: String?
    public let name: String?
    public let picture: String?
    public let nickname: String?
    public let locale: String?
    public let zoneinfo: String?
    public let emailVerified: Bool?
    public let extendedProfile: ExtendedProfile?

    public struct ExtendedProfile: Codable, Sendable {
        public let jobTitle: String?
        public let organization: String?
        public let department: String?
        public let location: String?

        enum CodingKeys: String, CodingKey {
            case jobTitle = "job_title"
            case organization, department, location
        }
    }

    enum CodingKeys: String, CodingKey {
        case accountId = "account_id"
        case accountType = "account_type"
        case email, name, picture, nickname, locale, zoneinfo
        case emailVerified = "email_verified"
        case extendedProfile = "extended_profile"
    }
}

// MARK: - State Parameters (CSRF Protection)

public struct StateParameters: Sendable {
    public let state: String

    public init() {
        self.state = Self.generateState()
    }

    private static func generateState() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        #if canImport(Security)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        #else
        for i in bytes.indices {
            bytes[i] = UInt8.random(in: 0...255)
        }
        #endif
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - OAuth Error

public enum AtlassianOAuthError: Error, LocalizedError {
    case invalidURL
    case networkError(Error)
    case invalidResponse
    case tokenExchangeFailed(String)
    case userFetchFailed(String)
    case resourcesFetchFailed(String)
    case invalidState
    case missingClientSecret

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid OAuth URL"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidResponse:
            return "Invalid response from server"
        case .tokenExchangeFailed(let message):
            return "Token exchange failed: \(message)"
        case .userFetchFailed(let message):
            return "Failed to fetch user info: \(message)"
        case .resourcesFetchFailed(let message):
            return "Failed to fetch accessible resources: \(message)"
        case .invalidState:
            return "Invalid state parameter - possible CSRF attack"
        case .missingClientSecret:
            return "Client secret is required for Atlassian OAuth"
        }
    }
}

// MARK: - OAuth Client

public actor AtlassianOAuthClient {
    private var currentState: StateParameters?
    private let config: AtlassianOAuthConfig
    private let urlSession: URLSession

    public init(config: AtlassianOAuthConfig, urlSession: URLSession = .shared) {
        self.config = config
        self.urlSession = urlSession
    }

    /// Generate the authorization URL for OAuth login
    /// - Returns: Tuple containing the authorization URL and state parameters
    public func generateAuthorizationURL() -> (url: URL, state: StateParameters)? {
        let state = StateParameters()
        currentState = state

        var components = URLComponents(string: AtlassianOAuthConfig.authorizationURL)
        components?.queryItems = [
            URLQueryItem(name: "audience", value: "api.atlassian.com"),
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "scope", value: config.scopeString),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "state", value: state.state),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "prompt", value: "consent")
        ]

        guard let url = components?.url else {
            return nil
        }

        return (url, state)
    }

    /// Exchange authorization code for tokens
    /// - Parameter code: The authorization code received from the callback
    /// - Returns: Token response containing access and refresh tokens
    public func exchangeCodeForTokens(code: String) async throws -> AtlassianTokenResponse {
        guard let url = URL(string: AtlassianOAuthConfig.tokenURL) else {
            throw AtlassianOAuthError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "grant_type": "authorization_code",
            "client_id": config.clientID,
            "client_secret": config.clientSecret,
            "code": code,
            "redirect_uri": config.redirectURI
        ]

        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw AtlassianOAuthError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AtlassianOAuthError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AtlassianOAuthError.tokenExchangeFailed(errorMessage)
        }

        do {
            let tokenResponse = try JSONDecoder().decode(AtlassianTokenResponse.self, from: data)
            currentState = nil
            return tokenResponse
        } catch {
            throw AtlassianOAuthError.invalidResponse
        }
    }

    /// Refresh access token using refresh token
    /// - Parameter refreshToken: The refresh token
    /// - Returns: New token response
    public func refreshAccessToken(refreshToken: String) async throws -> AtlassianTokenResponse {
        guard let url = URL(string: AtlassianOAuthConfig.tokenURL) else {
            throw AtlassianOAuthError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "grant_type": "refresh_token",
            "client_id": config.clientID,
            "client_secret": config.clientSecret,
            "refresh_token": refreshToken
        ]

        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw AtlassianOAuthError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AtlassianOAuthError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AtlassianOAuthError.tokenExchangeFailed(errorMessage)
        }

        do {
            return try JSONDecoder().decode(AtlassianTokenResponse.self, from: data)
        } catch {
            throw AtlassianOAuthError.invalidResponse
        }
    }

    /// Fetch accessible resources (Jira/Confluence sites)
    /// - Parameter accessToken: The access token
    /// - Returns: Array of accessible resources
    public func fetchAccessibleResources(accessToken: String) async throws -> [AtlassianResource] {
        guard let url = URL(string: AtlassianOAuthConfig.accessibleResourcesURL) else {
            throw AtlassianOAuthError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw AtlassianOAuthError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AtlassianOAuthError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AtlassianOAuthError.resourcesFetchFailed(errorMessage)
        }

        do {
            return try JSONDecoder().decode([AtlassianResource].self, from: data)
        } catch {
            throw AtlassianOAuthError.invalidResponse
        }
    }

    /// Fetch authenticated user information
    /// - Parameter accessToken: The access token
    /// - Returns: Atlassian user information
    public func fetchUser(accessToken: String) async throws -> AtlassianUser {
        guard let url = URL(string: AtlassianOAuthConfig.userInfoURL) else {
            throw AtlassianOAuthError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw AtlassianOAuthError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AtlassianOAuthError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AtlassianOAuthError.userFetchFailed(errorMessage)
        }

        do {
            return try JSONDecoder().decode(AtlassianUser.self, from: data)
        } catch {
            throw AtlassianOAuthError.invalidResponse
        }
    }

    /// Validate state parameter
    /// - Parameter state: The state parameter from callback
    /// - Returns: True if state is valid
    public func validateState(_ state: String) -> Bool {
        return currentState?.state == state
    }

    /// Clear stored state parameters
    public func clearState() {
        currentState = nil
    }

    /// Get current configuration
    public func getConfig() -> AtlassianOAuthConfig {
        return config
    }

    /// Build Jira API URL for a specific cloud instance
    /// - Parameters:
    ///   - cloudId: The cloud ID from accessible resources
    ///   - apiPath: The API path (e.g., "/rest/api/3/myself")
    /// - Returns: Full API URL
    public static func jiraAPIURL(cloudId: String, apiPath: String) -> String {
        return "https://api.atlassian.com/ex/jira/\(cloudId)\(apiPath)"
    }

    /// Build Confluence API URL for a specific cloud instance
    /// - Parameters:
    ///   - cloudId: The cloud ID from accessible resources
    ///   - apiPath: The API path (e.g., "/wiki/rest/api/user/current")
    /// - Returns: Full API URL
    public static func confluenceAPIURL(cloudId: String, apiPath: String) -> String {
        return "https://api.atlassian.com/ex/confluence/\(cloudId)\(apiPath)"
    }
}
