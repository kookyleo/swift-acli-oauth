import XCTest
@testable import SwiftAcliOAuth

final class SwiftAcliOAuthTests: XCTestCase {

    func testConfigInitialization() {
        let config = AtlassianOAuthConfig(
            clientID: "test-client-id",
            clientSecret: "test-secret",
            redirectURI: "myapp://callback",
            scopes: ["read:me", "read:jira-user"]
        )

        XCTAssertEqual(config.clientID, "test-client-id")
        XCTAssertEqual(config.clientSecret, "test-secret")
        XCTAssertEqual(config.redirectURI, "myapp://callback")
        XCTAssertEqual(config.scopes, ["read:me", "read:jira-user"])
        XCTAssertEqual(config.scopeString, "read:me read:jira-user")
    }

    func testConfigDefaultScopes() {
        let config = AtlassianOAuthConfig(
            clientID: "test-client-id",
            clientSecret: "test-secret",
            redirectURI: "myapp://callback"
        )

        XCTAssertEqual(config.scopes, ["read:me", "read:jira-user", "read:jira-work", "offline_access"])
    }

    func testStaticURLs() {
        XCTAssertEqual(AtlassianOAuthConfig.authorizationURL, "https://auth.atlassian.com/authorize")
        XCTAssertEqual(AtlassianOAuthConfig.tokenURL, "https://auth.atlassian.com/oauth/token")
        XCTAssertEqual(AtlassianOAuthConfig.accessibleResourcesURL, "https://api.atlassian.com/oauth/token/accessible-resources")
        XCTAssertEqual(AtlassianOAuthConfig.userInfoURL, "https://api.atlassian.com/me")
    }

    func testStateParametersGeneration() {
        let state1 = StateParameters()
        let state2 = StateParameters()

        XCTAssertNotEqual(state1.state, state2.state)
        XCTAssertFalse(state1.state.isEmpty)
        XCTAssertEqual(state1.state.count, 64)
    }

    func testAuthorizationURLGeneration() async {
        let config = AtlassianOAuthConfig(
            clientID: "test-client-id",
            clientSecret: "test-secret",
            redirectURI: "myapp://callback",
            scopes: ["read:me"]
        )

        let client = AtlassianOAuthClient(config: config)
        let result = await client.generateAuthorizationURL()

        XCTAssertNotNil(result)

        guard let (url, state) = result else {
            XCTFail("Failed to generate authorization URL")
            return
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        XCTAssertNotNil(components)

        let queryItems = components?.queryItems ?? []
        let queryDict = Dictionary(uniqueKeysWithValues: queryItems.compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name, value)
        })

