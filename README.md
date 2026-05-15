# queues-valkey-driver

A [Vapor Queues](https://github.com/vapor/queues) driver backed by [valkey-swift](https://github.com/valkey-io/valkey-swift).

This is the Valkey equivalent of [`vapor/queues-redis-driver`](https://github.com/vapor/queues-redis-driver). The on-disk job format is byte-compatible with the Redis driver, so an app can move between the two backends without losing in-flight jobs.

## Requirements

- Swift 6.1+
- macOS 15 / iOS 18 / tvOS 18 / watchOS 11 / visionOS 2 (these match `valkey-swift`'s baseline; older deployment targets must stay on `queues-redis-driver`)
- Vapor 4.104+
- A running Valkey 7.2+ or 8.x server

## Installation

Add the package as a dependency in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/rawillk/queues-valkey-driver.git", from: "0.1.0"),
],
targets: [
    .target(
        name: "App",
        dependencies: [
            .product(name: "QueuesValkeyDriver", package: "queues-valkey-driver"),
            // ...
        ]
    )
]
```

## Usage

In `configure.swift`:

```swift
import QueuesValkeyDriver

func configure(_ app: Application) async throws {
    try app.queues.use(.valkey(url: "valkey://localhost:6379"))

    app.queues.add(MyJob())
    try app.queues.startInProcessJobs()
}
```

### Supported URL schemes

| Scheme       | Transport            |
|--------------|----------------------|
| `valkey://`  | Plaintext TCP        |
| `valkeys://` | TLS                  |
| `redis://`   | Plaintext TCP (alias)|
| `rediss://`  | TLS (alias)          |
| `unix://`    | Unix domain socket   |

A few examples:

```swift
try app.queues.use(.valkey(url: "valkey://localhost:6379"))
try app.queues.use(.valkey(url: "valkey://localhost:6379/2"))
try app.queues.use(.valkey(url: "valkey://user:secret@valkey.example:6380/0"))
try app.queues.use(.valkey(url: "valkeys://valkey.example:6380?tlsServerName=valkey.example"))
try app.queues.use(.valkey(url: "unix:///tmp/valkey.sock"))
```

The `redis://` and `rediss://` aliases let you keep your existing `REDIS_URL` env vars when migrating from `queues-redis-driver` — no string substitution required.

### Programmatic configuration

For TLS pinning, custom pool sizing, or anything the URL parser doesn't expose, build a `QueuesValkeyConfiguration` directly:

```swift
import QueuesValkeyDriver

var clientConfig = ValkeyClientConfiguration(
    authentication: .init(username: "default", password: "secret"),
    connectionPool: .init(minimumConnectionCount: 2, maximumConnectionSoftLimit: 32),
    tls: try .enable(myTLSConfiguration, tlsServerName: "valkey.example")
)

let config = QueuesValkeyConfiguration(
    address: .hostname("valkey.example", port: 6380),
    clientConfiguration: clientConfig
)

app.queues.use(.valkey(config))
```

### Running ad-hoc commands through the same pool

`ValkeyQueuesDriver` exposes its underlying `ValkeyClient`, so you can issue commands against the same connection pool the queue uses:

```swift
let driver = app.queues.driver as! ValkeyQueuesDriver
try await driver.client.set(.init("hello"), value: "world")
```

## Wire-format compatibility

This driver uses the same key layout as `queues-redis-driver`:

- Job payloads at `job:{JobIdentifier}` (JSON, dates encoded as `secondsSince1970` epoch integers).
- Pending list at `{persistenceKey}[{queueName}]` (default: `vapor_queues[default]`).
- Processing list at `{persistenceKey}[{queueName}]-processing`.

You can therefore run both drivers against the same Valkey/Redis instance during a migration.

## Running the tests

```bash
docker compose up -d         # starts valkey/valkey:8 on localhost:6379
swift test
```

To point the tests at a different host, set `VALKEY_HOSTNAME=...`.

## Limitations

- **Standalone only.** No Sentinel, no cluster. `valkey-swift` ships a `ValkeyClusterClient`; cluster support could be added in a future release.
- **Polling pop.** `pop()` uses `RPOPLPUSH` and matches `queues-redis-driver`'s polling semantics so Vapor's worker honours its `refreshInterval`. Blocking pop (`BRPOPLPUSH`/`BLMOVE`) is a future opt-in.
- **Lifecycle via unstructured Task.** The driver spawns a `Task { await client.run() }` at construction and cancels (and awaits) it in `asyncShutdown()`. Modern Vapor calls `asyncShutdown` automatically through the queues package's lifecycle handler. SIGKILL'd processes may lose in-flight commands; integration with `swift-service-lifecycle` is planned.

## License

MIT — see [LICENSE](LICENSE).
