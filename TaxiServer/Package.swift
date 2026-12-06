// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TaxiServer",
    platforms: [.macOS(.v14)],
    products: [
        // The domain, with no web framework in it. The iOS app could link this
        // directly; the server is just one caller.
        .library(name: "RideKit", targets: ["RideKit"]),
        .executable(name: "TaxiServer", targets: ["TaxiServer"])
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.99.0")
    ],
    targets: [
        .target(
            name: "RideKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "TaxiServer",
            dependencies: [
                "RideKit",
                .product(name: "Vapor", package: "vapor")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "RideKitTests",
            dependencies: ["RideKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
