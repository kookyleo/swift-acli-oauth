# SwiftAcliOAuth

A minimal OAuth 2.0 authentication library for Atlassian Cloud (Jira, Confluence) on iOS/macOS apps.

## Features

- OAuth 2.0 (3LO) authentication for Atlassian Cloud
- Support for Jira and Confluence APIs
- Async/await API
- Thread-safe actor-based design
- Cross-platform support (iOS, macOS, tvOS, watchOS, Linux)
- Token refresh support
- Fetch accessible resources (sites)
- Fetch authenticated user information

## Requirements

- iOS 15.0+ / macOS 12.0+ / tvOS 15.0+ / watchOS 8.0+
- Swift 5.9+

## Important Note

Atlassian OAuth 2.0 (3LO) **requires a client secret** and does not currently support PKCE. This means the library is more suitable for server-side applications or confidential clients. For mobile/desktop apps, you'll need to securely manage the client secret.

## Installation

### Swift Package Manager

Add the following to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/kookyleo/swift-acli-oauth.git", from: "0.1.0")
]
```

Or add it through Xcode:
1. File > Add Package Dependencies
2. Enter the repository URL

## Usage

### Configuration

```swift
import SwiftAcliOAuth

let config = AtlassianOAuthConfig(
    clientID: "your-client-id",
    clientSecret: "your-client-secret",
    redirectURI: "your-app-scheme://callback",
    scopes: ["read:me", "read:jira-user", "read:jira-work", "offline_access"]
)

let client = AtlassianOAuthClient(config: config)
```

### Generate Authorization URL

```swift
// Generate authorization URL
if let (url, state) = await client.generateAuthorizationURL() {
    // Open url in browser/ASWebAuthenticationSession
    // Save state for validation
}
```

### Exchange Code for Tokens

```swift
// After user authorizes, exchange the code for tokens
do {
    let tokens = try await client.exchangeCodeForTokens(code: authorizationCode)
    print("Access Token: \(tokens.accessToken)")
    print("Token Type: \(tokens.tokenType)")
    print("Expires In: \(tokens.expiresIn ?? 0) seconds")
} catch {
    print("Error: \(error)")
}
```

### Fetch Accessible Resources

After authentication, you need to get the cloud ID for the Jira/Confluence site:

```swift
do {
    let resources = try await client.fetchAccessibleResources(accessToken: tokens.accessToken)
    for resource in resources {
        print("Site: \(resource.name)")
        print("URL: \(resource.url)")
        print("Cloud ID: \(resource.id)")
    }
} catch {
    print("Error: \(error)")
}
```

### Fetch User Information

```swift
do {
    let user = try await client.fetchUser(accessToken: tokens.accessToken)
    print("Account ID: \(user.accountId)")
    print("Name: \(user.name ?? "N/A")")
    print("Email: \(user.email ?? "N/A")")
} catch {
    print("Error: \(error)")
}
```

### Refresh Access Token

```swift
do {
    let newTokens = try await client.refreshAccessToken(refreshToken: savedRefreshToken)
    // Update stored tokens
} catch {
    print("Error refreshing token: \(error)")
}
```

### Make Jira API Calls

```swift
// Build Jira API URL
let cloudId = resources.first!.id
let apiURL = AtlassianOAuthClient.jiraAPIURL(cloudId: cloudId, apiPath: "/rest/api/3/myself")

// Make API request with access token
var request = URLRequest(url: URL(string: apiURL)!)
request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
```

### iOS/macOS Integration Example

```swift
import AuthenticationServices
import SwiftAcliOAuth

class AuthManager: NSObject, ASWebAuthenticationPresentationContextProviding {
    let config = AtlassianOAuthConfig(
        clientID: "your-client-id",
        clientSecret: "your-client-secret",
        redirectURI: "your-app-scheme://callback"
    )
    lazy var oauthClient = AtlassianOAuthClient(config: config)
    var savedState: String?

