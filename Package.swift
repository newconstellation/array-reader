// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ArrayReaderCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ArrayReaderCore", targets: ["ArrayReaderCore"])],
    targets: [
        .target(name: "ArrayReaderCore"),
        .testTarget(name: "ArrayReaderCoreTests", dependencies: ["ArrayReaderCore"],
                    resources: [.copy("Fixtures")]),
    ]
)
