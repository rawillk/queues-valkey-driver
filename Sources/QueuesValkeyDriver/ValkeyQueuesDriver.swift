import Logging
import NIOCore
import Queues
import Valkey
import Vapor

/// A `QueuesDriver` implementation backed by ``Valkey/ValkeyClient``.
///
/// The driver owns the underlying ``Valkey/ValkeyClient`` and the unstructured task driving
/// its I/O loop. The task is spawned at construction and cancelled (and awaited) at
/// ``asyncShutdown()``. Modern Vapor calls `asyncShutdown()` from its built-in
/// queues lifecycle handler, so users do not have to wire shutdown manually.
public struct ValkeyQueuesDriver: QueuesDriver, Sendable {
    /// The shared Valkey client. Exposed publicly so power-users can run ad-hoc
    /// commands through the same connection pool the queue uses.
    public let client: ValkeyClient

    private let runTask: Task<Void, Never>

    public init(
        configuration: QueuesValkeyConfiguration,
        eventLoopGroup: any EventLoopGroup,
        logger: Logger? = nil
    ) {
        let resolvedLogger = logger ?? Logger(label: configuration.loggerLabel)
        let client = ValkeyClient(
            configuration.address,
            configuration: configuration.clientConfiguration,
            eventLoopGroup: eventLoopGroup,
            logger: resolvedLogger
        )
        self.client = client
        self.runTask = Task { await client.run() }
    }

    public func makeQueue(with context: QueueContext) -> any Queue {
        ValkeyQueue(client: self.client, context: context)
    }

    public func shutdown() {
        self.runTask.cancel()
    }

    public func asyncShutdown() async {
        self.runTask.cancel()
        await self.runTask.value
    }
}
