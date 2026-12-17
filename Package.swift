// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WaitPet",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "WaitPet", path: "Sources/WaitPet")]
)
