// swift-tools-version: 6.2
import PackageDescription

// ProductPageKit keeps an app's App Store product page and its Google Play
// and Amazon Appstore listings in its repository: screenshots, videos, text
// metadata, release notes and in-app products. It also uploads the app's
// builds to TestFlight.
//
// - ProductPageKitCapture: what an app links, DEBUG only. Its scenes, the
//   director that moves between them, and the ready signal. Built on
//   ProductPageKitControl, the wire protocol it and the runner share, and the
//   measure both take two drawings to show the same picture by.
// - ProductPageKitFrames: drawing for framed screenshots and videos: the
//   canvas, device bezels, text columns, grain, and the video compositor.
//   Knows nothing of App Store Connect or projects.
// - ProductPageKitCore: project configuration, store locales and platforms,
//   the frame and motion themes, the String Catalog, the stores' limits,
//   the product catalogue, the StoreKit configuration file and the cache.
//   No network.
// - ProductPageKitHTTP: what the stores' clients share: sending a request
//   again while a store is busy, and calling a JSON API with an access token.
// - ProductPageKitASC: the App Store Connect API client, generated from
//   Apple's OpenAPI document, and the operations built on it.
// - ProductPageKitPlay: the Google Play Developer Publishing API client: a
//   service account's tokens, edits, listings and images.
// - ProductPageKitAmazon: the Amazon App Submission API client: a security
//   profile's tokens, the edit of the next version, listings and images.
// - ProductPageKitMicrosoft: the Microsoft Store submission API client: an
//   app registration's tokens, submissions, listings and images.
// - ProductPageKitRunner: builds the app, drives simulators and the Mac app
//   through the control protocol and Android emulators and devices through
//   adb, has a project's command capture what it does not drive, and writes raw captures to the cache. It also archives the app and
//   uploads the archives.
// - ProductPageKit: the commands, and `ProductPageKit.main(project)` for each
//   app's tools executable.

// Imports are internal unless marked, so a module's public API names every
// module it exposes. The generated client imports at `package` level.
let settings: [SwiftSetting] = [.enableUpcomingFeature("InternalImportsByDefault")]

let package = Package(
    name: "ProductPageKit",
    platforms: [.macOS(.v26), .iOS(.v26), .tvOS(.v26), .watchOS(.v26)],
    products: [
        .library(name: "ProductPageKit", targets: ["ProductPageKit"]),
        .library(name: "ProductPageKitCapture", targets: ["ProductPageKitCapture"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        .package(url: "https://github.com/apple/swift-http-types", from: "1.8.0"),
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.13.0"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.12.1"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.3.1"),
    ],
    targets: [
        .target(name: "ProductPageKitControl", swiftSettings: settings),
        .target(name: "ProductPageKitCapture", dependencies: ["ProductPageKitControl"], swiftSettings: settings),
        .target(name: "ProductPageKitFrames", swiftSettings: settings),
        .target(name: "ProductPageKitCore", dependencies: ["ProductPageKitFrames"], swiftSettings: settings),
        .target(
            name: "ProductPageKitHTTP",
            dependencies: [
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "HTTPTypesFoundation", package: "swift-http-types"),
            ],
            swiftSettings: settings
        ),
        .target(
            name: "ProductPageKitASC",
            dependencies: [
                "ProductPageKitCore",
                "ProductPageKitHTTP",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
            ],
            swiftSettings: settings,
            plugins: [.plugin(name: "OpenAPIGenerator", package: "swift-openapi-generator")]
        ),
        .target(name: "ProductPageKitPlay", dependencies: ["ProductPageKitCore", "ProductPageKitHTTP"], swiftSettings: settings),
        .target(name: "ProductPageKitAmazon", dependencies: ["ProductPageKitCore", "ProductPageKitHTTP"], swiftSettings: settings),
        .target(name: "ProductPageKitMicrosoft", dependencies: ["ProductPageKitCore", "ProductPageKitHTTP"], swiftSettings: settings),
        .target(
            name: "ProductPageKitRunner",
            dependencies: ["ProductPageKitCore", "ProductPageKitControl"],
            swiftSettings: settings
        ),
        .target(
            name: "ProductPageKit",
            dependencies: [
                "ProductPageKitCore",
                "ProductPageKitFrames",
                "ProductPageKitASC",
                "ProductPageKitPlay",
                "ProductPageKitAmazon",
                "ProductPageKitMicrosoft",
                "ProductPageKitRunner",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            resources: [.copy("Review/review.html")],
            swiftSettings: settings
        ),
        .testTarget(name: "ProductPageKitCaptureTests",
                    dependencies: ["ProductPageKitCapture", "ProductPageKitControl", "ProductPageKitCore", "ProductPageKitTestSupport"]),
        // Golden image comparison, shared by the test targets that draw, and
        // an in-memory Google Play, Amazon Appstore and Microsoft Store.
        .target(name: "ProductPageKitTestSupport",
                dependencies: ["ProductPageKitCore", "ProductPageKitHTTP", "ProductPageKitPlay", "ProductPageKitAmazon",
                               "ProductPageKitMicrosoft", .product(name: "HTTPTypes", package: "swift-http-types")],
                path: "Tests/Support", swiftSettings: settings),
        // `Golden` reads its images from beside the test's source, not a bundle.
        .testTarget(name: "ProductPageKitFramesTests", dependencies: ["ProductPageKitFrames", "ProductPageKitTestSupport"],
                    exclude: ["Golden"]),
        .testTarget(name: "ProductPageKitCoreTests", dependencies: ["ProductPageKitCore", "ProductPageKitFrames"]),
        .testTarget(
            name: "ProductPageKitRunnerTests",
            dependencies: ["ProductPageKitRunner", "ProductPageKitCore", "ProductPageKitControl", "ProductPageKitTestSupport"]
        ),
        .testTarget(
            name: "ProductPageKitASCTests",
            dependencies: [
                "ProductPageKitASC",
                "ProductPageKitHTTP",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
            ]
        ),
        .testTarget(
            name: "ProductPageKitPlayTests",
            dependencies: ["ProductPageKitPlay", "ProductPageKitCore", "ProductPageKitHTTP", "ProductPageKitTestSupport",
                           .product(name: "HTTPTypes", package: "swift-http-types")]
        ),
        .testTarget(
            name: "ProductPageKitAmazonTests",
            dependencies: ["ProductPageKitAmazon", "ProductPageKitCore", "ProductPageKitHTTP", "ProductPageKitTestSupport",
                           .product(name: "HTTPTypes", package: "swift-http-types")]
        ),
        .testTarget(
            name: "ProductPageKitMicrosoftTests",
            dependencies: ["ProductPageKitMicrosoft", "ProductPageKitCore", "ProductPageKitHTTP", "ProductPageKitTestSupport",
                           .product(name: "HTTPTypes", package: "swift-http-types")]
        ),
        .testTarget(
            name: "ProductPageKitTests",
            dependencies: [
                "ProductPageKit",
                "ProductPageKitControl",
                "ProductPageKitRunner",
                "ProductPageKitTestSupport",
                "ProductPageKitASC",
                "ProductPageKitPlay",
                "ProductPageKitAmazon",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
            ],
            exclude: ["Golden"]
        ),
    ]
)
