// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "DockTune", platforms: [.macOS(.v13)], products: [.executable(name: "DockTune", targets: ["DockTune"])], targets: [.executableTarget(name: "DockTune")])