    func startLogin() async {
        guard let (url, state) = await oauthClient.generateAuthorizationURL() else {
            return
        }

        savedState = state.state

        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: "your-app-scheme"
        ) { [weak self] callbackURL, error in
            guard let self = self,
                  let callbackURL = callbackURL,
                  let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "code" })?.value else {
                return
            }

            Task {
                do {
                    let tokens = try await self.oauthClient.exchangeCodeForTokens(code: code)
                    // Fetch accessible resources to get cloud ID
                    let resources = try await self.oauthClient.fetchAccessibleResources(
                        accessToken: tokens.accessToken
                    )
                    // Fetch user info
                    let user = try await self.oauthClient.fetchUser(accessToken: tokens.accessToken)
                    // Handle user and resources
                } catch {
                    // Handle error
                }
            }
        }

        session.presentationContextProvider = self
        session.start()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return ASPresentationAnchor()
    }
}
```

## Atlassian OAuth Setup

### Creating an OAuth 2.0 App

1. Go to [Atlassian Developer Console](https://developer.atlassian.com/console/myapps/)
2. Click "Create" > "OAuth 2.0 integration"
3. Fill in the app details:
   - App name: Your app name
   - Description: App description
4. Configure permissions:
   - Add the Jira API or Confluence API
   - Select required scopes
5. Configure Authorization:
   - Add callback URL: `your-app-scheme://callback`
6. Copy the Client ID and Client Secret

### Available Scopes

| Scope | Description |
|-------|-------------|
| `read:me` | Read user profile |
| `read:jira-user` | Read Jira user information |
| `read:jira-work` | Read Jira issues, projects |
| `write:jira-work` | Create and edit issues |
| `read:confluence-user` | Read Confluence user info |
| `read:confluence-content.all` | Read Confluence content |
| `offline_access` | Get refresh tokens |

## API Reference

### AtlassianOAuthConfig

Configuration for Atlassian OAuth:
- `clientID` - Your Atlassian OAuth App client ID
- `clientSecret` - Your client secret (required)
- `redirectURI` - Callback URL registered with Atlassian
- `scopes` - Array of OAuth scopes (default: `["read:me", "read:jira-user", "read:jira-work", "offline_access"]`)

Static properties:
- `authorizationURL` - OAuth authorization endpoint
- `tokenURL` - Token exchange endpoint
- `accessibleResourcesURL` - Resources endpoint
- `userInfoURL` - User info endpoint

### AtlassianOAuthClient

An actor-based OAuth client for thread-safe token management.

- `generateAuthorizationURL()` - Generate OAuth authorization URL
- `exchangeCodeForTokens(code:)` - Exchange authorization code for tokens
- `refreshAccessToken(refreshToken:)` - Refresh access token
- `fetchAccessibleResources(accessToken:)` - Fetch Jira/Confluence sites
- `fetchUser(accessToken:)` - Fetch authenticated user information
- `validateState(_:)` - Validate state parameter for CSRF protection
- `clearState()` - Clear stored state parameters
- `getConfig()` - Get current configuration
- `jiraAPIURL(cloudId:apiPath:)` - Build Jira API URL
- `confluenceAPIURL(cloudId:apiPath:)` - Build Confluence API URL

### AtlassianTokenResponse

Token response containing:
- `accessToken` - OAuth access token
- `refreshToken` - OAuth refresh token (requires `offline_access` scope)
- `tokenType` - Token type (e.g., "Bearer")
- `scope` - Granted scopes
- `expiresIn` - Token lifetime in seconds
- `expiresAt` - Token expiration date (computed)
- `isExpired(threshold:)` - Check if token is expired

### AtlassianResource

Accessible resource (Jira/Confluence site):
- `id` - Cloud ID (used for API calls)
- `url` - Site URL
- `name` - Site name
- `scopes` - Available scopes for this resource
- `avatarUrl` - Site avatar URL

### AtlassianUser

User information containing:
- `accountId` - Atlassian account ID
- `accountType` - Account type (e.g., "atlassian")
- `email` - Email address
- `name` - Display name
- `picture` - Profile picture URL
- `nickname` - User nickname
- `locale` - User locale
- `zoneinfo` - User timezone
- `emailVerified` - Email verification status
- `extendedProfile` - Extended profile information

### StateParameters

State parameters for CSRF protection:
- `state` - Random state string

### AtlassianOAuthError

Error types:
- `.invalidURL` - Invalid OAuth URL
- `.networkError(Error)` - Network request failed
- `.invalidResponse` - Invalid server response
- `.tokenExchangeFailed(String)` - Token exchange failed
- `.userFetchFailed(String)` - User fetch failed
- `.resourcesFetchFailed(String)` - Resources fetch failed
- `.invalidState` - Invalid state (possible CSRF)
- `.missingClientSecret` - Client secret required

## License

Apache License 2.0
