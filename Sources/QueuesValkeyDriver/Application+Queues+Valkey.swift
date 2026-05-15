import Foundation
import Queues
import Vapor

extension Application.Queues.Provider {
    /// Configure the Valkey queues driver from a connection URL string.
    public static func valkey(url string: String) throws -> Self {
        try .valkey(QueuesValkeyConfiguration(url: string))
    }

    /// Configure the Valkey queues driver from a `URL`.
    public static func valkey(url: URL) throws -> Self {
        try .valkey(QueuesValkeyConfiguration(url: url))
    }

    /// Configure the Valkey queues driver from a fully programmatic configuration.
    public static func valkey(_ configuration: QueuesValkeyConfiguration) -> Self {
        .init {
            $0.queues.use(custom: ValkeyQueuesDriver(
                configuration: configuration,
                eventLoopGroup: $0.eventLoopGroup,
                logger: $0.logger
            ))
        }
    }
}
