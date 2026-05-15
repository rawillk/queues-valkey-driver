// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "queues-valkey-driver",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
        .tvOS(.v18),
        .watchOS(.v11),
        .visionOS(.v2),
    ],
    products: [
        .library(name: "QueuesValkeyDriver", targets: ["QueuesValkeyDriver"]),
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.104.0"),
        .package(url: "https://github.com/vapor/queues.git", from: "1.16.0"),
        .package(url: "https://github.com/valkey-io/valkey-swift.git", from: "1.3.2"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.29.0"),
    ],
    targets: [
        .target(
            name: "QueuesValkeyDriver",
            dependencies: [
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Queues", package: "queues"),
                .product(name: "Valkey", package: "valkey-swift"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "QueuesValkeyDriverTests",
            dependencies: [
                .target(name: "QueuesValkeyDriver"),
                .product(name: "XCTQueues", package: "queues"),
                .product(name: "XCTVapor", package: "vapor"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
