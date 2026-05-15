import Foundation
import NIOCore
import Queues
import Valkey

struct ValkeyQueue: AsyncQueue, Sendable {
    let client: ValkeyClient
    let context: QueueContext

    /// Job-blob key for a given identifier — `"job:{id.string}"`.
    /// Identical to queues-redis-driver so on-disk format is interoperable.
    private func jobKey(_ id: JobIdentifier) -> ValkeyKey {
        .init("job:\(id.string)")
    }

    /// Pending-queue key — e.g. `"vapor_queues[default]"`.
    private var queueKey: ValkeyKey {
        .init(self.key)
    }

    /// Processing-queue key — e.g. `"vapor_queues[default]-processing"`.
    private var processingKey: ValkeyKey {
        .init("\(self.key)-processing")
    }

    func get(_ id: JobIdentifier) async throws -> JobData {
        guard let bulk = try await self.client.get(self.jobKey(id)) else {
            throw QueuesValkeyError.missingJob(id)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(JobData.self, from: Data(buffer: ByteBuffer(bulk)))
    }

    func set(_ id: JobIdentifier, to data: JobData) async throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let encoded = try encoder.encode(data)
        var buffer = ByteBufferAllocator().buffer(capacity: encoded.count)
        buffer.writeBytes(encoded)
        _ = try await self.client.set(self.jobKey(id), value: buffer)
    }

    func clear(_ id: JobIdentifier) async throws {
        // Pipeline LREM + DEL into a single round-trip. Mirrors the order in
        // queues-redis-driver: drop from the processing list, then delete the blob.
        let (lremResult, delResult) = await self.client.execute(
            LREM(self.processingKey, count: 0, element: id.string),
            DEL(keys: [self.jobKey(id)])
        )
        _ = try lremResult.get()
        _ = try delResult.get()
    }

    func push(_ id: JobIdentifier) async throws {
        // Pipeline LPUSH onto the pending list + LREM from the processing list.
        let (lpushResult, lremResult) = await self.client.execute(
            LPUSH(self.queueKey, elements: [id.string]),
            LREM(self.processingKey, count: 0, element: id.string)
        )
        _ = try lpushResult.get()
        _ = try lremResult.get()
    }

    func pop() async throws -> JobIdentifier? {
        // RPOPLPUSH atomically pops from pending and pushes onto processing.
        // Non-blocking: Vapor's queue worker polls on `refreshInterval`, so a blocking
        // command would tie up a connection without honouring that interval.
        guard let bulk = try await self.client.rpoplpush(
            source: self.queueKey,
            destination: self.processingKey
        ) else {
            return nil
        }
        let identifier = String(bulk)
        guard !identifier.isEmpty else {
            throw QueuesValkeyError.invalidIdentifier(bulk)
        }
        return JobIdentifier(string: identifier)
    }
}
