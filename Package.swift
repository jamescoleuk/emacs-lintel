// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Lintel",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "Lintel", type: .dynamic, targets: ["Lintel"])
    ],
    targets: [
        // Emacs's own header, copied from the installed Emacs 31.1.
        .target(name: "CEmacsModule"),
        .target(name: "Lintel", dependencies: ["CEmacsModule"]),
    ],
    swiftLanguageModes: [.v5]
)
