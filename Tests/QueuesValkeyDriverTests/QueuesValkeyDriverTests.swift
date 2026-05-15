@testable import QueuesValkeyDriver
import Foundation
import NIOCore
import Queues
import Valkey
import Vapor
import XCTQueues
import XCTVapor
import XCTest

final class QueuesValkeyDriverTests: XCTestCase {
    func testApplication() async throws {
        let app = try await Application.make(.testing)
        do {
            let email = Email()
            app.queues.add(email)
            try app.queues.use(.valkey(url: "valkey://\(hostname):6379"))

            app.get("send-email") { req async throws -> HTTPStatus in
                try await req.queue.dispatch(Email.self, .init(to: "tanner@vapor.codes"))
                return .ok
            }

            try await app.testable().test(.GET, "send-email") { res async in
                XCTAssertEqual(res.status, .ok)
            }

            XCTAssertEqual(email.sent, [])
            try await app.queues.queue.worker.run().get()
            XCTAssertEqual(email.sent, [.init(to: "tanner@vapor.codes")])
        }
        try await app.asyncShutdown()
    }

    func testFailedJobLoss() async throws {
        let app = try await Application.make(.testing)
        do {
            app.queues.add(FailingJob())
            try app.queues.use(.valkey(url: "valkey://\(hostname):6379"))
            let jobId = JobIdentifier()
            app.get("test") { req async throws -> HTTPStatus in
                try await req.queue.dispatch(FailingJob.self, ["foo": "bar"], id: jobId)
                return .ok
            }

            try await app.testable().test(.GET, "test") { res async in
                XCTAssertEqual(res.status, .ok)
            }

            do {
                try await app.queues.queue.worker.run().get()
            } catch is FailingJob.Failure {
                // expected
            } catch {
                XCTFail("unexpected error: \(error)")
            }

            // Ensure the failed job blob is still in storage.
            let driver = try XCTUnwrap(app.queues.driver as? ValkeyQueuesDriver)
            let bulk = try await driver.client.get(.init("job:\(jobId.string)"))
            let payload = try XCTUnwrap(bulk)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            let data = try decoder.decode(JobData.self, from: Data(buffer: ByteBuffer(payload)))
            XCTAssertEqual(data.jobName, "FailingJob")
        }
        try await app.asyncShutdown()
    }

    func testDateEncoding() async throws {
        let app = try await Application.make(.testing)
        do {
            app.queues.add(DelayedJob())
            try app.queues.use(.valkey(url: "valkey://\(hostname):6379"))
            let jobId = JobIdentifier()
            let delayUntil = Date(timeIntervalSince1970: 1609477200) // Jan 1, 2021
            app.get("delay-job") { req async throws -> HTTPStatus in
                try await req.queue.dispatch(
                    DelayedJob.self,
                    .init(name: "vapor"),
                    delayUntil: delayUntil,
                    id: jobId
                )
                return .ok
            }

            try await app.testable().test(.GET, "delay-job") { res async in
                XCTAssertEqual(res.status, .ok)
            }

            // Verify the raw JSON encodes `delayUntil` as integer epoch seconds.
            let driver = try XCTUnwrap(app.queues.driver as? ValkeyQueuesDriver)
            let bulk = try await driver.client.get(.init("job:\(jobId.string)"))
            let payload = try XCTUnwrap(bulk)
            let json = try JSONSerialization.jsonObject(
                with: Data(buffer: ByteBuffer(payload)),
                options: .allowFragments
            ) as! [String: Any]
            XCTAssertEqual(json["jobName"] as? String, "DelayedJob")
            XCTAssertEqual(json["delayUntil"] as? Int, 1609477200)
        }
        try await app.asyncShutdown()
    }

    func testDelayedJobIsRemovedFromProcessingQueue() async throws {
        let app = try await Application.make(.testing)
        do {
            app.queues.add(DelayedJob())
            try app.queues.use(.valkey(url: "valkey://\(hostname):6379"))
            let jobId = JobIdentifier()
            app.get("delay-job") { req async throws -> HTTPStatus in
                try await req.queue.dispatch(
                    DelayedJob.self,
                    .init(name: "vapor"),
                    delayUntil: Date().addingTimeInterval(3600),
                    id: jobId
                )
                return .ok
            }

            try await app.testable().test(.GET, "delay-job") { res async in
                XCTAssertEqual(res.status, .ok)
            }

            try await app.queues.queue.worker.run().get()

            let driver = try XCTUnwrap(app.queues.driver as? ValkeyQueuesDriver)
            let processing = try await driver.client.lrange(.init("vapor_queues[default]-processing"), start: 0, stop: 10)
            let pending = try await driver.client.lrange(.init("vapor_queues[default]"), start: 0, stop: 10)
            let processingIDs = try processing.decode(as: [String].self)
            let pendingIDs = try pending.decode(as: [String].self)
            XCTAssertEqual(processingIDs.count, 0)
            XCTAssertTrue(pendingIDs.contains(jobId.string))
        }
        try await app.asyncShutdown()
    }
}

private var hostname: String {
    ProcessInfo.processInfo.environment["VALKEY_HOSTNAME"] ?? "localhost"
}

final class Email: Job, @unchecked Sendable {
    struct Message: Codable, Equatable, Sendable {
        let to: String
    }

    var sent: [Message] = []

    init() {}

    func dequeue(_ context: QueueContext, _ message: Message) -> EventLoopFuture<Void> {
        self.sent.append(message)
        context.logger.info("sending email \(message)")
        return context.eventLoop.makeSucceededFuture(())
    }
}

final class DelayedJob: Job, @unchecked Sendable {
    struct Message: Codable, Equatable, Sendable {
        let name: String
    }

    init() {}

    func dequeue(_ context: QueueContext, _ message: Message) -> EventLoopFuture<Void> {
        context.logger.info("Hello \(message.name)")
        return context.eventLoop.makeSucceededFuture(())
    }
}

struct FailingJob: Job {
    struct Failure: Error {}

    init() {}

    func dequeue(_ context: QueueContext, _ message: [String: String]) -> EventLoopFuture<Void> {
        context.eventLoop.makeFailedFuture(Failure())
    }

    func error(_ context: QueueContext, _ error: Error, _ payload: [String: String]) -> EventLoopFuture<Void> {
        context.eventLoop.makeFailedFuture(Failure())
    }
}
