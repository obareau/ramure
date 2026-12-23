// swift-tools-version:5.10
// Ramure — cartes mentales, app macOS native (AppKit).
import PackageDescription

let package = Package(
    name: "Ramure",
    platforms: [.macOS("12.3")],
    targets: [.executableTarget(name: "Ramure", path: "Sources/Ramure")]
)