        XCTAssertEqual(queryDict["audience"], "api.atlassian.com")
        XCTAssertEqual(queryDict["client_id"], "test-client-id")
        XCTAssertEqual(queryDict["redirect_uri"], "myapp://callback")
        XCTAssertEqual(queryDict["response_type"], "code")
        XCTAssertEqual(queryDict["scope"], "read:me")
        XCTAssertEqual(queryDict["state"], state.state)
        XCTAssertEqual(queryDict["prompt"], "consent")
    }

    func testStateValidation() async {
        let config = AtlassianOAuthConfig(
            clientID: "test-client-id",
            clientSecret: "test-secret",
            redirectURI: "myapp://callback"
        )

        let client = AtlassianOAuthClient(config: config)
        let result = await client.generateAuthorizationURL()

        guard let (_, state) = result else {
            XCTFail("Failed to generate authorization URL")
            return
        }

        let validState = await client.validateState(state.state)
        XCTAssertTrue(validState)

        let invalidState = await client.validateState("invalid-state")
        XCTAssertFalse(invalidState)
    }

    func testClearState() async {
        let config = AtlassianOAuthConfig(
            clientID: "test-client-id",
            clientSecret: "test-secret",
            redirectURI: "myapp://callback"
        )

        let client = AtlassianOAuthClient(config: config)
        let result = await client.generateAuthorizationURL()

        guard let (_, state) = result else {
            XCTFail("Failed to generate authorization URL")
            return
        }

        var validState = await client.validateState(state.state)
        XCTAssertTrue(validState)

        await client.clearState()

        validState = await client.validateState(state.state)
        XCTAssertFalse(validState)
    }

    func testTokenResponseDecoding() throws {
        let json = """
        {
            "access_token": "test-access-token",
            "token_type": "Bearer",
            "expires_in": 3600,
            "refresh_token": "test-refresh-token",
            "scope": "read:me read:jira-user"
        }
        """

        let data = json.data(using: .utf8)!
        let tokenResponse = try JSONDecoder().decode(AtlassianTokenResponse.self, from: data)

        XCTAssertEqual(tokenResponse.accessToken, "test-access-token")
        XCTAssertEqual(tokenResponse.tokenType, "Bearer")
        XCTAssertEqual(tokenResponse.expiresIn, 3600)
        XCTAssertEqual(tokenResponse.refreshToken, "test-refresh-token")
        XCTAssertEqual(tokenResponse.scope, "read:me read:jira-user")
        XCTAssertNotNil(tokenResponse.expiresAt)
    }

    func testTokenResponseMinimalDecoding() throws {
        let json = """
        {
            "access_token": "test-access-token",
            "token_type": "Bearer"
        }
        """

        let data = json.data(using: .utf8)!
        let tokenResponse = try JSONDecoder().decode(AtlassianTokenResponse.self, from: data)

        XCTAssertEqual(tokenResponse.accessToken, "test-access-token")
        XCTAssertEqual(tokenResponse.tokenType, "Bearer")
        XCTAssertNil(tokenResponse.refreshToken)
        XCTAssertNil(tokenResponse.expiresIn)
        XCTAssertNil(tokenResponse.scope)
        XCTAssertNil(tokenResponse.expiresAt)
    }

    func testTokenResponseIsExpired() throws {
        let json = """
        {
            "access_token": "test-access-token",
            "token_type": "Bearer",
            "expires_in": 0
        }
        """

        let data = json.data(using: .utf8)!
        let tokenResponse = try JSONDecoder().decode(AtlassianTokenResponse.self, from: data)

        XCTAssertTrue(tokenResponse.isExpired())
    }

    func testAtlassianResourceDecoding() throws {
        let json = """
        {
            "id": "cloud-id-123",
            "url": "https://mysite.atlassian.net",
            "name": "My Site",
            "scopes": ["read:jira-user", "read:jira-work"],
            "avatarUrl": "https://example.com/avatar.png"
        }
        """

        let data = json.data(using: .utf8)!
        let resource = try JSONDecoder().decode(AtlassianResource.self, from: data)

        XCTAssertEqual(resource.id, "cloud-id-123")
        XCTAssertEqual(resource.url, "https://mysite.atlassian.net")
        XCTAssertEqual(resource.name, "My Site")
        XCTAssertEqual(resource.scopes, ["read:jira-user", "read:jira-work"])
        XCTAssertEqual(resource.avatarUrl, "https://example.com/avatar.png")
    }

    func testAtlassianUserDecoding() throws {
        let json = """
        {
            "account_id": "user-123",
            "account_type": "atlassian",
            "email": "test@example.com",
            "name": "Test User",
            "picture": "https://example.com/picture.png",
            "nickname": "testuser",
            "locale": "en-US",
            "zoneinfo": "America/New_York",
            "email_verified": true,
            "extended_profile": {
                "job_title": "Developer",
                "organization": "Test Org",
                "department": "Engineering",
                "location": "New York"
            }
        }
        """

        let data = json.data(using: .utf8)!
        let user = try JSONDecoder().decode(AtlassianUser.self, from: data)

        XCTAssertEqual(user.accountId, "user-123")
        XCTAssertEqual(user.accountType, "atlassian")
        XCTAssertEqual(user.email, "test@example.com")
        XCTAssertEqual(user.name, "Test User")
        XCTAssertEqual(user.picture, "https://example.com/picture.png")
        XCTAssertEqual(user.nickname, "testuser")
        XCTAssertEqual(user.locale, "en-US")
        XCTAssertEqual(user.zoneinfo, "America/New_York")
        XCTAssertEqual(user.emailVerified, true)
        XCTAssertEqual(user.extendedProfile?.jobTitle, "Developer")
        XCTAssertEqual(user.extendedProfile?.organization, "Test Org")
        XCTAssertEqual(user.extendedProfile?.department, "Engineering")
        XCTAssertEqual(user.extendedProfile?.location, "New York")
    }

    func testAtlassianUserMinimalDecoding() throws {
        let json = """
        {
            "account_id": "user-123"
        }
        """

        let data = json.data(using: .utf8)!
        let user = try JSONDecoder().decode(AtlassianUser.self, from: data)

        XCTAssertEqual(user.accountId, "user-123")
        XCTAssertNil(user.accountType)
        XCTAssertNil(user.email)
        XCTAssertNil(user.name)
    }

    func testOAuthErrorDescriptions() {
        let errors: [AtlassianOAuthError] = [
            .invalidURL,
            .networkError(NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Test error"])),
            .invalidResponse,
            .tokenExchangeFailed("Exchange failed"),
            .userFetchFailed("Fetch failed"),
            .resourcesFetchFailed("Resources failed"),
            .invalidState,
            .missingClientSecret
        ]

        for error in errors {
            XCTAssertNotNil(error.errorDescription)
            XCTAssertFalse(error.errorDescription!.isEmpty)
        }
    }

    func testJiraAPIURL() {
        let url = AtlassianOAuthClient.jiraAPIURL(cloudId: "cloud-123", apiPath: "/rest/api/3/myself")
        XCTAssertEqual(url, "https://api.atlassian.com/ex/jira/cloud-123/rest/api/3/myself")
    }

    func testConfluenceAPIURL() {
        let url = AtlassianOAuthClient.confluenceAPIURL(cloudId: "cloud-123", apiPath: "/wiki/rest/api/user/current")
        XCTAssertEqual(url, "https://api.atlassian.com/ex/confluence/cloud-123/wiki/rest/api/user/current")
    }
}
