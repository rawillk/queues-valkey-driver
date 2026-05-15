import Queues
import Valkey

public enum QueuesValkeyError: Error, Sendable, CustomStringConvertible {
    case missingJob(JobIdentifier)
    case invalidIdentifier(RESPBulkString)
    case invalidURL(String)
    case unsupportedScheme(String)

    public var description: String {
        switch self {
        case .missingJob(let id):
            return "No job payload found for identifier \(id.string)"
        case .invalidIdentifier(let bulk):
            return "Popped value is not a valid UTF-8 job identifier (\(bulk.count) bytes)"
        case .invalidURL(let url):
            return "Invalid Valkey URL: \(url)"
        case .unsupportedScheme(let scheme):
            return "Unsupported Valkey URL scheme: \(scheme)"
        }
    }
}
