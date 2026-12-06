// swift-tools-version: 5.9
//
// Local Swift package that wraps VideoLAN's official VLCKit 3.x binary for macOS.
//
// VLCKit.xcframework is NOT in git (it's ~200 MB). scripts/fetch-vlckit.sh downloads
// it from download.videolan.org, checks its SHA-256 and unpacks it next to this file.
//
// To move to VLCKit 4 once it's stable, swap this local package in Xcode for
// VideoLAN's own package (https://code.videolan.org/videolan/VLCKit) — the product
// is also called "VLCKit", so `import VLCKit` keeps working (the API does change).

import PackageDescription

let package = Package(
    name: "VLCKit",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "VLCKit", targets: ["VLCKit"])
    ],
    targets: [
        .binaryTarget(name: "VLCKit", path: "VLCKit.xcframework")
    ]
)
