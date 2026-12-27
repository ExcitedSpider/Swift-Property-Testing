// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "swift-property-testing",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PropertyTesting", targets: ["PropertyTesting"]),
        .library(name: "PropertyTemporal", targets: ["PropertyTemporal"]),
        .library(name: "PropertyExpectations", targets: ["PropertyExpectations"]),
    ],
    targets: [
        // The library. Never imports Testing.
        .target(name: "PropertyTesting"),
        // Temporal logic. Apart, so that other tests do not see its names.
        .target(name: "PropertyTemporal", dependencies: ["PropertyTesting"]),
        // `expect`, which reports to Swift Testing. Use it from test targets.
        .target(name: "PropertyExpectations", dependencies: ["PropertyTesting"]),
        .testTarget(
            name: "PropertyTestingTests",
            dependencies: ["PropertyTesting", "PropertyExpectations"]),
        .testTarget(
            name: "PropertyTemporalTests", dependencies: ["PropertyTemporal", "PropertyTesting"]),
        .testTarget(name: "TemporalExamples", dependencies: ["PropertyTemporal"], path: "Examples/Temporal"),
        .testTarget(name: "PropertyExamples", dependencies: ["PropertyTesting"], path: "Examples/Properties"),
        // The queue on the website.
        .target(name: "RingQueue", path: "Examples/RingQueue"),
        .testTarget(
            name: "RingQueueTests", dependencies: ["PropertyTesting", "RingQueue"],
            path: "Examples/RingQueueTests"),
        // The examples on the website, and a test that it shows what they really do.
        .testTarget(
            name: "SiteTests", dependencies: ["PropertyTesting", "PropertyTemporal", "RingQueue"],
            path: "Examples/Site"),
        // A larger example. The library must not depend on it.
        .target(name: "PatriciaTree", path: "Examples/PatriciaTree"),
        .testTarget(
            name: "PatriciaTreeTests", dependencies: ["PropertyTesting", "PatriciaTree"],
            path: "Examples/PatriciaTreeTests"),
    ],
    swiftLanguageModes: [.v6]
)
