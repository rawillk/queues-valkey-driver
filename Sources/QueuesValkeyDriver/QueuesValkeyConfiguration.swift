import Foundation
import NIOSSL
import Valkey

/// Connection settings for the Valkey queues driver.
///
/// Construct directly with ``init(address:clientConfiguration:loggerLabel:)`` for full
/// control, or with ``init(url:)`` to parse a connection URL.
public struct QueuesValkeyConfiguration: Sendable {
    /// Address of the Valkey server.
    public var address: ValkeyServerAddress

    /// Underlying valkey-swift client configuration. Authentication, TLS, pool sizing,
    /// database number, timeouts, and keep-alive all live here.
    public var clientConfiguration: ValkeyClientConfiguration

    /// Label used for the driver's logger when one is not supplied at construction.
    public var loggerLabel: String

    public init(
        address: ValkeyServerAddress,
        clientConfiguration: ValkeyClientConfiguration = .init(),
        loggerLabel: String = "codes.vapor.valkey-queues"
    ) {
        self.address = address
        self.clientConfiguration = clientConfiguration
        self.loggerLabel = loggerLabel
    }
}

extension QueuesValkeyConfiguration {
    /// Parse a Valkey/Redis connection URL string.
    ///
    /// See ``init(url:)`` for accepted schemes and query parameters.
    public init(url string: String) throws {
        guard let url = URL(string: string) else {
            throw QueuesValkeyError.invalidURL(string)
        }
        try self.init(url: url)
    }

    /// Parse a Valkey/Redis connection URL.
    ///
    /// Accepted schemes:
    /// - `valkey://`  — plaintext
    /// - `valkeys://` — TLS
    /// - `redis://`   — plaintext (alias, for migration from queues-redis-driver)
    /// - `rediss://`  — TLS (alias)
    /// - `unix://`    — unix domain socket; `path` becomes the socket path
    ///
    /// Examples:
    /// - `valkey://localhost`
    /// - `valkey://localhost:6379/2`
    /// - `valkey://user:secret@valkey.example:6380/0`
    /// - `valkeys://valkey.example:6380?tlsServerName=valkey.example`
    /// - `unix:///tmp/valkey.sock`
    ///
    /// Recognised query parameters (all optional):
    /// - `database=N`        — database number; overrides the path component
    /// - `tlsServerName=foo` — SNI name when TLS is enabled
    public init(url: URL) throws {
        let scheme = (url.scheme ?? "").lowercased()
        let useTLS: Bool
        let isUnix: Bool
        switch scheme {
        case "valkey", "redis":
            useTLS = false
            isUnix = false
        case "valkeys", "rediss":
            useTLS = true
            isUnix = false
        case "unix":
            useTLS = false
            isUnix = true
        default:
            throw QueuesValkeyError.unsupportedScheme(scheme)
        }

        let address: ValkeyServerAddress
        if isUnix {
            guard !url.path.isEmpty else {
                throw QueuesValkeyError.invalidURL(url.absoluteString)
            }
            address = .unixDomainSocket(path: url.path)
        } else {
            guard let host = url.host, !host.isEmpty else {
                throw QueuesValkeyError.invalidURL(url.absoluteString)
            }
            address = .hostname(host, port: url.port ?? 6379)
        }

        let auth: ValkeyClientConfiguration.Authentication?
        if let password = url.password {
            auth = .init(username: url.user ?? "default", password: password)
        } else {
            auth = nil
        }

        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let dbFromPath: Int? = {
            let trimmed = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return trimmed.isEmpty ? nil : Int(trimmed)
        }()
        let dbFromQuery = queryItems
            .first(where: { $0.name == "database" })
            .flatMap { $0.value.flatMap(Int.init) }
        let database = dbFromQuery ?? (isUnix ? nil : dbFromPath) ?? 0

        let tls: ValkeyClientConfiguration.TLS
        if useTLS {
            let tlsServerName = queryItems
                .first(where: { $0.name == "tlsServerName" })?.value
                ?? url.host
            tls = try .enable(TLSConfiguration.makeClientConfiguration(), tlsServerName: tlsServerName)
        } else {
            tls = .disable
        }

        let clientConfig = ValkeyClientConfiguration(
            authentication: auth,
            tls: tls,
            databaseNumber: database
        )

        self.init(address: address, clientConfiguration: clientConfig)
    }
}
