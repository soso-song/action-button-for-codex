// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Link",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "Link", targets: ["Link"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio-ssh.git", exact: "0.15.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.85.0")
    ],
    targets: [
        .target(name: "Link", dependencies: [
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOPosix", package: "swift-nio")
        ])
    ],
    swiftLanguageModes: [.v5]
)
